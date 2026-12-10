# Secure Boot via lanzaboote, désactivé pour l'instant. Procédure, dans l'ordre :
#  1. Secure Boot désactivé dans le BIOS, tout valider avec systemd-boot.
#  2. sudo nix run nixpkgs#sbctl -- create-keys
#  3. enable = true ci-dessous, rebuild, puis : sudo nix run nixpkgs#sbctl -- verify
#  4. BIOS (F2) : Setup Mode ou effacer la Platform Key. Si aucune des deux
#     options n'existe, s'arrêter là : lanzaboote est impossible sur la machine.
#  5. Suspendre BitLocker côté Windows, puis :
#       sudo nix run nixpkgs#sbctl -- enroll-keys --microsoft
#     --microsoft est obligatoire (option ROM signée Microsoft de la 4070).
#     Ne jamais utiliser --yes-this-might-brick-my-machine.
#  6. Réactiver Secure Boot ; bootctl status doit afficher « enabled (user) ».
# Le module NVIDIA continuera de se charger : NixOS n'active pas le lockdown.

{ config, lib, pkgs, ... }:

{
  boot.lanzaboote = {
    enable = false;   # true à l'étape 3
    pkiBundle = "/var/lib/sbctl";
  };

  # Ne désactiver systemd-boot que si lanzaboote prend le relais (sinon NixOS
  # retombe sur GRUB et l'évaluation échoue).
  boot.loader.systemd-boot.enable =
    lib.mkIf config.boot.lanzaboote.enable (lib.mkForce false);

  environment.systemPackages = [ pkgs.sbctl ];
}
