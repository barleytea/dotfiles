# Architecture

このリポジトリは独立したOS・用途別スコープ（Darwin、NixOS、Nixvim、Windows CTF）と、共通モジュール・補助スクリプトで構成する。

## 1. スコープ全体図

| スコープ | パス | 説明 | ビルド単位 |
|---------|------|------|-----------|
| Darwin（macOS） | `darwin/` | nix-darwinシステムとOS固有HMモジュール | 独立flake |
| NixOS | `nixos/` | NixOSシステムとOS固有HMモジュール（NixOS module統合型） | 独立flake |
| Shared HM modules | `modules/home/` | OS横断のHome Managerモジュール（両flakeから`inputs.dotfiles-shared`で参照） | flake入力 |
| Nixvim | `nixvim/` | スタンドアロンNeovim設定。`nix run`単体実行に加えHMモジュールとしても再利用 | 独立flake |
| Windows CTF | `windows-ctf/` | WSL2 Kali / VMware Kali / WindowsホストUX | Nix非依存（apt + bash） |
| VSCode | `vscode/` | 設定・拡張機能の同期用シェルスクリプト | スクリプト |

`darwin/home-manager/`と`nixos/home-manager/`にはOS固有またはOS差分が大きいモジュールのみを残し、共通モジュールは`modules/home/`へ集約している。両flakeは`dotfiles-shared` input経由で同じソースを取り込む。

### Home Managerモジュールの配置

共通モジュールとして`modules/home/`に`alacritty/`、`atuin/`、`cz-git/`、`editorconfig/`、`helix/`、`lazygit/`、`sheldon/`、`starship/`、`tmux/`、`yazi/`、`zed/`、`claude/`、`codex/`、`copilot/`、`gemini/`、`git/`、`mise/`、`zellij/`を集約している。このうち`mise/config.toml`と`zellij/config.kdl`は`pkgs.stdenv.isDarwin`でOS差分をNix側から差し替える。

AIエージェント関連のモジュールでは、`claude/`、`codex/`、`gemini/`、`copilot/`が`claude/config/render-agents.nix`の共通指示を配布する。`codex/`は共通指示に`modules/home/codex/AGENTS.md`を連結して`~/.codex/AGENTS.md`へ配備する。既存の`~/.codex/config.toml`を保持しつつ`approval_policy`・`sandbox_mode`・`sandbox_workspace_write`を上書き適用し、`install-plugins.sh`でCodex用pstack pluginを冪等に導入する。`copilot/`は`~/.copilot/instructions/dotfiles-agents.instructions.md`にfrontmatter付きでAGENTS.mdを配備する。

| 区分 | モジュール | 役割・OS固有の理由 |
|------|------------|-------------------|
| Darwin専用（`darwin/home-manager/`） | `aerospace/` | macOS向けタイル型ウィンドウマネージャ |
| Darwin専用（`darwin/home-manager/`） | `borders/` | JankyBorders連携 |
| Darwin専用（`darwin/home-manager/`） | `cmux/` | cmux連携とdifit-cmuxスクリプト |
| NixOS専用（`nixos/home-manager/`） | `dashboard/` | eww背景ダッシュボード（天気・時刻・システム状態・生活情報）と定期フェッチのuser unit |
| NixOS専用（`nixos/home-manager/`） | `fcitx5/` | 日本語入力 |
| NixOS専用（`nixos/home-manager/`） | `hyprland/` | Waylandウィンドウマネージャ |
| OS差分大（両OS配下に配置） | `ghostty/` | `config/config`はdarwin/nixosでbyte-identicalだが、`pwd.nix`経由の`mkOutOfStoreSymlink`のパスが異なる |
| OS差分大（両OS配下に配置） | `packages/packages.nix` | bubblewrap、lmstudio、git-credential-managerなどOS専用パッケージ |
| OS差分大（両OS配下に配置） | `shell/zsh/config/*` | macOS専用ウィジェット、Linux専用asdf設定、Zellij起動条件 |
| OS差分大（両OS配下に配置） | `pwd.nix` | home配下のパスのみ異なり、ghosttyが参照する |

