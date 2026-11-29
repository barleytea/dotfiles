# Home Kubernetes 運用

この文書では、単一ノードのNixOSにk3s、Flux、Tailscale Kubernetes Operator、Jellyfinを導入・運用する手順をまとめる。設定の管理元はNixOS側が[`nixos/`](../nixos/)、Kubernetes側が[`kubernetes/`](../kubernetes/)である。

OAuth client secret、age秘密鍵、GitHub tokenはリポジトリ、シェル履歴、画面共有へ残さない。

## 目的と採用理由

この構成は可用性を最優先する本番クラスタではない。停止を許容する一台のホームサーバーで、KubernetesとGitOpsを学びながらJellyfinを安全に運用することを目的としている。

- k3sはNixOSの`services.k3s`で管理でき、単一ノードで小さく始められる
- FluxはKubernetesリソースの変更をGitから再現可能にする
- Tailscale IngressはJellyfinをtailnet内だけに公開する（Funnelは使わない）
- Jellyfinはメディアの閲覧・視聴に専念させ、ファイル配置の入口は既存のSMB/NFSのまま維持する

```text
メディアを追加する端末 ── SMB/NFS ──> /mnt/sda1/shares/media
                                           │ read-only hostPath
tailnet の視聴端末 ── HTTPS ───────────> Jellyfin Pod
```

## 責務とデータ境界

| 層 | 管理対象 | 管理しないもの |
|---|---|---|
| NixOS | k3s、マウント、ホスト側ディレクトリ、SSH、Tailscale | KubernetesのDeployment / Ingress |
| Flux | namespace、Tailscale Operator、Jellyfin | k3s本体、ホスト上のファイル権限 |
| Jellyfin | `/media`の索引・視聴、`/config`の設定 | メディア原本の書換え |
| 手動・Git外 | 初回Flux bootstrap、age秘密鍵、Tailscale OAuth secret | 平文秘密情報のコミット |

| パス | 用途 | 取扱い |
|---|---|---|
| `/mnt/sda1/shares/media` | メディア原本 | Jellyfinからは読み取り専用 |
| `/mnt/sda1/k3s/storage` | local-path PVCの保存先 | 単一ノード専用。別ノードへ移動できない |
| `/mnt/sda1/k3s/jellyfin/config` | Jellyfinの設定・DB | バックアップ必須 |
| `/mnt/sda1/k3s/jellyfin/cache` | サムネイル等のキャッシュ | 再生成可能。初期バックアップ対象外 |

`/mnt/sda1`と`/mnt/sdb1`は同一マシン内にある。二台のディスクに分かれていても盗難、火災、電源事故、ホスト故障は防げない。重要なデータを守るには、復元試験を済ませた暗号化済みのオフサイトバックアップを別途用意する。

## セキュリティ境界

Tailscaleによるアクセス制御と、Jellyfinの読み取り専用メディア設定を組み合わせる。

`tailscale0`はNixOSのtrusted interfaceであるため、ホスト側firewallだけでtailnetの利用者を細かく分離してはいない。SSHとJellyfinを利用できる人・タグは**TailscaleのACL / grantsで制限する**。また、JellyfinのServiceは`ClusterIP`、Ingressは`tailscale` classとし、LANのポート`8096`やTailscale Funnelは設定しない。

## 0. 導入前の確認

以下の作業は**x86_64 NixOS実機**上で行う。macOSからのクロスビルドでは、Linux用NixOS toplevelを正しく検証できない。

```sh
cd /path/to/dotfiles
findmnt /mnt/sda1 /mnt/sdb1
df -h /mnt/sda1 /mnt/sdb1
git status --short
kubectl kustomize kubernetes/clusters/home >/dev/null
```

`findmnt`が二つのマウントを示さない場合はそこで停止する。k3sとファイルサーバーはストレージのマウントを前提としており、ストレージ障害をアプリの設定変更で回避してはならない。

あわせて次の4点も確認する。NixOSホストがTailscaleへログイン済みであること、tailnetのMagicDNSを有効にしてSSHとJellyfinの利用端末・ユーザーをACLで許可する計画があること、`shares/media`がメディア専用であること、そしてk3sは単一server/workerであり二台構成のetcd HAへは移行しないことである。HAが必要になった時点で、三台以上のserverとストレージを設計し直す。

