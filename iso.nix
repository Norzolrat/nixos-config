# ISO live : démarre directement dans niri + Noctalia pour valider la machine
# sans toucher au disque. Image de 8 à 12 Go.

{ config, pkgs, lib, modulesPath, ... }:

{
  imports = [
    # Base sans environnement graphique (la variante graphical impose Plasma).
    "${modulesPath}/installer/cd-dvd/installation-cd-base.nix"

    ./options.nix
    ./desktop.nix
    ./apps.nix
    # Pas de gaming.nix : trop lourd, et rien à tester côté matériel.
  ];

  my.username = "nixos";   # imposé par le profil d'installation

  # Session niri automatique via greetd, au lieu du getty du profil.
  services.getty.autologinUser = lib.mkForce null;

  services.greetd.settings.initial_session = {
    command = "niri-session";
    user = config.my.username;
  };

  # --- Matériel ---

  boot.kernelPackages = lib.mkForce pkgs.linuxPackages_latest;
  boot.supportedFilesystems.zfs = lib.mkForce false;   # ZFS ne suit pas les noyaux récents

  hardware.enableAllFirmware = true;
  nixpkgs.config.allowUnfree = true;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  boot.kernelParams = [
    "pcie_ports=native"   # hotplug Thunderbolt / eGPU
    "nouveau.modeset=0"
  ];

  # Pas de pilote NVIDIA dans le live : nouveau prendrait la 4070 et figerait la
  # machine au démarrage de niri. lspci et boltctl suffisent pour voir la carte.
  boot.blacklistedKernelModules = [ "nouveau" ];

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      intel-media-driver
      vpl-gpu-rt
    ];
  };

  hardware.ipu6 = {
    enable = true;
    platform = "ipu6epmtl";
  };

  services.hardware.bolt.enable = true;
  hardware.sensor.iio.enable = true;

  # --- Outils d'installation et de diagnostic ---

  environment.systemPackages = with pkgs; [
    pciutils usbutils lshw dmidecode lm_sensors
    hw-probe libinput alsa-utils iw powertop
    gptfdisk parted gparted ntfs3g
    git vim wget curl
    evtest        # événements bruts du tactile et du stylet

    (writeShellScriptBin "test-hardware" (builtins.readFile ./test-hardware.sh))
    (writeShellScriptBin "install-matebook" (builtins.readFile ./install.sh))

    # Dépendances d'install.sh
    dosfstools
    e2fsprogs
    util-linux
    rsync
    nixos-install-tools
  ];

  environment.etc."nixos-flake".source = ./.;   # la config, utilisable hors ligne

  # image.baseName et non isoImage.isoName, ignoré sans erreur.
  image.baseName = lib.mkForce "nixos-matebook-live";

  isoImage = {
    volumeID = lib.mkForce "NIXOS_MBGT";
    makeEfiBootable = true;
    makeUsbBootable = true;
    squashfsCompression = "zstd -Xcompression-level 15";   # plus rapide que xz au boot
  };

  system.stateVersion = "25.11";
}
