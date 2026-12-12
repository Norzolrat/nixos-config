# Bureau : niri, Noctalia, session et thème.

{ config, pkgs, lib, inputs, ... }:

let
  username = config.my.username;

  # niri 25.08 exige libdisplay-info 0.2, retirée de nixpkgs : on la reconstruit
  # sous l'overlay de niri-flake (`.override` déclencherait l'assertion).
  # À retirer quand niri-flake acceptera la version de nixpkgs.
  pkgsWithOldDisplayInfo = pkgs.extend (final: prev: {
    libdisplay-info_0_2 = prev.libdisplay-info.overrideAttrs {
      version = "0.2.0";
      src = prev.fetchFromGitLab {
        domain = "gitlab.freedesktop.org";
        owner = "emersion";
        repo = "libdisplay-info";
        rev = "0.2.0";
        hash = "sha256-6xmWBrPHghjok43eIDGeshpUEQTuwWLXNHg7CnBUt3Q=";
      };
    };
  });
  niriPkgs = inputs.niri.overlays.niri pkgsWithOldDisplayInfo pkgsWithOldDisplayInfo;

  # Mod+M : amène Spotify (flottant) sur le bureau courant, ou le renvoie sur
  # le bureau « scratch » s'il y est déjà. Le lance s'il est fermé.
  spotifyToggle = pkgs.writeShellApplication {
    name = "spotify-toggle";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      window_id() {
        niri msg -j windows | jq -r 'first(.[] | select(.app_id == "spotify") | .id) // empty'
      }

      id=$(window_id)
      if [ -z "$id" ]; then
        niri msg action spawn -- spotify
        for _ in $(seq 50); do
          sleep 0.2
          id=$(window_id)
          [ -n "$id" ] && break
        done
        [ -n "$id" ] || exit 0
      fi

      workspaces=$(niri msg -j workspaces)
      read -r ws_id ws_idx ws_output < <(jq -r 'first(.[] | select(.is_focused)) | "\(.id) \(.idx) \(.output)"' <<<"$workspaces")
      win_ws=$(niri msg -j windows | jq -r --argjson id "$id" '.[] | select(.id == $id) | .workspace_id')
      win_output=$(jq -r --arg ws "$win_ws" '.[] | select((.id | tostring) == $ws) | .output' <<<"$workspaces")

      if [ "$win_ws" = "$ws_id" ]; then
        niri msg action move-window-to-workspace --window-id "$id" --focus false scratch
      else
        if [ "$win_output" = "$ws_output" ]; then
          niri msg action move-window-to-workspace --window-id "$id" --focus false "$ws_idx"
        else
          niri msg action move-window-to-monitor --id "$id" "$ws_output"
        fi
        niri msg action focus-window --id "$id"
      fi
    '';
  };

  # Mod+Alt+T (Umbriel) : rend opaque l'application active, ou la remet en
  # transparence. Umbriel n'a ni action d'opacité ni règle par fenêtre : le
  # script ajoute ou retire à chaud une règle « opacity = 1 » sur son app_id
  # (toutes ses fenêtres). Oublié au redémarrage d'Umbriel.
  umbrielOpacityToggle = pkgs.writeShellApplication {
    name = "umbriel-opacity-toggle";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      app_id=$(umbriel focused-window --json | jq -r '.app_id // empty')
      [ -n "$app_id" ] || exit 0

      # Règles actives, avec ou sans la règle opaque de cette application.
      rules=$(umbriel config get window_rule | jq -c --arg id "$app_id" '
        ("^" + ($id | gsub("(?<c>[.^$*+?()\\[\\]{}|\\\\])"; "\\\(.c)")) + "$") as $re
        | {match: {app_id: $re}, opacity: 1} as $opaque
        | if any(.[]; . == $opaque) then map(select(. != $opaque)) else . + [$opaque] end
      ')

      # Plus aucune application opaque : on revient aux règles du fichier.
      if ! jq -e 'any(.[]; keys == ["match", "opacity"] and (.match | keys) == ["app_id"] and .opacity == 1)' <<<"$rules" >/dev/null; then
        umbriel config unset window_rule || true
        exit 0
      fi

      # config set attend du TOML : conversion en tables en ligne.
      umbriel config set window_rule "$(jq -r '
        def toml:
          if type == "object" then
            "{" + (to_entries | map((.key | if test("^[A-Za-z0-9_-]+$") then . else tojson end) + " = " + (.value | toml)) | join(", ")) + "}"
          elif type == "array" then "[" + (map(toml) | join(", ")) + "]"
          else tojson end;
        toml
      ' <<<"$rules")"
    '';
  };
in
{
  imports = [ inputs.umbriel.nixosModules.default ];

  # --- niri ---

  programs.niri = {
    enable = true;
    package = niriPkgs.niri-stable;   # stable : pas de saut de version à chaque flake update
  };

  # --- Umbriel ---

  # Compositeur de Noctalia, en seconde session au choix sur l'écran de
  # connexion. Config : umbriel-config.toml (reliée plus bas).
  programs.umbriel.enable = true;

  # niri ne fournit pas de portail : gnome (capture d'écran) + gtk. Fenêtres
  # « Ouvrir / Enregistrer » : Luciole, gtk en secours (même règle que la
  # config de portails livrée avec Umbriel).
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-gnome
      xdg-desktop-portal-gtk
    ] ++ [ config.programs.luciole.package ];
    config.niri = {
      default = [ "gnome" "gtk" ];
      "org.freedesktop.impl.portal.FileChooser" = [ "luciole" "gtk" ];
    };
  };

  # --- Écran de connexion ---

  # Pas de palette ni de fond déclarés ici : ils viennent de `noctalia msg
  # greeter-sync` et seraient figés sinon. Ne pas définir services.greetd en dur.
  services.displayManager.noctalia-greeter = {
    enable = true;
    settings = {
      # Session présélectionnée (Niri, Umbriel ou Steam au choix). Sans cette
      # ligne, l'écran de connexion reprend la dernière session utilisée.
      session.default = "Umbriel";

      cursor = {
        theme = "Bibata-Modern-Classic";
        size = 24;
        path = "${pkgs.bibata-cursors}/share/icons";
      };
      appearance = {
        theme_mode = "dark";
        font_family = "DejaVu Sans Mono";
        hide_logo = true;
        # Le sélecteur de thème n'est pas masquable ; « Synced » annule un
        # changement accidentel au redémarrage.
        scheme = "Synced";
      };
    };
  };

  # --- Utilisateur et shell ---

  programs.fish.enable = true;   # inscrit fish dans /etc/shells, requis par greetd
  users.users.${username} = {
    isNormalUser = true;
    shell = pkgs.fish;
    extraGroups = [ "wheel" "networkmanager" "video" "input" "docker" "libvirtd" ];
  };

  security.polkit.enable = true;
  services.gnome.gnome-keyring.enable = true;
  security.pam.services.greetd.enableGnomeKeyring = true;

  # --- Réseau, Bluetooth, batterie (requis par les widgets Noctalia) ---

  networking.networkmanager.enable = true;
  networking.networkmanager.plugins = [ pkgs.networkmanager-openvpn ];  # profils .ovpn

  hardware.bluetooth = {
    enable = true;
    powerOnBoot = true;
    settings = {
      General = {
        Experimental = true;         # batterie des appareils visible dans Noctalia
        MultiProfile = "multiple";   # A2DP (musique) et HFP (micro) en même temps
        FastConnectable = true;      # reconnexion rapide des appareils appairés
      };
      Policy = {
        AutoEnable = true;
        ReconnectAttempts = 7;
        ReconnectIntervals = "1,2,4,8,16,32,64";
      };
    };
  };

  # Micro d'un casque BT : le choisir directement dans l'application, pas via
  # « Easy Effects Source » (le casque resterait en A2DP, micro muet).
  # Ne pas poser bluetooth.autoswitch-to-headset-profile = false : ça retire le micro.

  services.upower.enable = true;

  # --- Périphériques amovibles ---

  # udisks2 monte, udiskie (plus bas) déclenche l'automontage, gvfs gère les
  # téléphones en MTP (libmtp donne les droits sur le périphérique USB).
  services.udisks2.enable = true;
  services.gvfs.enable = true;
  services.udev.packages = [ pkgs.libmtp.out ];
  boot.supportedFilesystems.ntfs = true;   # écriture sur les disques NTFS

  # --- Outils de session (Noctalia, raccourcis niri) et thème ---

  environment.systemPackages = [
    inputs.noctalia.packages.${pkgs.stdenv.hostPlatform.system}.default
    # Sans lui, aucune application X11 ne démarre (Steam, certains jeux, Java).
    inputs.niri.packages.${pkgs.stdenv.hostPlatform.system}.xwayland-satellite-stable
  ] ++ (with pkgs; [
    wl-clipboard
    cliphist
    grim
    slurp
    wlsunset
    brightnessctl
    libnotify
    fuzzel            # lanceur de secours
    tesseract         # OCR (Mod+Shift+T)
    hyprpicker        # pipette (Mod+Shift+C)
    wf-recorder       # enregistrement d'écran
    spotifyToggle     # Mod+M
    umbrielOpacityToggle  # Mod+Alt+T (Umbriel)

    bibata-cursors
    libsForQt5.qt5ct
    qt6Packages.qt6ct
    adwaita-icon-theme
  ]);

  # --- Saisie ---

  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = with pkgs; [ fcitx5-gtk ];
    fcitx5.waylandFrontend = true;   # frontend Wayland natif, pas le pont X11
  };

  # --- Wayland ---

  # XDG_CURRENT_DESKTOP n'est pas fixé ici : niri et Umbriel le posent eux-mêmes.
  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";           # Electron (VSCode…) en Wayland natif
    MOZ_ENABLE_WAYLAND = "1";       # Zen
    QT_QPA_PLATFORM = "wayland";
  };

  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    inter
    noto-fonts
    noto-fonts-color-emoji
  ];

  # --- home-manager ---

  home-manager.useGlobalPkgs = true;
  home-manager.useUserPackages = true;
  home-manager.extraSpecialArgs = { inherit inputs; };

  home-manager.users.${username} = { config, lib, pkgs, ... }: {
    home.stateVersion = "25.11";

    imports = [ inputs.noctalia.homeModules.default ];

    # Noctalia v5 : rendu dans ~/.config/noctalia/config.toml, modifiable à
    # chaud depuis le menu Settings.
    programs.noctalia = {
      enable = true;
      systemd.enable = true;   # journalctl --user -u noctalia

      settings = {
        theme = {
          mode = "dark";
          source = "wallpaper";   # palette tirée du fond, recopiée par greeter-sync

          templates = {
            enable_builtin_templates = true;
            # Identifiants : noctalia theme --list-templates
            builtin_ids = [ "gtk3" "gtk4" "qt" "alacritty" "btop" ];
            enable_community_templates = true;
          };
        };

        wallpaper = {
          enabled = true;
          directory = "${config.home.homeDirectory}/Pictures/Wallpapers";
          fill_mode = "crop";
        };

        # Widgets de plugins (calculator, mini-docker, keybind-cheatsheet) à
        # rajouter ici sous l'identifiant donné par `noctalia msg plugins list`.
        bar.main = {
          position = "top";
          start = [ "sysmon" "active_window" ];
          center = [ "workspaces" "privacy" ];
          end = [
            "tray"
            "bluetooth"
            "network"
            "notifications"
            "battery"
            "volume"
            "brightness"
            "clock"
          ];
        };

        nightlight.enabled = true;

        # Écran éteint à 10 min, verrouillage à 11 min. Pas de veille : elle est
        # interdite dans matebook-gt.nix.
        idle.behavior = {
          "screen-off" = {
            enabled = true;
            timeout = 600;
            action = "screen_off";
          };
          lock = {
            enabled = true;
            timeout = 660;
            action = "lock";
          };
        };
      };
    };

    # Thème GTK / Qt : base sombre, Noctalia applique ses couleurs par-dessus.
    gtk = {
      enable = true;

      # adw-gtk3 plutôt qu'Adwaita : seul thème GTK3 qui lit les couleurs
      # libadwaita écrites par Noctalia (sinon les dialogues restent clairs).
      theme = {
        name = "adw-gtk3-dark";
        package = pkgs.adw-gtk3;
      };

      iconTheme = {
        name = "Adwaita";
        package = pkgs.adwaita-icon-theme;
      };

      gtk4.theme = null;   # adw-gtk3 ne fournit rien pour GTK4

      gtk3.extraConfig.gtk-application-prefer-dark-theme = 1;
      gtk4.extraConfig.gtk-application-prefer-dark-theme = 1;
    };

    qt = {
      enable = true;
      platformTheme.name = "qtct";   # couleurs pilotées par Noctalia
    };

    # Le hook GTK de Noctalia ne trouve le thème de façon fiable que dans
    # ~/.themes (XDG_DATA_DIRS n'est pas toujours prêt à son démarrage).
    home.file.".themes/adw-gtk3".source = "${pkgs.adw-gtk3}/share/themes/adw-gtk3";
    home.file.".themes/adw-gtk3-dark".source = "${pkgs.adw-gtk3}/share/themes/adw-gtk3-dark";

    programs.fish = {
      enable = true;
      shellAliases = {
        rebuild = "sudo nixos-rebuild switch --flake ~/nixos#matebook";
        rebuild-test = "sudo nixos-rebuild test --flake ~/nixos#matebook";
      };
      # any-nix-shell garde fish dans nix-shell / nix develop. Le test évite une
      # erreur dans les conteneurs Distrobox, où il est absent.
      interactiveShellInit = ''
        set -g fish_greeting
        if command -q any-nix-shell
          any-nix-shell fish --info-right | source
        end
      '';
    };

    home.packages = [ pkgs.any-nix-shell ];

    # Automontage des clés et disques USB.
    services.udiskie = {
      enable = true;
      automount = true;
      notify = true;
      tray = "auto";   # icône seulement quand un périphérique est branché
    };

    # Un lien par image : le dossier reste inscriptible.
    home.file."Pictures/Wallpapers/default.png".source = ./wallpapers/default.png;
    home.file."Pictures/Wallpapers/default.jpg".source = ./wallpapers/default.jpg;
    home.file.".config/wallpapers/default.png".source = ./wallpapers/default.png;  # fond par défaut de Noctalia

    programs.niri.config = builtins.readFile ./niri-config.kdl;
    xdg.configFile."umbriel/config.toml".source = ./umbriel-config.toml;
  };
}
