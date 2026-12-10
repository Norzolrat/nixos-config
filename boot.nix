# Démarrage rapide et silencieux, avec splash Plymouth.
# systemd-boot est activé dans matebook-gt.nix.

{ config, lib, pkgs, ... }:

{
  # 1 s plutôt que 0 : le menu reste accessible pour revenir à une génération
  # précédente.
  boot.loader.timeout = lib.mkDefault 1;

  # Sinon init=/bin/sh depuis le menu contourne le mot de passe.
  boot.loader.systemd-boot.editor = false;

  # --- Splash Plymouth ---

  boot.plymouth = {
    enable = true;
    # Autres thèmes : lone, hexagon, cuts, spin, deus_ex, pixels, sphere,
    # connect (changer les deux occurrences).
    theme = "rings";
    themePackages = [
      (pkgs.adi1090x-plymouth-themes.override { selected_themes = [ "rings" ]; })
    ];
  };

  # --- Silence ---

  boot.kernelParams = [
    "quiet"
    "udev.log_level=3"
    "rd.udev.log_level=3"
    "vt.global_cursor_default=0"   # pas de curseur sous le splash
  ];

  boot.consoleLogLevel = 0;

  # Logs : Échap pendant le démarrage, ou journalctl -b après coup.

  # --- Temps de démarrage ---

  # Ne pas attendre le réseau au boot (plusieurs secondes en Wi-Fi).
  # À réactiver seulement en cas de montage réseau.
  systemd.services.NetworkManager-wait-online.enable = false;
  systemd.network.wait-online.enable = false;

  systemd.settings.Manager.DefaultTimeoutStartSec = "20s";
  systemd.settings.Manager.DefaultTimeoutStopSec = "10s";
}
