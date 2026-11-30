# Commands

`make help`を実行すると日本語の対話的ヘルプ（`less`）が開く。`make help-fzf`を使えばfzfで選択してそのまま実行できる。

この文書では目的別に主要ターゲットを整理する。全ターゲットの一覧はMakefileの`## コメント`を基準とする。

## 1. Nix（macOS / nix-darwin）

| ターゲット | 説明 | flake.lock更新 |
|------------|------|----------------|
| `make home-manager-apply` | HM設定を適用（推奨） | あり（事前に`flake-update-darwin`） |
| `make home-manager-switch` | HM設定を適用（lock更新なし） | なし |
| `make home-manager-build` | ビルドのみ | なし |
| `make nix-darwin-apply` | nix-darwinの`all`設定を適用 | なし（apply時は更新せず） |
| `make nix-darwin-homebrew-apply` | Homebrew設定のみ | なし |
| `make nix-darwin-homebrew-personal-apply` | 個人用Mac向けHomebrew設定（Google Driveを含む） | なし |
| `make nix-darwin-system-apply` | system.defaultsのみ | なし |
| `make nix-darwin-check` | ビルドチェックのみ | なし |
| `make nix-update-all` | チャンネル更新 + HM apply + nix-darwin apply | あり |
| `make nix-check-all` | チャンネル更新 + HM apply + nix-darwin check（ローカルCI相当） | あり |
| `make nix-check-all-ci` | チャンネル更新 + HM switch + nix-darwin check（旧CI互換、lock更新なし） | なし |

> 注意：`home-manager-apply`は内部で`flake-update-darwin`を呼び出し、lockを必ず更新する。lockを変えたくないときは`make home-manager-switch`を使う。

Google Drive for desktopは共通のHomebrew一覧に含めず、個人用プロファイルだけに追加している。個人用Macでのみ`make nix-darwin-homebrew-personal-apply`を実行する。通常の`make nix-darwin-homebrew-apply`と`make nix-darwin-apply`には含まれない。

### Antigravity CLI（Apple Silicon Mac）

