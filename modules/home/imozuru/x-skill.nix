{pkgs}:
pkgs.stdenvNoCC.mkDerivation {
  pname = "imozuru-x-skill";
  version = "1.0.0";

  src = pkgs.fetchFromGitHub {
    owner = "MaryCache";
    repo = "imozuru-x";
    rev = "70a2587974c99a2692c7d04927ccd659f01776d6";
    hash = "sha256-dk1ACcb9Yrltd8If5DlHz92HMnR9mG7zxA5PYqYpSo0=";
  };

  patches = [./x-no-api-redirect.patch];

  dontBuild = true;
  doCheck = true;
  nativeCheckInputs = [pkgs.python3];
  checkPhase = ''
    runHook preCheck
    python3 -B -m unittest discover -s tests
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    cp -r skills/imozuru-x "$out"
    cp LICENSE "$out/LICENSE"
    runHook postInstall
  '';

  meta.license = pkgs.lib.licenses.mit;
}
