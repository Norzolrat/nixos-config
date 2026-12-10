# Matériel : Huawei MateBook GT (Core Ultra 7 155H, Meteor Lake)
# et eGPU NVIDIA RTX 4070 en Thunderbolt.

{ config, lib, pkgs, ... }:

{
  nixpkgs.config.allowUnfree = true;

  # --- Noyau et firmware ---

  # v4l2loopback (tiré par hardware.ipu6) installe ses propres modules.*, en
  # conflit avec ceux du noyau. À retirer quand nixpkgs aura corrigé le paquet.
  boot.kernelPackages = pkgs.linuxPackages_latest.extend (self: super: {
    v4l2loopback = super.v4l2loopback.overrideAttrs (old: {
      postInstall = (old.postInstall or "") + ''
        rm -f $out/lib/modules/*/modules.*
      '';
    });
  });

  hardware.enableAllFirmware = true;
  hardware.cpu.intel.updateMicrocode = true;

  boot.kernelParams = [
    "pcie_ports=native"   # hotplug Thunderbolt de l'eGPU
    "nouveau.modeset=0"
  ];

  # nouveau ne sait pas initialiser la 4070 au bout du tunnel Thunderbolt.
  boot.blacklistedKernelModules = [ "nouveau" ];

  # --- Boot ---

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 10;

  security.tpm2.enable = true;

  # --- iGPU Intel Arc ---

  hardware.graphics = {
    enable = true;
    enable32Bit = true;
    extraPackages = with pkgs; [
      intel-media-driver      # VA-API (iHD)
      vpl-gpu-rt              # QSV
      intel-compute-runtime   # OpenCL
    ];
  };

  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "iHD";

    # Cache de shaders NVIDIA sans limite ni purge, sinon les jeux recompilent
    # leurs shaders à chaque lancement. Pris en compte au login suivant.
    __GL_SHADER_DISK_CACHE = "1";
    __GL_SHADER_DISK_CACHE_SIZE = "100000000000";  # 100 Go
    __GL_SHADER_DISK_CACHE_SKIP_CLEANUP = "1";
  };

  # --- eGPU NVIDIA RTX 4070 ---

  services.hardware.bolt.enable = true;   # premier branchement : boltctl enroll <uuid>

  # Wayland pur : les modules nvidia ne sont pas chargés au boot mais par udev
  # quand la carte apparaît. Sans dock, pas de pilote.
  services.xserver.videoDrivers = [ "nvidia" ];

  hardware.nvidia = {
    # Module FERMÉ sans firmware GSP : avec GSP (imposé par le module ouvert),
    # le lien Thunderbolt tombe ~7 s après le chargement du pilote.
    # Ne pas repasser à open = true.
    open = false;
    gsp.enable = false;
    moduleParams.nvidia.NVreg_EnableGpuFirmware = 0;
    modesetting.enable = true;
    nvidiaSettings = true;
    package = config.boot.kernelPackages.nvidiaPackages.stable;
    # En changeant de branche de pilote, vérifier que ibt=off n'apparaît pas
    # dans boot.kernelParams.

    # Sinon les écrans de l'eGPU restent noirs au réveil.
    powerManagement.enable = true;
  };

  # --- Audio (SOF + Realtek ALC256) ---

  security.rtkit.enable = true;
  services.pulseaudio.enable = false;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # Si les haut-parleurs posent problème, essayer dans boot.extraModprobeConfig :
  #   options snd-hda-intel model=huawei-mbx-stereo   (ou alc298-huawei-mbx-stereo)

  # --- Webcam IPU6 (MIPI) ---

  hardware.ipu6 = {
    enable = true;
    platform = "ipu6epmtl";  # Meteor Lake
  };

  # --- Capteurs et entrées ---

  hardware.sensor.iio.enable = true;   # capteur de luminosité
  services.libinput.enable = true;

  # L'écran tactile FTSC1000 se bloque (« failed to get a report from device:
  # -5 »). Détacher puis rattacher le pilote i2c-hid le relance : on le fait au
  # démarrage et au réveil.
  systemd.services.ftsc1000-rebind = {
    description = "Réinitialise le contrôleur tactile FTSC1000 (i2c-hid)";
    after = [
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
      "suspend-then-hibernate.target"
    ];
    wantedBy = [
      "multi-user.target"
      "suspend.target"
      "hibernate.target"
      "hybrid-sleep.target"
      "suspend-then-hibernate.target"
    ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = pkgs.writeShellScript "ftsc1000-rebind" ''
        set -eu
        dev="i2c-FTSC1000:00"
        drv="/sys/bus/i2c/drivers/i2c_hid_acpi"

        # Pas de dalle ou pas de pilote : ne rien faire, ne jamais bloquer le boot.
        [ -d "$drv" ] || exit 0

        if [ -e "$drv/$dev" ]; then
          printf '%s' "$dev" > "$drv/unbind"
          sleep 1
        fi
        printf '%s' "$dev" > "$drv/bind"
      '';
    };
  };

  # --- Énergie ---

  services.power-profiles-daemon.enable = true;  # ne pas cumuler avec TLP
  services.thermald.enable = true;
  powerManagement.enable = true;

  # Jamais de mise en veille : la machine reste joignable sur le réseau, seuls
  # les écrans s'éteignent (Noctalia, dans desktop.nix).
  systemd.sleep.settings.Sleep = {
    AllowSuspend = "no";
    AllowHibernation = "no";
    AllowHybridSleep = "no";
    AllowSuspendThenHibernate = "no";
  };

  # Capot fermé : rien, sur batterie comme sur secteur.
  # Attention : refermé dans un sac, le portable reste allumé.
  services.logind.settings.Login.HandleLidSwitch = "ignore";

  # --- Outils matériel et choix du GPU ---

  # niri rend toute la session sur l'Arc (épinglé par chemin PCI dans
  # niri-config.kdl), dock branché ou non. Pour lancer une application sur la
  # 4070 : prime-run <commande> (dans Steam : prime-run %command%).
  # Pas de PRIME classique : l'identifiant de bus de l'eGPU n'est pas fixe.
  environment.systemPackages = with pkgs; [
    powertop
    pciutils
    usbutils
    lm_sensors
    nvtopPackages.full   # Arc et 4070
    alsa-utils
    libinput
    v4l-utils
    libva-utils

    (writeShellScriptBin "prime-run" ''
      if [ -z "$(ls -A /proc/driver/nvidia/gpus 2>/dev/null)" ]; then
        echo "prime-run : aucun GPU NVIDIA actif." >&2
        echo "            L'eGPU est-il branché et autorisé ? (boltctl list)" >&2
        exit 1
      fi
      export __NV_PRIME_RENDER_OFFLOAD=1
      export __GLX_VENDOR_LIBRARY_NAME=nvidia
      export __VK_LAYER_NV_optimus=NVIDIA_only
      # NV_optimus ne suffit pas en Vulkan : la couche Mesa device_select garde
      # l'Arc en tête. On filtre au niveau du chargeur ; « *nvidia* » parce que
      # pressure-vessel (Proton) renomme les fichiers. Idem dans gaming.nix.
      export VK_LOADER_DRIVERS_SELECT='*nvidia*'
      exec "$@"
    '')
  ];

  # Non supporté : lecteur d'empreintes Goodix (pas de pilote, ne pas activer
  # fprintd), NFC Huawei OneHop, GNA. Le NPU demande intel-npu-driver.
}