## 2. Darwin の構成

```
darwin/
├── flake.nix              entrypoint（aarch64-darwin / Apple Silicon）
├── default.nix            "all" 設定: common + homebrew + system
├── common.nix             nix 設定、primaryUser、homebrew.user 等
├── homebrew/              brew tap / brews / casks / mas
├── system/                NSGlobalDomain / dock / trackpad 等の system.defaults
└── home-manager/          ユーザ環境（Home Manager 単独 apply 可）
    ├── default.nix
    ├── packages/          systemPackages 一覧
    ├── shell/zsh/         zsh 設定（envalues, functions, keybinds, path, zellij）
    └── <tool>/            tool 別モジュール（alacritty/atuin/mise/zellij/…）
```

flake outputsは複数ある。`homeConfigurations.home`は`make home-manager-apply`で適用し、`darwinConfigurations.all`は`make nix-darwin-apply`でsystemとhomebrewを一括適用する。部分適用には`darwinConfigurations.homebrew`と`darwinConfigurations.system`を使う。Google Drive for desktopを含む個人用Macでは`darwinConfigurations.homebrew-personal`を使い、`make nix-darwin-homebrew-personal-apply`でHomebrew設定を適用する。Google Driveは`darwin/homebrew/packages.nix`の`personalCasks`で管理し、共通の`casks`には含めない。

`nixvim-config`はinputとして`git+file:..?dir=nixvim`から取り込み、CIでは`--override-input`でローカルパスに差し替える。同様に`ai-guardrails`を`github:barleytea/ai-guardrails`として`darwin/flake.nix`と`nixos/flake.nix`の両方に持ち、`programs.ai-guardrails.enable = true`で`review-*`および`external-*`スキルを供給する。

## 3. NixOS の構成

```
nixos/
├── flake.nix              entrypoint（x86_64-linux 固定）
├── configuration.nix      system モジュール集約（imports）
├── hardware-configuration.nix
├── system/                共通システム設定
├── desktop/               GNOME / Hyprland / Wofi / Waybar / Dunst
├── services/              fileserver(Samba/NFS) / gitserver / k3s / ollama / tailscale
├── storage/               filesystem mounts / directories
├── packages/              cursor AppImage 抽出パッケージ等
└── home-manager/          ユーザ環境（NixOS module 経由で統合）
```

flake outputsは`nixosConfigurations.desktop`のみで、`make nixos-switch`を実行するとHome Managerを含めて一括適用される。Home ManagerはNixOSの`users.miyoshi_s`へ`useGlobalPkgs = true`で統合しているため、`make home-manager-apply`のような独立適用はdarwin側のみの体系となる。

## 4. Home Kubernetes

NixOSホストが単一ノードのk3s server/workerを実行する。NixOSはk3s本体、ホスト側の永続ディレクトリ、ファイアウォールを管理し、Kubernetesリソースは[`kubernetes/`](../kubernetes/)以下をFluxで同期する。

```text
nixos/services/k3s/       k3s、local-path の保存先、Jellyfin hostPath の準備
kubernetes/
├── clusters/home/         Flux の同期起点
├── infrastructure/        Tailscale Operator の HelmRepository / HelmRelease
└── apps/jellyfin/         Jellyfin Deployment、Service、private Ingress
```

Jellyfinは`/mnt/sda1/shares/media`を読み取り専用で参照し、設定とキャッシュを`/mnt/sda1/k3s/jellyfin/`に保存する。Tailscale Operatorが`ingressClassName: tailscale`のIngressを処理するため、Serviceは`ClusterIP`のまま外部公開しない。OAuth Secretはchartの既定名`operator-oauth`と`client_id` / `client_secret`キーを使い、SOPSで暗号化して同じnamespaceに投入する。詳細は[`kubernetes/README.md`](../kubernetes/README.md)を参照する。

`tailscale0`はtrusted interfaceであるため、tailnet内の利用者・端末を分離する制御はTailscale ACL / grantsで行う。運用上の境界、初回適用、Secrets、復旧試験は[Home Kubernetesの運用](home-kubernetes.md)を参照する。

