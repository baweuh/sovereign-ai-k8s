{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";

  outputs = { self, nixpkgs }: {
    nixosModules = {
      desktop = import ./desktop/configuration.nix;
      minipc = import ./minipc/configuration.nix;
    };
  };
}