## 1. NixOS と k3s の初回適用

### 1.1 ビルドしてから適用する

`nixos-switch`はシステム状態を変更するため、必ずビルド成功と差分を確認してからホストを変更してよいタイミングで実行する。

```sh
cd /path/to/dotfiles
make nixos-build
git diff -- nixos/services/k3s nixos/services/default.nix
make nixos-switch
```

適用後はサービスとマウントの状態を確認する。

```sh
systemctl status k3s --no-pager
systemctl status k3s-storage-setup --no-pager
findmnt /mnt/sda1 /mnt/sdb1
sudo journalctl -u k3s -b --no-pager -n 100
```

`k3s-storage-setup`が失敗している場合は、JellyfinのhostPathを手で作成して回避しない。マウント状態とunitの失敗理由を修正してからk3sを起動する。

### 1.2 ユーザー用 kubeconfig

k3sのroot用kubeconfigから、NixOS上の管理ユーザーだけが読めるコピーを作る。このコピーはMacへ転送しない。以下の`$USER`は**NixOS上でSSHログインしている管理ユーザー**を指す。

```sh
install -d -m 0700 "$HOME/.kube"
sudo install -m 0600 /etc/rancher/k3s/k3s.yaml "$HOME/.kube/config"
sudo chown "$USER":"$(id -gn)" "$HOME/.kube/config"
export KUBECONFIG="$HOME/.kube/config"
kubectl get nodes -o wide
kubectl get storageclass
```

`Ready`のnodeとlocal-pathのStorageClassが確認できるまでFluxをbootstrapしない。`/etc/rancher/k3s/k3s.yaml`や`~/.kube/config`はクラスタ管理者認証情報を含むため、Gitへ追加しない。

### 1.3 反映前後の GitOps ツリー確認

Kubernetes YAMLの静的な組み立ては、クラスタへ変更を入れずに確認できる。

```sh
kubectl kustomize kubernetes/clusters/home >/dev/null
git diff --check
```

この検証はKustomizeの参照を検査するだけであり、Helm chartの取得、Tailscale認証、Podの起動までは保証しない。

## 2. Flux bootstrap と秘密情報

### 2.1 現在のツリーで自動化されている範囲

`kubernetes/clusters/home/flux-system/`はFlux bootstrapの標準配置である。bootstrap前の`gotk-components.yaml`と`gotk-sync.yaml`は空の予約ファイルで、bootstrapを実行するとcontroller/CRDとGitRepository/同期用Kustomizationの実マニフェストへ置き換わる。rootの`clusters/home/kustomization.yaml`は`flux-system`を参照するため、生成後の`gotk-sync`がFlux自身と二つの子Kustomizationをまとめて同期する。

infrastructure Kustomizationは`flux-system` namespaceにあり、次の設定で同じnamespaceの`sops-age` Secretを復号鍵として参照する。`secretRef`にnamespaceは指定できないため、Secretを`tailscale` namespaceに作ると誤りになる。

```yaml
spec:
  decryption:
    provider: sops
    secretRef:
      name: sops-age
```

Gitに置くのは`.sops.yaml`のage公開鍵と、暗号化済みの`operator-oauth.sops.yaml`だけとする。age秘密鍵、`sops-age`、Tailscale OAuth client secret、GitHub tokenはGitに置かない。Secretを追加するまで`tailscale-operator/secrets/kustomization.yaml`は空のままであり、`sops-age`がない間はinfrastructure Kustomizationが失敗してnamespace、HelmRelease、Jellyfinを部分適用しない。このfail-closed動作を平文Secretの手動applyで迂回しない。

Secretの実ファイルを作る手順とchartの契約は[`secret-contract.md`](../kubernetes/infrastructure/tailscale-operator/secret-contract.md)を参照する。

### 2.2 GitHub を使う bootstrap

bootstrapはGitHub tokenを利用し、GitHubリポジトリへ`flux-system`の生成物をcommitする外部変更である。対象owner、repository、branch、pathを画面上で確認し、意図しないリポジトリでないことを確かめてから実行する。