## 5. Nixvim

```
nixvim/
├── flake.nix              nixvim パッケージと HM モジュールを export
└── config/
    ├── default.nix
    ├── options.nix / keymaps.nix / colorschemes.nix
    └── plugins/           ui / editor / lsp / completion / git / markdown
```

outputsとして、`nix run ./nixvim`で起動できるNeovimパッケージ`packages.<system>.default`と、darwin/nixosのHome Managerから`imports`で取り込む`homeManagerModules.default`を提供する。`darwin/flake.nix`と`nixos/flake.nix`の`nixvim-config` inputはこのflakeを指している。

## 6. Windows CTF

Nixを使わず、apt・bash・manifest駆動で完結する独立スコープである。

```
windows-ctf/
├── Makefile               独自タスクランナー
├── manifests/             apt パッケージ・カテゴリ別バンドル
├── scripts/               bootstrap / install / sync / verify
├── config/                bash / starship / atuin / claude config
└── host-windows/          komorebi + AutoHotkey + Ghostty + Flow Launcher
```

CIでは`windows-host.yml`が`bash -n`による構文チェックとダミーbootstrapを実行する。

## 7. AI スキル / エージェント設定

リポジトリ固有のスキルは`.claude/skills/<skill-name>/SKILL.md`形式で配置している。Claude Codeから`/skill-name`で呼び出せるほか、人間がMarkdownとしてそのまま読める。

| カテゴリ | スキル |
|----------|--------|
| セットアップ系 | `installation`, `nix-operations`, `mise-guide`, `languages-setup`, `npm-tools`, `pre-commit-guide` |
| エディタ系 | `vscode-setup`, `cursor-setup`, `nixvim-cheatsheet` |
| ターミナル/シェル系 | `atuin-guide`, `zoxide-guide`, `zellij-worktree` |
| WM系 | `services-guide`, `hyprland-cheatsheet`, `nixos-keybindings`, `dashboard-guide` |
| サーバー系 | `fileserver-guide`, `gitserver-guide`, `tailscale-acl` |
| メタ | `sync-docs` |

### Claude Code モジュール（`modules/home/claude/`）

Claude Codeの設定はOS横断で`modules/home/claude/config/`にて一元管理する。

| パス | 役割 |
|------|------|
| `config/settings.json` | 全マシン共通のベース設定（既定モデルは`haiku`） |
| `config/overlays/windows-ctf.json` | windows-ctf専用の上書き差分（Orca hooksなど） |
| `config/merge-settings.sh` | ベースとoverlayをディープマージし`~/.claude/settings.json`を生成 |
| `config/install-plugins.sh` | `typesafe-ai/skills`と`nanaism/yomiyasu`のmarketplaceおよび各Claude Codeプラグインを冪等に導入 |
| `config/install-agent-skills.sh` | Agent Skillレジストリに従い`~/.agents/skills/`へ導入し、Claude / Codex旧形式 / Cursorの各ユーザースコープへリンク |
| `config/agents/explore.md` | 組み込みExploreエージェントを`model: haiku`に固定 |
| `config/AGENTS.md`, `config/hooks/`, `config/skills/`, `config/commands/`, `config/statusline.sh` | シンボリックリンクとして配布 |

`~/.claude/settings.json`はシンボリックリンクではなく実ファイルとして生成する。Nix環境では`modules/home/claude/default.nix`のactivationが`merge-settings.sh settings.json`を実行し、WSL（windows-ctf）では`windows-ctf/scripts/setup-claude.sh`がベースと`overlays/windows-ctf.json`をマージする。

Nixのactivationと`windows-ctf/scripts/setup-claude.sh`はいずれも`install-plugins.sh`と`install-agent-skills.sh`を実行する。Nixのactivationは非対話シェルでもClaude・GitHub CLI・git（marketplaceのclone用）を検出できるようPATHを補完し、外部marketplaceやAgent Skillのネットワーク導入に失敗した場合は警告を出してHome Managerのactivationを継続する。第三者marketplaceやAgent Skillはユーザー権限で実行されるため、導入元を確認したうえで使用する。

