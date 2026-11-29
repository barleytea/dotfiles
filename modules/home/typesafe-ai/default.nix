{
  lib,
  pkgs,
  ...
}: let
  # この固定版は既存の手動配置と内容が一致するため、移行時にスキル本文を変えない。
  typesafeAISource = pkgs.fetchFromGitHub {
    owner = "typesafe-ai";
    repo = "skills";
    rev = "65a39f393687675ce170e6094757de20370365b9";
    hash = "sha256-Lh2Y90TFv+njKqo/g5WXEHw0Rk1jQSH5POqKtrvy5kM=";
  };

  typesafeAISkill = pkgs.stdenvNoCC.mkDerivation {
    pname = "typesafe-ai-skill";
    version = "0.5.7";
    src = typesafeAISource;

    dontBuild = true;

    installPhase = ''
      runHook preInstall
      cp -r skills/typesafe-ai "$out"
      runHook postInstall
    '';

    meta.license = lib.licenses.mit;
  };
in {
  home.file.".agents/skills/typesafe-ai".source = typesafeAISkill;
}
