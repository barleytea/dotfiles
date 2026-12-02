{
  config,
  lib,
  pkgs,
  ...
}: let
  # 共通 AGENTS.md は Claude / Gemini / Codex / Copilot で共有し、Codex固有の指示を末尾に追加する。
  # import はビルド評価時にファイルを読むため、実行時のホームディレクトリ文字列
  # ではなく、このファイル自身からの相対 Nix パスで参照する必要がある。
  renderedAgents = import ../claude/config/render-agents.nix {inherit pkgs;};
  renderedCodexAgents = pkgs.runCommand "codex-AGENTS.md" {} ''
    ${pkgs.coreutils}/bin/cat "${renderedAgents}" "${./AGENTS.md}" > "$out"
  '';
  awsReadonlyScripts = import ../aws-readonly/scripts.nix {
    inherit pkgs;
    homePath = config.home.homeDirectory;
    profileMapPath = "${config.xdg.configHome}/aws-readonly/profiles.json";
  };
  awsReadonlyHooks = pkgs.writeText "codex-aws-readonly-hooks.json" (builtins.toJSON {
    hooks.PreToolUse = [
      {
        matcher = "Bash";
        hooks = [
          {
            type = "command";
            command = "${awsReadonlyScripts.awsReadonlyGuard}/bin/aws-readonly-guard";
            timeout = 5;
            statusMessage = "Checking AWS CLI policy";
          }
        ];
      }
    ];
  });
  codexActivationPath = builtins.concatStringsSep ":" [
    "${pkgs.git}/bin"
    "${pkgs.jq}/bin"
    "${config.home.homeDirectory}/.npm-global/bin"
    "${config.xdg.dataHome}/mise/shims"
    "${config.xdg.dataHome}/mise/installs/node/lts/bin"
  ];

  # Claude Code の auto mode + sandbox 方針を Codex CLI の語彙に合わせたもの。
  # - model = "gpt-5.6-terra": メインセッションのデフォルトモデル
  # - approval_policy = "on-request": モデルが必要と判断したときだけ確認を求める
  #   （Claude Code の auto mode に相当）
  # - sandbox_mode = "workspace-write": 書き込みはワークスペース配下に限定
  #   （danger-full-access は使わない）
  # - sandbox_workspace_write.network_access = true: Codex のサンドボックスは
  #   ドメイン単位の許可リストを持たないため、Claude Code の allowedDomains
  #   ほど細かくは絞れない。ネットワークが必要な作業（依存関係の取得等）を
  #   妨げないよう on にしている
  # - agents.default_subagent_model = "gpt-5.6-luna": サブエージェントの既定
  #   モデル（Claude Code の CLAUDE_CODE_SUBAGENT_MODEL に相当）。個別の
  #   サブエージェントは ~/.codex/agents/*.toml の model で上書きできる
  #
  # モデル名は OpenAI 側のリネームで頻繁に変わる（このマシンの
  # ~/.codex/config.toml には gpt-5.3-codex → gpt-5.4 → gpt-5.6-terra という
  # notice.model_migrations の履歴が残っている）。無効化したら
  # `codex` の TUI でモデル一覧を確認し、この2箇所を更新すること。
  #
  # TOML は `[section]` 以降に現れる key をすべてそのセクションに属するものと
  # 解釈するため、root レベルのキー（scalars）と table（sections）を分けて
  # 管理し、「base scalars → 既存ファイルの root 残り → base tables → 既存
  # ファイルの table 残り」の順で結合する。table を root キーより先に置くと、
  # 後から追記する既存ファイルの root キーが誤って table 配下に取り込まれる。
  codexConfigScalars = pkgs.writeText "codex-config-scalars" ''
    model = "gpt-6-luna"
    approval_policy = "on-request"
    approvals_reviewer = "auto_review"
    sandbox_mode = "workspace-write"
  '';
  codexConfigTables = pkgs.writeText "codex-config-tables" ''
    [sandbox_workspace_write]
    network_access = true

    [agents]
    default_subagent_model = "gpt-6-luna"
  '';
in {
  home.file.".local/bin/aws-readonly".source = "${awsReadonlyScripts.awsReadonly}/bin/aws-readonly";
  home.file.".codex/rules/aws-readonly.rules".source = ./rules/aws-readonly.rules;

  home.activation.configureCodex = lib.hm.dag.entryAfter ["writeBoundary"] ''
    codex_dir="${config.home.homeDirectory}/.codex"
    codex_config="$codex_dir/config.toml"
    tmp_config="$(${pkgs.coreutils}/bin/mktemp)"

    ${pkgs.coreutils}/bin/cat '${codexConfigScalars}' > "$tmp_config"
    if [ -f "$codex_config" ]; then
      # 既存ファイルのうち root レベル（最初の [section] より前）から
      # 管理下のキーを除いたものを追記する
      ${pkgs.gawk}/bin/awk '
        /^\[/ { exit }
        /^[[:space:]]*(model|approval_policy|approvals_reviewer|sandbox_mode)[[:space:]]*=/ { next }
        { print }
      ' "$codex_config" >> "$tmp_config"
    fi

    ${pkgs.coreutils}/bin/cat '${codexConfigTables}' >> "$tmp_config"
    if [ -f "$codex_config" ]; then
      # 既存ファイルのうち最初の [section] 以降から、管理下のテーブルを除いたものを追記する
      ${pkgs.gawk}/bin/awk '
        BEGIN { started = 0; skip_section = 0 }
        /^\[/ {
          started = 1
          skip_section = ($0 ~ /^\[sandbox_workspace_write\]/ || $0 ~ /^\[agents\]/)
        }
        !started { next }
        skip_section { next }
        { print }
      ' "$codex_config" >> "$tmp_config"
    fi

    $DRY_RUN_CMD ${pkgs.coreutils}/bin/mkdir -p "$codex_dir"
    $DRY_RUN_CMD ${pkgs.coreutils}/bin/install -m 600 "$tmp_config" "$codex_config"
    $DRY_RUN_CMD ${pkgs.coreutils}/bin/rm -f "$tmp_config"

    # Orca が管理する hooks.json の他の hook を残して AWS ガードを追加する。
    $DRY_RUN_CMD ${pkgs.bash}/bin/bash -c '
      PATH="${pkgs.jq}/bin:$PATH" ${pkgs.bash}/bin/bash "${./merge-hooks.sh}" "$1" "$2"
    ' _ "$codex_dir/hooks.json" "${awsReadonlyHooks}"

    # 共通指示にCodex固有の指示を追加し、グローバル指示として配備する。
    $DRY_RUN_CMD ${pkgs.coreutils}/bin/ln -sf "${renderedCodexAgents}" "${config.home.homeDirectory}/.codex/AGENTS.md"

    # activation は非対話シェルのため、Codex CLI と marketplace 用 git / jq を PATH に補う。
    $DRY_RUN_CMD ${pkgs.bash}/bin/bash -c '
      PATH="${codexActivationPath}:$PATH" ${pkgs.bash}/bin/bash "${./install-plugins.sh}"
    '
  '';
}