GitHub由来のAgent Skillは共通の`~/.agents/skills/`に配備し、Claude・Codex旧形式・Cursorからも使えるよう個別リンクを置く。Codex・Gemini CLI・GitHub Copilotは`~/.agents/skills/`を直接参照する。dotfiles内の`nihongo`は`config/skills/nihongo/`で管理し、ClaudeにはHome Managerが直接リンクする。

第三者Agent Skillの`imozuru`（芋づる式の調べもの）は、`modules/home/imozuru/`が`fetchFromGitHub`でcommitを固定し、セキュリティレビューで見つけた穴を塞ぐ`hardening.patch`を当ててから配布する。ビルド時には上流のテストとパッチで追加したテストを実行する。配備先は`~/.agents/skills`（Codex / Gemini CLI / GitHub Copilot）、`~/.claude/skills`、`~/.codex/skills`（Codex旧互換）、`~/.cursor/skills`である。上流を更新するときは`rev`と`hash`を上げ、差分をレビューしてからパッチを作り直す。`.patch`は空のコンテキスト行に末尾空白を含むため、pre-commitの`trailing-whitespace`から除外している。

`imozuru-x`は同じHome Managerモジュールから、上流コミットを固定して同じ4つのディレクトリに配備する。成果物にはスキル本体とMITライセンスが入る。ビルド中は認証や外部通信を模擬するテストを実行し、配布版のxAI APIクライアントは認証ヘッダー付きリクエストのリダイレクトを拒否する。適用と認証の手順は [imozuru-xの導入と更新](commands.md#imozuru-xの導入と更新) を参照。

TypeSafe AI skillは`modules/home/typesafe-ai/`が`typesafe-ai/skills`のv0.5.7コミット`65a39f393687675ce170e6094757de20370365b9`をMITライセンスとともに固定し、`skills/typesafe-ai/`だけを`~/.agents/skills/typesafe-ai`へ配る。この固定版の`SKILL.md`と`LICENSE`は既存の手動配置とバイト単位で一致する。更新時は上流差分とライセンスを確認し、`rev`、`hash`、`version`をまとめて更新する。スキルはMarkdownデータとして扱い、コードやフックは配布しない。既存の実ディレクトリがある場合は、Home Manager適用前に管理対象外の場所へバックアップする。Agent Skills同期タスクはNix store symlinkのスキル本体をfetch・置換せず、Claude・Codex旧形式・Cursor向けの互換リンクは維持する。壊れたNix store symlinkは外部版で置き換えず、エラーとして停止する。Nixを使わないWindows CTFでは従来どおりregistry経由で同期する。

`review-*`および`external-*`（`natural-japanese`など）スキルは手動配置せず、flake inputの`ai-guardrails`（`programs.ai-guardrails.enable = true`）が`~/.claude/skills/`へ自動インストールする。`review-*`は共通モジュールがAgent Skills必須メタデータを補完して`~/.agents/skills/`とCodex旧互換の`~/.codex/skills/`にも公開するため、CodexとGeminiのスキル一覧にも表示される。Codexはスキル一覧をセッション開始時に読み込むため、Home Manager適用後は既存のCodexセッションを終了して再起動する。

`.mise/tasks/agent-skills`は`modules/home/agent-skills/registry.json`を読み、外部スキルを空のstaging directoryへ`gh skill install`し、dotfiles内のスキルはローカルコピーする。導入が成功してから`~/.agents/skills/`を更新し、Claude・Codex旧形式・Cursorの個別リンクも整える。`--only <skill-name>`を指定すると単一スキルのみを更新して他の管理対象を維持する。`--ensure`はローカルスキルと定義元の差分や各リンクの状態も確認する。既存の未管理remote skillに`SKILL.md`があれば、`--ensure`はファイルを変更せず管理対象へ引き継ぐ。未管理local skillは定義元と同一の場合だけ引き継ぎ、異なる内容は上書きしない。有効なNix store symlinkはスキル本体のfetch・置換を行わず、互換リンクは同じ`~/.agents/skills/<skill-name>`を指す状態に維持する。壊れたNix store symlinkは外部版で置き換えずエラーにする。前回同期したスキル名は`XDG_STATE_HOME`配下のmanifestで管理し、宣言を外したスキルも全件同期時に片付ける。NixおよびWindows CTFの自動セットアップは同じタスクを`--ensure`で呼び出すため、必要なスキルがすでにあればネットワーク更新を行わない。Home Managerのactivationでは、Nix配布スキルとの衝突を避けるため`linkGeneration`の後に同期する。通常の更新はリポジトリルートから`mise run agent-skills`を実行する。`gh`自体はNixまたはWindows CTFのaptが管理する。

Codex向けpstackはCursor公式版ではなく、Cursor版のワークフローをCodex向けに移植した外部pluginを使う。`install-plugins.sh`でmarketplace sourceのcommitを固定し、sparse checkoutで`.agents/plugins/`と`plugins/pstack/`のみを取得する。導入後のモデル設定はCodex内で`$setup-pstack`を実行して`~/.codex/pstack-models.md`に保存する。SessionStart hookはCodexの`/hooks`で内容を確認してtrustするまで実行されない。

### 他エージェントへの人格共有（Codex / Gemini / Copilot / Cursor）

`config/AGENTS.md`はClaude Code専用ではなく、gh認証手順をOS別にレンダリングする共有関数`config/render-agents.nix`経由で次のツールにも配布する。Codexだけは`modules/home/codex/AGENTS.md`の専用指示を後ろに連結する。

| ツール | モジュール | 配備先 |
|--------|-----------|--------|
| Gemini CLI | `modules/home/gemini/` | `~/.gemini/GEMINI.md` |
| Codex CLI | `modules/home/codex/` | 共通指示とCodex専用指示を連結した`~/.codex/AGENTS.md`（`config.toml`の`approval_policy`/`sandbox_mode`/`sandbox_workspace_write`も同モジュールが管理） |
| GitHub Copilot（VS Code） | `modules/home/copilot/` | `~/.copilot/instructions/dotfiles-agents.instructions.md`（frontmatter付き実ファイル） |
| Cursor | 対象外 | ホームディレクトリ直下にグローバル指示ファイルの仕組みが存在しないため自動配備不可。`/cursor-setup`スキル参照 |

`modules/home/codex/default.nix`の`config.toml`マージはTOMLの仕様（`[section]`以降のkeyはそのセクションに属する）を踏まえ、rootレベルのキーとtableを分離して「base scalars → 既存ファイルのroot残り → base tables → 既存ファイルのtable残り」の順で結合する。

## 8. CI ワークフロー

| ワークフロー | トリガ | 内容 |
|-------------|--------|------|
| `.github/workflows/darwin.yml` | `darwin/`, `nixvim/`, `Makefile`, `vscode/`, `scripts/` | HM CI activation package build, nix-darwin build, nixvim build |
| `.github/workflows/nixos.yml` | `nixos/`, `nixvim/` | NixOS toplevel build, nixvim build（GC挟む） |
| `.github/workflows/windows-host.yml` | `windows-ctf/` | bash構文チェックとsetupスクリプトのドライラン |

RenovateとDependabotがそれぞれ動作し、miseおよびGitHub Actionsを更新する。`kubernetes/**`単独の変更を検証するworkflowはまだないため、マニフェストの変更では`kubectl kustomize kubernetes/clusters/home`とpre-commitをローカルで実行する。

## 9. データの流れ（macOS の例）

1. ユーザーが`make home-manager-apply`を実行する
2. Makeが`flake-update-darwin`で`darwin/flake.lock`を更新する
3. `cd darwin && nix build path:.#homeConfigurations.home.activationPackage --override-input nixvim-config ../nixvim`が実行される
4. `./result/activate`により`~/`配下のシンボリックリンクとactivation scriptが走る
5. `home.activation.mergeNpmrc`がベース`.npmrc`と`~/.npmrc_local`をマージする
6. `.local/bin/zellij-*`などの自作スクリプトも展開される
