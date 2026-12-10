# Applications et intégration du thème Noctalia
{ config, pkgs, lib, inputs, ... }:

let
  username = config.my.username;

  ###########################################################################
  # Type MIME des conteneurs chiffrés ZED! (PRIM'X)
  ###########################################################################
  # ZEDFREE tourne dans un conteneur Distrobox Ubuntu (cf. la section
  # Conteneurs de system.nix) et son .desktop exporté porte bien une ligne
  # MimeType=application/zed. Ça ne suffit pas : le .deb installe sa
  # définition de type dans le /usr/share/mime DU CONTENEUR, que l'hôte ne lit
  # jamais. Sans le doublon ci-dessous, l'hôte ignore qu'un *.zed est autre
  # chose qu'un binaire quelconque, xdg-mime répond application/octet-stream,
  # et Nautilus ne propose jamais ZEDFREE — même avec l'appli parfaitement
  # exportée.
  #
  # xdg.mime.enable est à true par défaut sur NixOS : tout paquet de
  # environment.systemPackages qui expose share/mime/packages/*.xml est agrégé
  # dans /run/current-system/sw/share/mime à l'activation, update-mime-database
  # compris. Rien d'autre à déclencher.
  #
  # Le contenu est recopié de /usr/share/mime/packages/zed.xml livré par
  # ZEDFREE-2025.1.14.Ubuntu24.04.amd64.deb, pas déduit de l'extension. Deux
  # écarts volontaires avec l'original :
  #   - l'espace de noms est écrit en défaut plutôt qu'en préfixe ns0:, les
  #     deux sont équivalents pour update-mime-database ;
  #   - <alias type="application/zed"/> est supprimé : l'original se déclare
  #     alias de lui-même, ce qui est un artefact de génération sans effet.
  # Le type est bien « application/zed » et PAS « application/x-zed » : c'est
  # une exception à la convention x- pour un type non enregistré à l'IANA.
  zedMimeType = pkgs.writeTextDir "share/mime/packages/zed-primx.xml" ''
    <?xml version="1.0" encoding="UTF-8"?>
    <mime-info xmlns="http://www.freedesktop.org/standards/shared-mime-info">
      <mime-type type="application/zed">
        <comment>ZED! container</comment>
        <comment xml:lang="fr">Conteneur chiffré ZED!</comment>
        <glob pattern="*.zed"/>
        <generic-icon name="zed-file"/>
      </mime-type>
    </mime-info>
  '';
