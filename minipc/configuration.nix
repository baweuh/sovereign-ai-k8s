{ config, lib, pkgs, ... }:
{
  networking.hostName = lib.mkForce "minipc";
  boot.kernelModules = [ "tun" "wireguard" ];

  services.tailscale.enable = true;

  systemd.tmpfiles.rules = [
    "d /var/lib/sovereign-ai/secrets 0700 root root -"
  ];

  networking.firewall = {
    enable = true;
    checkReversePath = "loose";
    trustedInterfaces = [ "cni0" "flannel-wg" "tailscale0" ];
    allowedTCPPorts = [ 6443 10250 ];
    allowedUDPPorts = [ 51820 ];
  };

  services.k3s = {
    enable = true;
    role = "server";
    tokenFile = "/var/lib/sovereign-ai/secrets/k3s-token";
    extraFlags = [
      "--disable=traefik"
      "--flannel-backend=wireguard-native"
      "--write-kubeconfig-mode=600"
    ];
    images = [
      config.services.k3s.package.airgap-images
    ];
  };

  environment.systemPackages = with pkgs; [
    kubectl
    kustomize
    openssl
    rsync
  ];
}
