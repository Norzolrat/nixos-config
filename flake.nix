{
  description = "NixOS — Huawei MateBook GT (niri + noctalia)";

  inputs = {
    # unstable : requis par Noctalia, et noyau récent pour Meteor Lake.
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secure Boot
    lanzaboote = {
      url = "github:nix-community/lanzaboote";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Flake de sodiboo plutôt que le module nixpkgs.
    niri = {
      url = "github:sodiboo/niri-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Projets Noctalia (shell, écran de connexion, gestionnaire de fichiers,
    # compositeur), sur des versions publiées. Pour monter de version : changer
    # les tags, puis `nix flake lock` ; Noctalia et son écran de connexion vont
    # ensemble. Pas de follows : chacun garde son propre nixpkgs, ce qui permet
    # de télécharger les paquets depuis noctalia.cachix au lieu de les compiler.
    noctalia.url = "github:noctalia-dev/noctalia/v5.7.0";
    noctalia-greeter.url = "github:noctalia-dev/noctalia-greeter/v1.7.2";
    luciole.url = "github:noctalia-dev/luciole/v1.1.0";
    umbriel.url = "github:noctalia-dev/umbriel/v1.0.0";

    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        home-manager.follows = "home-manager";
      };
    };

    # Flatpak déclaratif, pour Sober (Roblox), disponible uniquement sur Flathub.
    nix-flatpak.url = "github:gmodena/nix-flatpak";
  };

  # Caches binaires : évite de recompiler niri et Noctalia.
  nixConfig = {
    extra-substituters = [
      "https://noctalia.cachix.org"
      "https://niri.cachix.org"
    ];
    extra-trusted-public-keys = [
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      "niri.cachix.org-1:Wv0OmO7PsuocRKzfDoJ3mulSl7Z6oezYhGhR+3W2964="
    ];
  };

  outputs = inputs@{ self, nixpkgs, home-manager, lanzaboote, niri, noctalia-greeter, nix-flatpak, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      # Propre au disque, absent d'un clone frais : message clair plutôt que
      # l'erreur Git de Nix.
      hardwareConfig =
        if builtins.pathExists ./hardware-configuration.nix
        then ./hardware-configuration.nix
        else throw ''
          hardware-configuration.nix est absent.

          Depuis l'ISO live, l'installation le génère toute seule :
              sudo install-matebook

          Sur une machine déjà installée :
              sudo nixos-generate-config --show-hardware-config \
                > hardware-configuration.nix
              git add hardware-configuration.nix

          (La construction de l'ISO, elle, n'en a pas besoin :
              nix build .#nixosConfigurations.iso.config.system.build.isoImage)
        '';
    in
    {
    # Shell de développement : nix develop
    devShells.${system}.default = pkgs.mkShell {
      name = "nixos-matebook";

      packages = with pkgs; [
        # Langage Nix
        nil                  # serveur LSP, à brancher dans VSCode
        nixpkgs-fmt          # formatage
        statix               # lint des anti-patterns
        deadnix              # code mort

        # Build et inspection
        nix-output-monitor   # `nom build` : sortie lisible
        nvd                  # diff entre deux générations
        nix-tree             # explorer une closure
        nix-diff
        cachix               # pousser tes propres builds

        # ISO et clés
        jq
        git
        sbctl                # clés Secure Boot — pour l'étape lanzaboote

        # home-manager en ligne de commande, pour tester un profil isolé
        home-manager.packages.${system}.default
      ];

      shellHook = ''
        echo "── nixos-matebook ─────────────────────────────"
        echo "  build-iso    construire l'ISO live + installeur"
        echo "  check        évaluer l'ISO sans la construire"
        echo "  lint         statix + deadnix"
        echo "  fmt          formater tous les .nix"
        echo "───────────────────────────────────────────────"

        # Cœurs bridés : mksquashfs alloue par thread, et à pleine charge le
        # pic mémoire a déjà tué la VM WSL. Arguments en plus pour écraser.
        build-iso() {
          nom build --cores 6 --max-jobs 4 \
            .#nixosConfigurations.iso.config.system.build.isoImage "$@"
        }
        # Seulement l'ISO : #matebook exige hardware-configuration.nix.
        check()  {
          nix eval --raw \
            .#nixosConfigurations.iso.config.system.build.toplevel.drvPath \
            && echo " — ISO évaluée sans erreur"
        }
        lint()   { statix check . ; deadnix .; }
        fmt()    { nixpkgs-fmt .; }
        export -f build-iso check lint fmt 2>/dev/null || true
      '';
    };

    # ISO live : nix build .#nixosConfigurations.iso.config.system.build.isoImage
    nixosConfigurations.iso = nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = { inherit inputs; };
      modules = [
        ./iso.nix
        niri.nixosModules.niri
        home-manager.nixosModules.home-manager
        noctalia-greeter.nixosModules.default
      ];
    };

    nixosConfigurations.matebook = nixpkgs.lib.nixosSystem {
      inherit system;
      specialArgs = { inherit inputs; };
      modules = [
        hardwareConfig                 # généré par install.sh, propre au disque
        ./options.nix
        ./system.nix                   # hostname, locale, flakes, gc
        ./boot.nix                     # systemd-boot, splash, démarrage rapide
        ./matebook-gt.nix              # le module matériel
        ./desktop.nix                  # niri, noctalia, session, thème
        ./apps.nix                     # applications
        ./gaming.nix                   # jeux, hors ISO
        ./secureboot.nix               # lanzaboote (à activer en 2e temps)

        lanzaboote.nixosModules.lanzaboote
        niri.nixosModules.niri
        home-manager.nixosModules.home-manager
        noctalia-greeter.nixosModules.default
        nix-flatpak.nixosModules.nix-flatpak
      ];
    };
  };
}
