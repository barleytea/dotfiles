# dotfiles

Personal dotfiles managed with Nix, structured as independent flakes per OS.

## Repository Structure

This repository is organized into OS-specific directories.

### Nix-based Configurations

- `darwin/` - macOS設定（nix-darwinとhome-managerのOS固有モジュールのみ）
- `nixos/` - NixOS設定（systemとhome-managerのOS固有モジュールのみ）
- `modules/home/` - 両OS共通のhome-managerモジュール（alacritty / atuin / claude / gemini / git / mise / zellijなど）。両flakeから`inputs.dotfiles-shared`経由で参照する
- `nixvim/` - スタンドアロンNeovim設定（単体でも利用可能）
- `kubernetes/` - NixOS上の単一ノードk3s向けFlux GitOps構成（JellyfinとTailscale Operator）

darwinとnixosは独立したflakeのまま維持し、共通のHome Managerモジュールだけを`modules/`に集約している。構成の詳細は[docs/architecture.md](docs/architecture.md)を参照してほしい。

### Non-Nix Configuration

`windows-ctf/`はWindows 11とKali（WSL2 / VMware）向けのCTF環境を管理する。日常作業はWSL、隔離やスナップショットが必要な作業はVMwareで使い分ける二層構成をとる。Windowsホスト側のUX設定（komorebi、AutoHotkey、Ghostty、Flow Launcher）に加え、マニフェスト駆動のKaliパッケージ導入（coreとカテゴリ別バンドル）、WSL2 Kali向けのDocker Engine / Docker Composeセットアップ、検証・同期スクリプトを含む。詳細は[windows-ctf/README.md](windows-ctf/README.md)を参照してほしい。

## Supported Architectures

| Architecture | Package Manager | Status |
|--------------|-----------------|--------|
| Apple Silicon (aarch64-darwin) | Nix (unstable) | Full support |
| Intel Mac (x86_64-darwin) | Nix (unstable) | Full support |
| NixOS (x86_64-linux) | Nix (unstable) | Full support |
| Windows 11 + Kali (WSL2 / VMware) | apt + scripts | Supported |

## Quick Start

### macOS (darwin)

```bash
# Apply home-manager configuration
make home-manager-apply

# Apply nix-darwin system configuration
make nix-darwin-apply

# Update flake inputs
make flake-update-darwin
```

### NixOS

```bash
# Apply system configuration (includes home-manager)
make nixos-switch

# Build only (no activation)
make nixos-build

# Update flake inputs
make flake-update-nixos
```

### Nixvim (Standalone)

```bash
# Run Neovim with nixvim config
nix run ./nixvim

# Update nixvim flake
make flake-update-nixvim
```

## Home Kubernetes

NixOSホスト上で単一ノードのk3sを実行し、`kubernetes/`以下のマニフェストをFluxで同期する。初期ワークロードはJellyfinで、メディア原本は`/mnt/sda1/shares/media`を読み取り専用でマウントする。アクセス経路はTailscale Operatorのprivate Ingressに限定し、Funnelは使わない。構成の詳細とbootstrapの前提条件は[kubernetes/README.md](kubernetes/README.md)を参照する。

導入、秘密情報管理、Jellyfinの初期設定、バックアップと復元試験の手順は[Home Kubernetesの運用](docs/home-kubernetes.md)にまとめている。初回適用はx86_64 NixOS実機で`make nixos-build`を通してから実行する。現行の`kubernetes/`にはSOPS復号設定とOAuth Secretの雛形を含めている。実際のage公開鍵と暗号化済みOAuth Secretは利用者が作成してGitで管理し、age秘密鍵とクラスタ内の`sops-age` SecretはGit外に保管する。平文のOAuth secretはコミットも適用もしない。

## Documentation

Claude Codeのスキル群を`.claude/skills/`に配置しており、人間がMarkdownとして直接読むことも、Claude Codeから呼び出すこともできる。

| カテゴリ | スキル |
|----------|--------|
| Setup & Installation | `/installation`（Nixとdotfilesの導入） |
| System & Package Management | `/nix-operations`（Nix運用）、`/mise-guide`（miseバージョン管理） |
| Languages & Runtimes | `/languages-setup`（言語・ランタイム導入） |
| Editors & IDEs | `/vscode-setup`（VSCode）、`/cursor-setup`（Cursor / NixOS）、`/nixos-keybindings`（NixOSショートカット） |
| Tools & Utilities | `/npm-tools`（npm管理）、`/pre-commit-guide`（pre-commit）、`/atuin-guide`（Atuin）、`/zoxide-guide`（Zoxide）、`/zellij-worktree`（Zellij worktree運用） |
| Services | `/services-guide`（AeroSpace / macOS）、`/dashboard-guide`（ewwダッシュボード / NixOS）、`/fileserver-guide`（ファイルサーバー）、`/gitserver-guide`（Git SSHサーバー）、`/tailscale-acl`（Tailscale ACL） |
| Cheatsheets | `/hyprland-cheatsheet`（Hyprland）、`/nixvim-cheatsheet`（Nixvim） |

### Usage

Claude Codeからはスキル名を直接指定するか、自然言語で質問すると自動で参照される。

```bash
# Invoke skills directly
/installation
/nix-operations
/zellij-worktree

# Or ask naturally - Claude will reference them automatically
"How do I install Nix?"
"Show me zellij keybindings"
```

各スキルの本文は`.claude/skills/*/SKILL.md`として直接閲覧できる。

## Screenshot Shortcuts

- GNOME: `Super+Shift+S` opens the built-in screenshot UI; use `Enter` for full screen or drag to capture a region.
- Hyprland: `Alt+Shift+S` captures a region and `Alt+Shift+D` captures the full screen via `hyprshot`, saving under `~/Pictures/Screenshots` and copying to the clipboard. PrintScreen bindings remain available if the key exists.

## Main Tools

| カテゴリ | ツール |
|----------|--------|
| Package Management | [nix](https://nixos.org/), [home-manager](https://github.com/nix-community/home-manager), [nix-darwin](https://github.com/LnL7/nix-darwin), [mise](https://mise.jdx.dev/) |
| Development Tools | [pre-commit](https://pre-commit.com/), [gitleaks](https://github.com/gitleaks/gitleaks), [commitizen](https://github.com/commitizen/cz-cli), [cz-git](https://github.com/Zhengqbbb/cz-git) |
| Editors | [neovim](https://neovim.io/), [vscode](https://code.visualstudio.com/), [cursor](https://www.cursor.com/) (NixOS) |
| Terminals | [alacritty](https://github.com/alacritty/alacritty), [wezterm](https://github.com/wez/wezterm), [ghostty](https://github.com/ghostty-org/ghostty) |
| Terminal Multiplexers | [zellij](https://github.com/zellij-org/zellij), [tmux](https://github.com/tmux/tmux) |
| Shell Tools | [zsh](https://www.zsh.org/), [starship](https://starship.rs/), [sheldon](https://github.com/rossmacarthur/sheldon), [atuin](https://github.com/atuinsh/atuin) |
| Window Management | [AeroSpace](https://nikitabobko.github.io/AeroSpace/guide) (macOS), [JankyBorders](https://github.com/FelixKratz/JankyBorders), [AltTab](https://alt-tab-macos.netlify.app/), [eww](https://github.com/elkowar/eww) (NixOS/Hyprland) |
| Task Runner | [make](https://www.gnu.org/software/make/) |
