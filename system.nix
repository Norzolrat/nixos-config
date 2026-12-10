# Réglages système de la machine installée (hors matériel).

{ config, lib, pkgs, ... }:

{
  networking.hostName = "matebook";

  # --- Nix ---

  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];

    # Mêmes caches que le nixConfig du flake, connus du démon.
    substituters = [
      "https://cache.nixos.org"
      "https://noctalia.cachix.org"
      "https://niri.cachix.org"
    ];
    trusted-public-keys = [
      "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      "niri.cachix.org-1:Wv0OmO7PsuocRKzfDoJ3mulSl7Z6oezYhGhR+3W2964="
    ];
    trusted-users = [ "root" "@wheel" ];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };
  nix.optimise.automatic = true;

  # --- Localisation ---

  time.timeZone = "Europe/Paris";

  # Interface en anglais, formats français.
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "fr_FR.UTF-8";
    LC_MEASUREMENT = "fr_FR.UTF-8";
    LC_MONETARY = "fr_FR.UTF-8";
    LC_NAME = "fr_FR.UTF-8";
    LC_NUMERIC = "fr_FR.UTF-8";
    LC_PAPER = "fr_FR.UTF-8";
    LC_TELEPHONE = "fr_FR.UTF-8";
    LC_TIME = "fr_FR.UTF-8";
  };

  console.keyMap = "us";   # comme le xkb de niri-config.kdl

  # --- Mémoire ---

  zramSwap.enable = true;   # zram plutôt qu'une partition de swap

  # --- Conteneurs ---

  virtualisation.docker.enable = true;

  # Distrobox, pour ZEDFREE (distribué uniquement en .deb). Backend forcé sur
  # docker : l'autodétection préférerait podman s'il était un jour installé.
  # Ne déclarer QUE container_manager : le distrobox.conf de nixpkgs monte /nix
  # dans le conteneur et ne doit pas être écrasé.
  environment.etc."distrobox/distrobox.conf".text = ''
    container_manager="docker"
  '';
  environment.sessionVariables.DBX_CONTAINER_MANAGER = "docker";
  environment.systemPackages = [ pkgs.distrobox ];

  # --- Machines virtuelles ---

  virtualisation.libvirtd.enable = true;
  programs.virt-manager.enable = true;

  # --- VPN maillé ---

  # ZeroTier (le module ouvre l'UDP 9993) : sudo zerotier-cli join <ID réseau>
  # Hamachi a été retiré : il cassait la pile réseau. Ne pas le remettre.
  services.zerotierone.enable = true;

  # --- Comptes ---

  # Pas de mot de passe dans le dépôt (il finirait lisible dans /nix/store) :
  # install.sh les demande, puis passwd.
  security.sudo.wheelNeedsPassword = true;

  system.stateVersion = "25.11";
}