in
{
  environment.systemPackages = with pkgs; [
    onlyoffice-desktopeditors
    vlc
    spotify
    gimp

    mkchromecast

    kdePackages.okular

    vesktop
    discord
    # Hash surchargé : l'éditeur a republié le tarball 8.1.0 sans changer de version.
    # À retirer dès que nixpkgs corrige son hash.
    (anydesk.overrideAttrs (old: {
      src = pkgs.fetchurl {
        url = old.src.url;
        hash = "sha256-zS5P2eyTHZY7cBW8mQ2Q6M0lXcx9VZZTtpG3Bb6u7IQ=";
      };
      # Le patchelf de nixpkgs (long rpath) corrompt cet exécutable non-PIE et
      # fait segfaulter ld.so. On ne change que l'interpréteur et les libs
      # passent par LD_LIBRARY_PATH.
      postFixup = ''
        patchelf --set-interpreter $(cat $NIX_CC/nix-support/dynamic-linker) $out/bin/anydesk
        wrapProgram $out/bin/anydesk \
          --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath old.buildInputs} \
          --prefix PATH : ${lib.makeBinPath [ pkgs.lsb-release pkgs.pciutils ]} \
          --prefix GDK_BACKEND : x11 \
          --suffix PATH : ${lib.makeBinPath [ pkgs.net-tools ]} \
          --set GTK_THEME Adwaita
      '';
    }))

    libsForQt5.qt5ct
    qt6Packages.qt6ct
    adwaita-icon-theme

    thunderbird
    vim
    codex
    claude-code
    bitwarden-desktop
    bitwarden-cli
    git
    fastfetch
    ddcutil
    affine

    teleport
    
    freecad

    bottles
    wineWowPackages.stable
    winetricks

    # Rétro-ingénierie (utilisés par REA)
    gdb
    frida-tools
    python3Packages.frida-python
    rizin
    # cutter : build cassé avec Qt 6.12 (uic: "AddressableItemList<>"), à réessayer plus tard
    binutils
    jdk21  # requis par Ghidra (analyzeHeadless cherche `java` dans le PATH)
    # REA n'accepte que Ghidra 12.1.x ; nixpkgs est en 12.2 -> on épingle 12.1.4
    (ghidra-bin.overrideAttrs (old: rec {
      version = "12.1.4";
      src = pkgs.fetchzip {
        url = "https://github.com/NationalSecurityAgency/ghidra/releases/download/Ghidra_${version}_build/ghidra_${version}_PUBLIC_20260921.zip";
        hash = "sha256-ZD4Vs1i7BMvrneAbAiOc7F9iBj64Rbom+PaVO//TzK8=";
      };
    }))

    piper
   
    r2modman

    mission-center

    zedMimeType

    desktop-file-utils
  ];

  services.ratbagd.enable = true;

  ###########################################################################
  # Mission Center — « Enabling Additional Values »
  ###########################################################################
  # Le bouton « Run Additional Setup » de Mission Center ne peut PAS marcher
  # sur NixOS : son script commence par #!/bin/bash (absent, d'où l'erreur
  # « No such file or directory »), pose des capacités sur un binaire du store
  # en lecture seule, écrit dans /etc/udev/rules.d que NixOS ne lit pas, et
  # appelle /usr/bin/chmod. Voici l'équivalent déclaratif de ses trois actions.
  #
  # 1. Ventilateurs (sensors-detect) : rien à faire, acpi_fan expose déjà
  #    fan1_input sur cette machine.

  # 2. Consommation CPU/iGPU : Mission Center lit les compteurs RAPL
  #    (energy_uj), que le noyau réserve à root.
  #    Compromis de sécurité ASSUMÉ : le noyau les a fermés à cause de
  #    PLATYPUS (CVE-2020-8694), une attaque par canal auxiliaire qui déduit des
  #    secrets de la consommation électrique. Elle suppose déjà du code malveillant
  #    exécuté sur la machine. Pour retirer ce compromis, supprimer cette règle :
  #    Mission Center n'affichera simplement plus la consommation CPU.
  services.udev.extraRules = ''
    SUBSYSTEM=="powercap", KERNEL=="intel-rapl*", RUN+="${pkgs.coreutils}/bin/chmod a+r /sys/%p/energy_uj"
  '';

  # 3. Débit réseau par processus : Mission Center lance « nethogs » (trouvé
  #    par le PATH), qui a besoin de capacités pour lire le trafic de tous les
  #    processus. Un wrapper NixOS dans /run/wrappers/bin, qui passe avant le
  #    reste du PATH, les lui donne — mêmes capacités que le script d'origine.
  #    Limité au groupe wheel plutôt qu'à tous les comptes, contrairement au
  #    script, puisque cap_dac_read_search et cap_sys_ptrace sont larges.
  security.wrappers.nethogs = {
    source = "${pkgs.nethogs}/bin/nethogs";
    capabilities = "cap_net_admin,cap_net_raw,cap_dac_read_search,cap_sys_ptrace+pe";
    owner = "root";
    group = "wheel";
    permissions = "u+rx,g+x";
  };

  # Spotify est unfree ; allowUnfree est déjà posé dans matebook-gt.nix.

  home-manager.users.${username} = { config, ... }: {

    ###########################################################################
    # Spotify + Spicetify
    ###########################################################################
    # Spicetify patche Spotify en place, ce qui est impossible dans le store
    # Nix en lecture seule. spicetify-nix reconstruit un paquet pré-patché,
    # c'est la seule voie viable ici. N'installe PAS pkgs.spotify en plus :
    # tu aurais deux Spotify concurrents.

    imports = [ inputs.spicetify-nix.homeManagerModules.default ];

    programs.spicetify =
      let
        spicePkgs = inputs.spicetify-nix.legacyPackages.${pkgs.stdenv.hostPlatform.system};
      in
      {
        enable = true;
        # Comfy est le thème attendu par le template Noctalia.
        # Vérifie le nom exact de l'attribut : `nix repl` puis
        #   :lf github:Gerg-L/spicetify-nix
        theme = spicePkgs.themes.comfy;
        enabledExtensions = with spicePkgs.extensions; [
          shuffle
          keyboardShortcut
        ];
      };

    # Réglages Noctalia (templates, wallpaper, etc.) : plus déclarés ici, cf.
    # le seed dans desktop.nix (Noctalia gère son settings.json lui-même après
    # le premier démarrage, cf. le commentaire à côté de home.activation).

    ###########################################################################
    # Thème GTK / Qt
    ###########################################################################
    # On pose une base cohérente ; Noctalia écrase les couleurs par-dessus.

    gtk = {
      enable = true;

      # adw-gtk3 et pas Adwaita : le template GTK de Noctalia n'écrit que des
      # variables libadwaita (window_bg_color, view_bg_color, …) dans
      # ~/.config/gtk-3.0/noctalia.css. Le thème Adwaita GTK3 d'origine les
      # ignore (il utilise theme_bg_color, etc.), donc TOUT ce qui est GTK3
      # restait en clair : les dialogues « Ouvrir » / « Enregistrer sous »
      # servis par xdg-desktop-portal-gtk, et le sélecteur de fichiers de
      # Zen/Firefox. Nautilus, lui, est GTK4/libadwaita, d'où son fond sombre
      # correct quand on l'ouvre directement. adw-gtk3 est le portage GTK3 de
      # libadwaita : il consomme les mêmes variables, les deux se rejoignent.
      theme = {
        name = "adw-gtk3-dark";
        package = pkgs.adw-gtk3;
      };

      iconTheme = {
        name = "Adwaita";
        package = pkgs.adwaita-icon-theme;
      };

      # adw-gtk3 ne fournit rien pour GTK4 : on ne lui impose pas de nom de
      # thème (c'est aussi le nouveau défaut de home-manager, ça enlève le
      # warning de dépréciation sur gtk.gtk4.theme).
      gtk4.theme = null;

      # Le hook GTK de Noctalia (assets/templates/gtk/apply.sh) ne pose
      # gtk-theme que s'il TROUVE le thème, en cherchant dans ~/.themes,
      # $XDG_DATA_HOME/themes, /usr/share/themes et $XDG_DATA_DIRS/*/themes.
      # Sur NixOS le thème n'est que dans le profil, donc visible uniquement
      # via XDG_DATA_DIRS — or noctalia.service démarre avec
      # graphical-session.target, avant que la session n'ait forcément importé
      # cet environnement. Quand la course est perdue, le hook journalise
      # « Theme not found, skipping GTK theme set », ne pose que color-scheme,
      # et l'apparence part de travers au démarrage.
      #
      # Le lien ci-dessous place le thème dans ~/.themes, le tout premier
      # chemin testé par le script et le seul qui ne dépende d'aucune variable
      # d'environnement. Voir [[gtk-theme-depends-on-xdg-data-dirs]].

      # Interrupteur natif GTK3, pour les applis qui choisissent leur variante
      # elles-mêmes plutôt que de suivre le nom du thème.
      gtk3.extraConfig.gtk-application-prefer-dark-theme = 1;
      gtk4.extraConfig.gtk-application-prefer-dark-theme = 1;
    };

    qt = {
      enable = true;
      platformTheme.name = "qtct";   # laisse Noctalia piloter les couleurs
    };

    # Les deux variantes, pour que le hook trouve aussi bien adw-gtk3 (clair)
    # que adw-gtk3-dark quand tu bascules avec Mod+Alt+D.
    home.file.".themes/adw-gtk3".source = "${pkgs.adw-gtk3}/share/themes/adw-gtk3";
    home.file.".themes/adw-gtk3-dark".source = "${pkgs.adw-gtk3}/share/themes/adw-gtk3-dark";

    # VLC : application Qt, il suivra le thème qt6ct.
    # Sur niri, forcer Wayland natif évite le tearing sur l'écran 120Hz :
    home.file.".config/vlc/vlcrc".text = lib.mkDefault ''
      [qt]
      qt-fs-screen=-1
    '';
  };
}