先に[2.3](#23-sopsage-と-tailscale-oauth)の「暗号化SecretをGitに追加する」までを完了し、そのcommitが対象branchにあることを確認する。`sops-age` Secretの作成だけは`flux-system` namespaceが必要なためbootstrap後に行う。この順序ではbootstrap直後にinfrastructure Kustomizationが`sops-age`不在でNotReadyになるが、Secretを作成するまで何も部分適用しない正常なfail-closed状態である。

```sh
flux check --pre

# 値は実在する GitHub owner/repository に置き換える。token をコマンド引数に書かない。
read -r -s GITHUB_TOKEN
export GITHUB_TOKEN
flux bootstrap github \
  --owner '<GitHub-owner>' \
  --repository '<repository>' \
  --branch main \
  --path kubernetes/clusters/home
bootstrap_status=$?
unset GITHUB_TOKEN
test "$bootstrap_status" -eq 0
```

個人アカウントのリポジトリで`flux bootstrap github --help`が要求する場合だけ`--personal`を追加する。組織リポジトリでは付けない。tokenは最小権限・短寿命のものを選び、貼り付けた後はterminalの履歴に値が残っていないことを確認する。

bootstrapの直後に状態を確認する。

```sh
flux check
flux get sources git -A
flux get kustomizations -A
```

この時点ではinfrastructureが`sops-age`不在でNotReadyでも問題ない。次節のクラスタ内Secretを作成した後にReadyへ変わることを確認する。失敗時に`kubectl get secret -o yaml`や`kubectl describe secret`を実行して秘密を画面やログへ出さない。

### 2.3 SOPS/age と Tailscale OAuth

age秘密鍵はNixOS上だけに作り、権限`0600`の個人用パスワードマネージャーとオフライン媒体に復旧手順とともに保管する。ageの公開鍵はGitに置いてよいが、秘密鍵、Tailscale OAuth client secret、GitHub tokenは置かない。

SOPSの導入は二段階に分ける。まず実際のage公開鍵と暗号化OAuth SecretをGitに追加し、次にbootstrap後のクラスタへその秘密鍵だけを`sops-age`として登録する。`.sops.yaml`の`age1REPLACE_WITH_YOUR_AGE_PUBLIC_KEY`は安全な既定値ではなく、SOPSが暗号化を拒否する意図的なplaceholderである。実鍵に置換しないまま適用しない。

```sh
umask 077
install -d -m 0700 "$HOME/.config/sops/age"
age-keygen -o "$HOME/.config/sops/age/keys.txt"
age-keygen -y "$HOME/.config/sops/age/keys.txt"
```

`age-keygen -y`の出力は公開鍵なので`.sops.yaml`の`age`値へ設定できる。`keys.txt`はこのリポジトリやdotfiles管理下に置かない。OAuth clientをTailscale管理画面で作成する際は、Operator/proxy用タグを作成できる最小権限のDevices、Auth Keys、Services scopeとtag ownershipを設定する。使用するchartバージョンの[公式設定手順](https://tailscale.com/docs/kubernetes-operator)と照合しておく。

公開鍵を設定した後、テンプレートをコピーして`sops`の編集画面でOAuth値を置換して保存する。target fileはeditorを保存するまで平文の状態なので、保存前に`git add`せず、画面共有や録画も止めておく。

```sh
cp kubernetes/infrastructure/tailscale-operator/secrets/operator-oauth.sops.yaml.example \
  kubernetes/infrastructure/tailscale-operator/secrets/operator-oauth.sops.yaml
sops kubernetes/infrastructure/tailscale-operator/secrets/operator-oauth.sops.yaml
```

保存後、`kubernetes/infrastructure/tailscale-operator/secrets/kustomization.yaml`を次の内容に変更する。`.example`はresourceに含めない。

```yaml
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - operator-oauth.sops.yaml
```

暗号化済みファイル、`.sops.yaml`、Kustomizationの変更をレビューしてcommit・pushする。レビューでは`metadata.name`、`metadata.namespace`、`sops:` metadataと暗号文だけを確認し、`sops --decrypt`、`kubectl get secret -o yaml`、terminalへの値の貼り付けで内容を表示しない。`make pre-commit-run`でgitleaksを通す。

そのcommitを含んだbranchに対して[2.2](#22-github-を使う-bootstrap)のbootstrapを行った後、NixOS上で一度だけ復号鍵を登録する。

```sh
kubectl -n flux-system create secret generic sops-age \
  --from-file=age.agekey="$HOME/.config/sops/age/keys.txt" \
  --dry-run=client -o yaml | kubectl apply -f -
```

このSecretはinfrastructure Kustomizationと同じ`flux-system` namespaceに存在する必要がある。`tailscale` namespaceに作るとFluxが復号できない。`keys.txt`と上記のクラスタ内Secretはいずれも秘密情報である。

登録後、同期を要求して結果だけを確認する。

```sh
flux reconcile kustomization flux-system --with-source
flux get kustomizations -A
flux get helmreleases -A
```

Tailscale OAuth clientの値を生成・表示する場面では、画面録画・共有・shell historyを停止してから操作する。値を紛失するとOperatorの再認証が必要になり、age秘密鍵を紛失すると暗号化Secretを復号できなくなる。

## 3. Jellyfin の初期利用

Fluxが同期した後は次の順で確認する。

```sh
flux get helmreleases -A
kubectl get pods -A
kubectl get ingress -n jellyfin
kubectl get ingress jellyfin -n jellyfin \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{"\n"}'
```

最後のコマンドが返すMagicDNS FQDNをTailscaleに接続済みでACLが許可する端末のブラウザから`https://`で開く。`jellyfin`という短い名前やURLを憶測で固定せず、Ingress statusが示すホスト名を接続先とする。HTTPの`:8096`は直接LANへ公開しない。

初回画面では管理者アカウントを作成し、ライブラリのメディアフォルダとして`/media`を選ぶ。Pod内の`/media`は`readOnly: true`のため、Jellyfinからメディア原本を削除・名前変更できない。SMB/NFSでメディアを追加した後はJellyfinのライブラリスキャンを実行する。

この初期構成はCPUでのDirect Playを優先し、GPUトランスコード、DLNA、Funnel、複数replica、HAは含まない。動画形式が再生端末に対応しない場合の変換性能を求める段階になったら、NixOS側のNVIDIA runtimeとKubernetes device pluginを別変更として設計・検証する。

## 4. バックアップと復元試験

バックアップが存在することと復元可能であることは別である。初回構築後、以後は少なくとも月一回、Jellyfinとk3sの復元手順を別の安全な検証先で確認する。

### 現在自動化されていないもの

| 対象 | 現在の状態 | 確認方法 |
|---|---|---|
| Jellyfin `/config` | 未自動化 | 手動バックアップが必要 |
| k3s embedded etcd | 未自動化 | snapshotとserver tokenを別途保全する |

### 4.1 Jellyfin のバックアップと復元

`/config`にはSQLite DBを含むため、稼働中にファイルを単純コピーしない。現在は自動backup unitがないため、Jellyfinの更新や設定変更の前に以下の保守手順を使う。

1. Jellyfinを停止してPodが消えたことを確認する
2. `/mnt/sda1/k3s/jellyfin/config`だけを`/mnt/sdb1`の日時付きディレクトリへコピーする（`/cache`はコピーしない）
3. コピー先を検証してからDeploymentを元のreplica数へ戻す

```sh
kubectl -n jellyfin scale deployment/jellyfin --replicas=0
kubectl -n jellyfin wait --for=delete pod \
  -l app.kubernetes.io/name=jellyfin --timeout=120s

# backup path と既存世代を人間が確認してから実行する。
sudo rsync -aH --numeric-ids \
  /mnt/sda1/k3s/jellyfin/config/ \
  /mnt/sdb1/backup/k3s/jellyfin-config/<timestamp>/

kubectl -n jellyfin scale deployment/jellyfin --replicas=1
kubectl -n jellyfin rollout status deployment/jellyfin --timeout=180s
```

本番復元は停止中に行い、現在の`config`をすぐ戻せる別ディレクトリへ退避してからバックアップをコピーする。`config`の置換、Jellyfinの再起動、ログイン・ライブラリ・視聴履歴の確認を一組として実施する。Podの削除だけで`/config`は消えないが、ホストディスクの障害では失われる。

### 4.2 k3s etcd のバックアップと復元

このNixOS設定は`clusterInit = true`のembedded etcdを使い、Kubernetes Secretのat-rest encryptionを有効にしている。etcd snapshotの定期取得と外部へのコピーはまだ自動化していない。k3sのsnapshotと`/var/lib/rancher/k3s/server/token`を同じ世代として、アクセス制限された別ストレージへ保管する。server tokenはSecretと同等に扱い、内容を表示・Git化しない。

snapshot作成はNixOSホスト上で次のように行う。

```sh
sudo k3s etcd-snapshot save --name manual-<YYYYMMDD-HHMM>
sudo k3s etcd-snapshot ls
```

復元はクラスタの現在状態をsnapshot時点へ戻す破壊的操作である。Pod、PVC、Fluxの同期状態を巻き戻し得るため、対象snapshot、tokenの対応、Jellyfin backup、サービス停止時間を確認して本人が承認するまで実行しない。実施時は使用中k3sバージョンの[K3s backup and restore](https://docs.k3s.io/datastore/backup-restore)に従い、通常は`k3s`停止、`--cluster-reset --cluster-reset-restore-path`を使う復元、再起動、node/Fluxの健全性確認の順で行う。

## 5. 日常の状態確認と障害時の切り分け

### 5.1 読み取りだけの確認

```sh
systemctl is-active k3s
kubectl get nodes
kubectl get pods -A
flux get kustomizations -A
flux get helmreleases -A
kubectl get ingress -n jellyfin
```

Tailscale OperatorがReadyでないときは、まずHelmRepository/HelmReleaseのstatusとcontroller logsを確認する。OAuth secretの中身を出力するコマンドは使わない。

```sh
kubectl -n tailscale get helmrepository,helmrelease
kubectl -n tailscale get pods
kubectl -n tailscale logs deploy/tailscale-operator --tail=100
```

Jellyfinが起動しないときは、media mount、config/cacheのhostPath、Podのeventsを確認する。`/media`をread-writeに変更して回避しない。

```sh
kubectl -n jellyfin get pods
kubectl -n jellyfin describe pod -l app.kubernetes.io/name=jellyfin
kubectl -n jellyfin logs deploy/jellyfin --tail=100
findmnt /mnt/sda1
```

### 5.2 変更の基本順序

1. NixOSの変更は`make nixos-build`で評価する
2. Kubernetesマニフェストは`kubectl kustomize kubernetes/clusters/home`で組み立てる
3. 秘密を含まない変更だけをGitへcommitする。SOPS暗号化済みSecretは差分の暗号化状態とnamespace/nameだけをレビューする
4. `make nixos-switch`やFlux bootstrapのような状態変更は、対象とロールバック手順を確認してから実行する
5. 反映後はk3s、Flux、Tailscale Operator、Jellyfinの順でReadyを確認する

## 6. CI とローカル検証の範囲

現行のGitHub Actionsでは`nixos/**`の変更でNixOS toplevel buildを検証するが、`kubernetes/**`単独の変更でKustomize検証を行うworkflowはない。したがってKubernetesマニフェストを変更したPRでは、少なくともローカルまたはNixOSホストで次を実行する。

```sh
kubectl kustomize kubernetes/clusters/home >/dev/null
make pre-commit-run
git diff --check
```

これらは静的検証であり、Flux bootstrapの外部Git変更、SOPS復号、Tailscale OAuth、Helm chartの実インストール、Jellyfinの実再生は代替しない。CIを追加する場合は、秘密を使わず`kubectl kustomize`だけを実行する専用jobと`kubernetes/**`のpath triggerを設ける。

## 参照

- [kubernetes/README.md](../kubernetes/README.md)（GitOpsツリーとOperatorのSecret契約）
- [K3s backup and restore](https://docs.k3s.io/datastore/backup-restore)
- [Flux SOPS guide](https://fluxcd.io/flux/guides/mozilla-sops/)
- [Tailscale Kubernetes Operator](https://tailscale.com/docs/kubernetes-operator)
- [Jellyfin backup and restore](https://jellyfin.org/docs/general/administration/backup-and-restore/)
