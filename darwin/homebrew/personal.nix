{ ... }:
let
  packages = import ./packages.nix;
in
{
  homebrew.casks = packages.personalCasks;
}
