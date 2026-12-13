{ pkgs, ... }:
{
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      package = pkgs.qemu_kvm;
      swtpm.enable = true;
    };
  };
  programs.virt-manager.enable = true;

  # Rootless Docker only: the daemon runs as the user, so no docker group (which is
  # root-equivalent) and no second daemon. GPU containers work through CDI:
  # `docker run --device nvidia.com/gpu=all ...`
  virtualisation.docker.rootless = {
    enable = true;
    setSocketVariable = true;
    # Weekly: stopped containers, unused networks, dangling images; volumes are kept
    autoPrune.enable = true;
  };

  environment.systemPackages = with pkgs; [
    docker-compose
    virt-viewer
    spice
    spice-gtk
    virtio-win # Windows guest drivers
    OVMF # UEFI firmware for QEMU
    quickemu
  ];
}
