# Jeux. Hors ISO : plusieurs Go, et rien à y tester côté matériel.

{ config, pkgs, ... }:

let
  username = config.my.username;

  # Bascule sur la RTX 4070 si l'eGPU est piloté, sinon ne fait rien. Évalué au
  # lancement du lanceur, hérité par les jeux : relancer le lanceur après avoir
  # branché le dock, et le quitter avant de le débrancher.
  # Mêmes variables que prime-run (matebook-gt.nix).
  offloadIfEgpu = ''
    if [ -n "$(ls -A /proc/driver/nvidia/gpus 2>/dev/null)" ]; then
      export __NV_PRIME_RENDER_OFFLOAD=1
      export __GLX_VENDOR_LIBRARY_NAME=nvidia
      export __VK_LAYER_NV_optimus=NVIDIA_only
      export VK_LOADER_DRIVERS_SELECT='*nvidia*'
    fi
  '';

  # Hytale : Flatpak installé à la main (flatpak install --user), hors
  # nix-flatpak. Un Flatpak n'hérite pas de l'environnement, d'où les --env.
  # Après une mise à jour du pilote NVIDIA : flatpak update (extension GL de la
  # même version), sinon le jeu retombe sur Mesa.
  hytale = pkgs.writeShellScriptBin "hytale" ''
    env_args=()
    if [ -n "$(ls -A /proc/driver/nvidia/gpus 2>/dev/null)" ]; then
      env_args=(
        --env=__NV_PRIME_RENDER_OFFLOAD=1
        --env=__GLX_VENDOR_LIBRARY_NAME=nvidia
        --env=__VK_LAYER_NV_optimus=NVIDIA_only
        '--env=VK_LOADER_DRIVERS_SELECT=*nvidia*'
      )
    fi
    # Cache de shaders sans limite, comme sur l'hôte.
    env_args+=(
      --env=__GL_SHADER_DISK_CACHE=1
      --env=__GL_SHADER_DISK_CACHE_SIZE=100000000000
      --env=__GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1
    )
    exec flatpak run "''${env_args[@]}" \
      --branch=master --arch=x86_64 \
      --command=hytale-launcher-wrapper \
      com.hypixel.HytaleLauncher "$@"
  '';
in
{
  # --- Steam ---

  programs.steam = {
    enable = true;
    package = pkgs.steam.override { extraProfile = offloadIfEgpu; };
    gamescopeSession.enable = true;
    remotePlay.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
    extraPackages = with pkgs; [ mangohud ];
  };

  programs.gamemode.enable = true;

  # --- Lanceurs ---

  environment.systemPackages = [
    # Heroic (Epic, GOG, Amazon) tourne dans le même FHS que Steam : ce qu'il
    # doit exécuter passe par extraPkgs / extraLibraries. Il télécharge
    # lui-même ses runners (Proton-GE…).
    (pkgs.heroic.override {
      # heroic ne transmet pas extraProfile : on remplace son exécutable par un
      # lanceur qui fait la détection de l'eGPU.
      heroic-unwrapped = pkgs.symlinkJoin {
        name = "heroic-unwrapped-egpu-${pkgs.heroic-unwrapped.version}";
        inherit (pkgs.heroic-unwrapped) version meta;
        paths = [ pkgs.heroic-unwrapped ];
        postBuild = ''
          rm $out/bin/heroic
          ln -s ${pkgs.writeShellScript "heroic" ''
            ${offloadIfEgpu}
            exec ${pkgs.heroic-unwrapped}/bin/heroic "$@"
          ''} $out/bin/heroic
        '';
      };

      extraPkgs = p: with p; [
        gamemode
        gamescope
        mangohud
        winetricks
        # requis par winetricks
        cabextract
        p7zip
        unzip
        curl
      ];

      # En 64 et 32 bits, sinon GameMode décroche sur les jeux 32 bits.
      extraLibraries = p: with p; [ gamemode ];
    })

    # Minecraft : Prism (comptes Microsoft, Java, import des modpacks CurseForge).
    (pkgs.symlinkJoin {
      name = "prismlauncher-egpu";
      paths = [ pkgs.prismlauncher ];
      postBuild = ''
        rm $out/bin/prismlauncher
        ln -s ${pkgs.writeShellScript "prismlauncher" ''
          ${offloadIfEgpu}
          exec ${pkgs.prismlauncher}/bin/prismlauncher "$@"
        ''} $out/bin/prismlauncher
      '';
    })

    hytale
    pkgs.r2modman   # mods Thunderstore
  ];

  # --- Flatpak : Sober (Roblox) et CurseForge ---

  # Sober n'existe que sur Flathub ; ses mises à jour échappent à flake.lock.
  # CurseForge n'est pas forcé sur la 4070 : passer par Prism pour ça.
  services.flatpak = {
    enable = true;
    remotes = [{
      name = "flathub";
      location = "https://dl.flathub.org/repo/flathub.flatpakrepo";
    }];
    packages = [ "org.vinegarhq.Sober" "com.overwolf.curseforge" ];
    update.auto.enable = false;   # mises à jour manuelles : flatpak update
  };

  # --- Raccourcis ---

  home-manager.users.${username} = {
    programs.fish.shellAliases = {
      sober = "flatpak run org.vinegarhq.Sober";
      roblox = "flatpak run org.vinegarhq.Sober";
    };

    # Entrée de menu Hytale qui passe par le wrapper. Dans ~/.local/share pour
    # masquer celle exportée par Flatpak (même identifiant).
    xdg.dataFile."applications/com.hypixel.HytaleLauncher.desktop".text = ''
      [Desktop Entry]
      Type=Application
      Name=Hytale Launcher
      Comment=Official launcher for Hytale
      Exec=hytale
      Icon=com.hypixel.HytaleLauncher
      Terminal=false
      Categories=Game;
      Keywords=hytale;game;launcher;hypixel;
      StartupWMClass=com.hypixel.HytaleLauncher
    '';
  };
}