`darwin/homebrew/packages.nix`の`antigravity-cli` caskがGoogleの配布物を取得する。HomebrewがバージョンとSHA-256を管理し、展開前に配布物を検証する。固定nixpkgsにも同名パッケージがあるが、macOSでは既存のHomebrew経由で更新を受け取れるようにした。caskのラッパーがCLIの自己更新を無効にするため、Nixストアに書き込まずHomebrew内で更新が完結する。配布経路の詳細は[Googleの公式ガイド](https://antigravity.google/docs/cli/getting-started)と[Homebrewのcask定義](https://github.com/Homebrew/homebrew-cask/blob/main/Casks/a/antigravity-cli.rb)を参照する。

Homebrewの宣言をまとめて反映するには`make nix-darwin-homebrew-apply`を使う。CLIだけを導入する場合は`brew install --cask antigravity-cli`、更新する場合は`brew upgrade --cask antigravity-cli`を実行する。導入後は新しいzshを開き、`command -v agy`と`agy --version`で動作を確認する。

### GitHub HTTPS 認証

macOSではHome Managerが`https://github.com/`へのGit接続にGitHub CLIの認証ヘルパーを設定する。別アカウントのGit設定を読み込む作業ツリーと、ほかのHTTPSホストへの接続には`osxkeychain`を使う。

変更は`make home-manager-switch`で反映する。Home Managerが読み取り専用の`~/.config/git/config`を生成するため、`gh auth setup-git`は不要。普段Gitを使うシェルで`gh auth status`を実行して認証状態を確認し、`OWNER`と`REPOSITORY`を通常設定で使うGitHubの非公開リポジトリに置き換えて接続を検証する。別アカウント用の作業ツリー外から、適用済みの全体設定で接続できることを確認する。トークンはdotfilesに記録しない。

```sh
(
	cd /tmp || exit
	GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$HOME/.config/git/config" \
		GIT_TERMINAL_PROMPT=0 git ls-remote --exit-code https://github.com/OWNER/REPOSITORY.git HEAD
)
```

## 2. Nix（NixOS）

| ターゲット | 説明 |
|------------|------|
| `make nixos-switch` | システム設定（HM含む）を適用 |
| `make nixos-build` | ビルドのみ |

NixOS側には`home-manager-apply`相当のターゲットはない。Home Managerはsystem flakeに統合している。

## 3. flake.lock 操作

| ターゲット | 対象 |
|------------|------|
| `make flake-update-darwin` | `darwin/flake.lock` |
| `make flake-update-nixos` | `nixos/flake.lock` |
| `make flake-update-nixvim` | `nixvim/flake.lock` |
| `make flake-update-all` | 上記3つを順次更新 |

`flake-update-*`は専用ブランチで実行し、機能変更を伴うPRには混ぜない。

## 4. Nix メンテナンス

| ターゲット | 説明 |
|------------|------|
| `make nix-channel-update` | nixpkgs-unstableに更新 |
| `make nix-gc` | `sudo nix-collect-garbage -d` |
| `make nix-uninstall` | Nixの完全アンインストール |

## 5. Nixvim（スタンドアロン）

`nix run ./nixvim`で起動する。flakeのみを管理対象としており、Makeターゲットは`flake-update-nixvim`だけを用意している。

## 6. pre-commit

| ターゲット | 説明 |
|------------|------|
| `make pre-commit-init` | フックをインストール（mise経由） |
| `make pre-commit-run` | 全ファイルに対し実行 |

設定は`.pre-commit-config.yaml`で管理する。`gitleaks`による秘密情報スキャンに加え、基本フックでtrailing whitespace・EOL fixer・YAMLチェックなどを実行する。

## 7. VSCode

| ターゲット | 説明 |
|------------|------|
| `make vscode-apply` | 設定と拡張機能を適用 |
| `make vscode-insiders-apply` | Insiders版に同じ操作 |
| `make vscode-save` | 現在の拡張機能一覧を保存 |
| `make vscode-sync` | 設定を同期 |

## 8. mise

| ターゲット | 説明 |
|------------|------|
| `make mise-install-all` | mise管理ツール全てをインストール |
| `make mise-install-npm-commitizen` | commitizen / cz-gitをglobalインストール |
| `make mise-run-safe-chain-setup` | aikido safe-chainのセットアップ |
| `make mise-update-npm-tools` | npm CLIのpinをmin-age制約付きで最新化（`MISE_NPM_MIN_AGE_DAYS`で日数指定可、デフォルト7） |
| `make mise-list` | ツール一覧 |
| `make mise-config` | miseの設定表示 |

Agent Skillsは`modules/home/agent-skills/registry.json`のレジストリに従ってmiseタスクで同期する。外部スキルは空のstagingに導入し、dotfiles管理のスキルは同じstagingにローカルコピーしてから、対象スキルだけを`~/.agents/skills`内で置き換える。Claude、Codex旧形式、Cursor向けリンクも同時に同期する。初回`--ensure`は既存の未管理remote skillを変更せず管理対象に引き継ぐ。有効なNix store symlinkはHome Manager管理として維持し、スキル本体は同期で置き換えず、互換リンクは維持する。Home ManagerはTypeSafe AI skillを固定コミットから配布する。全件同期ではmise管理対象スキルやスキル内の古いファイルも整理される。

#### TypeSafe AI skillのHome Manager移行

`~/.agents/skills/typesafe-ai`が実ディレクトリの場合は、Home Manager適用前に管理対象外のバックアップ先へ日時付きの一意な名前で退避する。退避前に`mise run agent-skills`を実行しない。バックアップ先がすでに存在する場合は別の名前を選び、既存の退避先を上書きしない。

```sh
backup_root="${HOME}/.local/share/dotfiles-backups"
backup_path="${backup_root}/typesafe-ai-$(date +%Y%m%dT%H%M%S%z)"
mkdir -p "${backup_root}"
if [[ -e "${backup_path}" || -L "${backup_path}" ]]; then
    echo "Backup path already exists: ${backup_path}" >&2
    false
else
    mv "${HOME}/.agents/skills/typesafe-ai" "${backup_path}"
    printf 'Backed up typesafe-ai to %s\n' "${backup_path}"
fi
```

移動後にHome Managerを適用し、`~/.agents/skills/typesafe-ai`がHome Manager管理のsymlinkであることと、参照先に有効な`SKILL.md`があることを確認する。実際に使ったバックアップパスと検証結果をOrca Home item #32に記録する。

```sh
# dotfiles のリポジトリルートから実行
mise run agent-skills
# 指定したスキルだけを更新し、他の管理対象を触らない
mise run agent-skills --only nihongo

# skill を探す
gh skill search cloudflare
```

#### imozuru-xの導入と更新

macOSでは `make nix-darwin-check` の後に `make home-manager-apply`、NixOSでは `make nixos-build` の後に `make nixos-switch` を実行する。Home ManagerがPython 3とスキルを配備する。更新時は [x-skill.nix](../modules/home/imozuru/x-skill.nix) の `rev`、`hash`、必要に応じて `version` を更新し、上流差分とリダイレクト拒否パッチを確認してからビルドする。

認証は利用時に行う。Grok CLIは別途用意し、その認証情報は利用者の `~/.grok`（または `GROK_HOME`）に置く。xAI APIを使う場合は、実行プロセスにだけ `XAI_API_KEY` を渡す。鍵や認証ファイルはdotfiles、Nixの式・設定、生成設定に書かない。Grokバックエンドは一時HOMEから既存のGrok設定ディレクトリを参照するため、そのディレクトリの内容はGrok CLIからアクセスできる。

同期対象は`modules/home/agent-skills/registry.json`に宣言する。`nihongo`の定義は`modules/home/claude/config/skills/nihongo/`に置き、Claude向けにはHome Managerがリンクし、`~/.agents/skills/`へはこのタスクがコピーする。`--only`を指定すると対象スキルだけを更新し、他の管理対象を削除しない。外部スキル用の`gh`はDarwin / NixOSではNix、Windows CTFのWSLではaptで導入する。`gh skill`はGitHub CLIのpreview機能である。以前`npx skills`などで入れたスキルは自動で移行されないため、同期タスクを実行して宣言済みのスキルを導入する。

## 9. その他ユーティリティ

| ターゲット | 説明 |
|------------|------|
| `make zsh` | zshの起動時間を測定 |
| `make paths` | `$PATH`を改行区切りで表示 |
| `make windows-ctf-help` | `windows-ctf/Makefile`のヘルプを呼ぶ |
| `make windows-host-help` | WindowsホストUXガイドの場所表示 |
| `make windows-ctf-dump-wt-settings` | Windows Terminal設定をdotfilesにdump |

## 10. Codex pstack plugin

`make home-manager-switch`のHome Manager activationが、commit固定の`michael-denyer/pstack-claude` marketplaceと`pstack` pluginを冪等に導入する。初回導入後はCodexを再起動し、`/hooks`でSessionStart hookを確認してtrustしてから、`$setup-pstack`でモデルを選ぶ。自動ルーティングを止める場合は`~/.codex/pstack-models.md`に`session hook: off`を記述する。pstackは第三者によるCodex向け移植版である。

手動導入や更新は次のコマンドで行う。

```bash
codex plugin marketplace add michael-denyer/pstack-claude --ref a12b04786023e762f12f5de7bb5fafb8c23f8c36 --sparse .agents/plugins --sparse plugins/pstack
codex plugin add pstack@pstack-claude
```

更新時は`modules/home/codex/install-plugins.sh`のcommitを書き換え、既存のpluginとmarketplaceを削除してから`make home-manager-switch`を実行する。pluginのhook定義が変わった場合、Codexは改めてtrustを求める。

## 11. 環境変数

| 変数 | 既定値 | 用途 |
|------|--------|------|
| `NIX_PROFILE` | 自動検出 | Nix環境変数source元の`profile.d`スクリプト |
| `NIXVIM_CONFIG_INPUT` | `path:../nixvim` | flake input `nixvim-config`のoverride先 |
| `DOTFILES_SHARED_INPUT` | `path:../modules` | flake input `dotfiles-shared`のoverride先 |
| `MISE_NPM_MIN_AGE_DAYS` | `7` | `mise-update-npm-tools`のmin-age日数 |

## 12. CI 想定の使い分け

| シナリオ | ローカル | CI |
|----------|----------|----|
| macOS PR検証 | `make nix-check-all` | HM CI activation package / nix-darwin / nixvimの`nix build`を個別に直接実行 |
| NixOS PR検証 | `make nixos-build` | `nix build path:.#nixosConfigurations.desktop.config.system.build.toplevel ...`を直接実行 |
| nixvim PR検証 | `nix build ./nixvim` | `nix build .#packages.<system>.default --no-write-lock-file` |

NixOS CIのtoplevelとnixvimの確認は、依存関係と設定の評価を目的に`--dry-run`で行う。`imozuru` と `imozuru-x` のskill sourceは同じNixOS inputで`nix build --no-link`を実行し、checkPhaseを含むLinux実ビルドを確認する。

GitHub Actionsのdarwin CIは長時間化を避けるため、`make nix-check-all-ci`を使わず、実適用や`mise install`を伴わないビルド確認に絞っている。Home Managerは`homeConfigurations.ci`を使い、GUIアプリなどの大型`home.packages`をビルド対象から外している。

## 13. 検証のおすすめフロー

変更を加えたら、最低でも次の順序で確認する。

1. 影響範囲のOSで`*-check`または`*-build`を通す（この時点ではapplyしない）
2. `make pre-commit-run`でlintとgitleaksを実行する
3. 問題がなければapplyする
4. 挙動が変わった場合は`AGENTS.md`、`docs/architecture.md`、`docs/commands.md`を同期更新する

## 14. Home Kubernetes の導入・確認

以下の手順はx86_64 NixOS実機で実行する。`make nixos-switch`はシステム設定を変更するため、先に`make nixos-build`を成功させ、`/mnt/sda1`と`/mnt/sdb1`がマウントされていることを確認する。

```sh
findmnt /mnt/sda1 /mnt/sdb1
make nixos-build
make nixos-switch
systemctl status k3s k3s-storage-setup --no-pager
```

NixOSホストだけでKubernetesを管理するため、k3sのkubeconfigはMacへコピーしない。

```sh
install -d -m 0700 "$HOME/.kube"
sudo install -m 0600 /etc/rancher/k3s/k3s.yaml "$HOME/.kube/config"
sudo chown "$USER":"$(id -gn)" "$HOME/.kube/config"
export KUBECONFIG="$HOME/.kube/config"
kubectl get nodes -o wide
kubectl get storageclass
```

マニフェストの静的検証はクラスタを変更せずに実行できる。

```sh
kubectl kustomize kubernetes/clusters/home >/dev/null
git diff --check
```

Flux bootstrap、SOPS/age、Tailscale OAuth secretは外部状態と秘密情報を扱うため、実行前に[Home Kubernetesの運用](home-kubernetes.md)で順序を確認する。実際のage公開鍵と暗号化OAuth SecretをGitに追加してからbootstrapし、age秘密鍵を含む`sops-age`はbootstrap後に`flux-system` namespaceへ一度だけ作成する。secretの内容を表示する`kubectl`コマンドは使わない。

## 15. Jellyfin と Flux の状態確認

```sh
flux check
flux get kustomizations -A
flux get helmreleases -A
kubectl get pods -A
kubectl get ingress -n jellyfin
kubectl get ingress jellyfin -n jellyfin \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}{"\n"}'
```

最後に表示されるMagicDNS FQDNをTailscale接続済みかつACL許可済みの端末からHTTPSで開く。`8096`は直接公開しない。詳細は[`kubernetes/README.md`](../kubernetes/README.md)を参照する。

## 16. Orca の設定

`mise run orca-bot-diff <定義名> <Botフォルダ>`を実行すると、登録済みBotとリポジトリ内の公開定義との差分を確認できる。登録と反映の手順は[Orcaの設定](orca.md)を参照する。
