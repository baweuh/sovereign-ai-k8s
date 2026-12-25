{ config, lib, pkgs, ... }:
{
  options.sovereignAI.minipcAddress = lib.mkOption {
    type = lib.types.str;
    example = "192.168.50.10";
    description = "Adresse IP LAN du serveur K3s exécuté sur le Mini PC.";
  };

  config = {
    networking.hostName = lib.mkForce "desktop";

    boot.kernelModules = [ "amdgpu" "wireguard" ];

    hardware.graphics.enable = true;

    systemd.tmpfiles.rules = [
      "d /mnt/models-gguf 0755 root root -"
      "d /var/lib/sovereign-ai/secrets 0700 root root -"
    ];

    networking.firewall = {
      enable = true;
      checkReversePath = "loose";
      trustedInterfaces = [ "cni0" "flannel-wg" ];
      allowedTCPPorts = [ 10250 ];
      allowedUDPPorts = [ 51820 ];
    };

    services.k3s = {
      enable = true;
      role = "agent";
      serverAddr = "https://${config.sovereignAI.minipcAddress}:6443";
      tokenFile = "/var/lib/sovereign-ai/secrets/k3s-token";
      extraFlags = [
        "--node-label=gpu=amd"
        "--node-taint=gpu=amd:NoSchedule"
      ];
      images = [
        config.services.k3s.package.airgap-images
      ];
    };

    environment.systemPackages = with pkgs; [
      rocmPackages.rocm-smi
      vulkan-tools
    ];
  };
}
