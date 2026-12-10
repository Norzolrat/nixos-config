# Applications.

{ config, pkgs, lib, inputs, ... }:

let
  username = config.my.username;

  # Type MIME des conteneurs ZED! : ZEDFREE tourne dans Distrobox, dont l'hôte
  # ne lit pas les types MIME. Contenu repris du zed.xml du .deb ZEDFREE.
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

  # L'éditeur a republié le tarball 8.1.0 sans changer de version : hash
  # corrigé, à retirer quand nixpkgs le corrigera. Le patchelf de nixpkgs casse
  # ce binaire non-PIE : on ne change que l'interpréteur.
  anydeskFixed = pkgs.anydesk.overrideAttrs (old: {
    src = pkgs.fetchurl {
      url = old.src.url;
      hash = "sha256-zS5P2eyTHZY7cBW8mQ2Q6M0lXcx9VZZTtpG3Bb6u7IQ=";
    };
    postFixup = ''
      patchelf --set-interpreter $(cat $NIX_CC/nix-support/dynamic-linker) $out/bin/anydesk
      wrapProgram $out/bin/anydesk \
        --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath old.buildInputs} \
        --prefix PATH : ${lib.makeBinPath [ pkgs.lsb-release pkgs.pciutils ]} \
        --prefix GDK_BACKEND : x11 \
        --suffix PATH : ${lib.makeBinPath [ pkgs.net-tools ]} \
        --set GTK_THEME Adwaita
    '';
  });

  # Zen passe par le portail (donc Luciole) pour « Ouvrir » et « Enregistrer
  # sous » ; sans ça il garde sa fenêtre GTK. Valeur par défaut, modifiable
  # dans about:config. extraPrefs et pas extraPolicies : l'emballage du flake
  # Zen remplace le fichier de policies par un fichier vide.
  zenWithPortal = inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.default.override {
    extraPrefs = ''
      defaultPref("widget.use-xdg-desktop-portal.file-picker", 1);
    '';
  };

  # REA n'accepte que Ghidra 12.1.x, nixpkgs est en 12.2.
  ghidra121 = pkgs.ghidra-bin.overrideAttrs (old: rec {
    version = "12.1.4";
    src = pkgs.fetchzip {
      url = "https://github.com/NationalSecurityAgency/ghidra/releases/download/Ghidra_${version}_build/ghidra_${version}_PUBLIC_20260921.zip";
      hash = "sha256-ZD4Vs1i7BMvrneAbAiOc7F9iBj64Rbom+PaVO//TzK8=";
    };
  });
in
{
  imports = [ inputs.luciole.nixosModules.default ];

  # Gestionnaire de fichiers : Mod+E, dossiers, archives, téléphones (MTP via
  # gvfs), « Afficher dans le dossier » et fenêtres Ouvrir / Enregistrer
  # (portail, voir desktop.nix).
  programs.luciole.enable = true;

  # Thunderbird : même réglage que Zen, pour passer par Luciole.
  programs.thunderbird = {
    enable = true;
    preferences."widget.use-xdg-desktop-portal.file-picker" = 1;
    preferencesStatus = "default";
  };

  xdg.mime.defaultApplications = lib.genAttrs [
    "inode/directory"
    "application/zip"
    "application/x-tar"
    "application/x-7z-compressed"
    "application/vnd.rar"
    "application/x-rar"
    "application/x-rar-compressed"
    "application/x-compressed-tar"
    "application/x-bzip2-compressed-tar"
    "application/x-bzip-compressed-tar"
    "application/x-xz-compressed-tar"
    "application/x-zstd-compressed-tar"
    "application/gzip"
    "application/x-bzip2"
    "application/x-xz"
    "application/zstd"
  ] (_: "dev.noctalia.luciole.desktop");

  environment.systemPackages = with pkgs; [
    # Internet et communication
    zenWithPortal
    vesktop
    discord
    anydeskFixed
    teleport
    openvpn   # client CLI, hors NetworkManager

    # Bureautique et création
    onlyoffice-desktopeditors
    kdePackages.okular
    affine
    gimp
    freecad

    # Multimédia
    vlc
    spotify
    mkchromecast
    easyeffects
    pavucontrol

    # Fichiers et système
    mission-center
    btop
    fastfetch
    ddcutil
    piper   # réglage de la souris, via ratbagd
    bitwarden-desktop
    bitwarden-cli
    zedMimeType
    desktop-file-utils

    # Développement
    vscode-fhs   # FHS : les extensions qui embarquent des binaires fonctionnent
    alacritty
    git
    vim
    jq
    codex
    claude-code

    # Applications Windows
    bottles
    wineWow64Packages.stable
    winetricks

    # Rétro-ingénierie (REA)
    gdb
    frida-tools
    python3Packages.frida-python
    rizin
    binutils
    jdk21   # Ghidra cherche java dans le PATH
    ghidra121
    # cutter : build cassé avec Qt 6.12, à réessayer plus tard
  ];

  services.ratbagd.enable = true;

  # --- IA locale ---

  # Ollama sur l'iGPU (Vulkan), écoute seulement en local.
  # Plugin Noctalia « Assistant Panel » : OpenAI Compatible, Local Mode,
  # http://localhost:11434/v1/chat/completions, modèle qwen2.5:7b, sans clé.
  services.ollama = {
    enable = true;
    package = pkgs.ollama-vulkan;
    loadModels = [ "qwen2.5:7b" ];
  };

  # --- Mission Center ---
  # Équivalent déclaratif de « Run Additional Setup », dont le script ne peut
  # pas fonctionner sur NixOS.

  # Consommation CPU/iGPU : compteurs RAPL lisibles par tous. Compromis assumé
  # (PLATYPUS, CVE-2020-8694) : supprimer la règle pour l'annuler.
  services.udev.extraRules = ''
    SUBSYSTEM=="powercap", KERNEL=="intel-rapl*", RUN+="${pkgs.coreutils}/bin/chmod a+r /sys/%p/energy_uj"
  '';

  # Débit réseau par processus : nethogs avec ses capacités, réservé à wheel.
  security.wrappers.nethogs = {
    source = "${pkgs.nethogs}/bin/nethogs";
    capabilities = "cap_net_admin,cap_net_raw,cap_dac_read_search,cap_sys_ptrace+pe";
    owner = "root";
    group = "wheel";
    permissions = "u+rx,g+x";
  };

  # --- Réglages utilisateur ---

  home-manager.users.${username} = { config, ... }: {
    # Terminal de Noctalia. noctalia.toml est écrit par Noctalia : ne pas le
    # faire gérer par home-manager.
    programs.alacritty = {
      enable = true;
      settings = {
        general.import = [ "~/.config/alacritty/noctalia.toml" ];
        window = {
          padding = { x = 10; y = 10; };
          opacity = 0.95;
          decorations = "none";   # niri dessine les bordures
        };
        font = {
          normal.family = "JetBrainsMono Nerd Font";
          size = 11;
        };
        terminal.shell.program = "${pkgs.fish}/bin/fish";
      };
    };

    home.file.".config/vlc/vlcrc".text = lib.mkDefault ''
      [qt]
      qt-fs-screen=-1
    '';
  };
}
