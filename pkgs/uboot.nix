{
  lib,
  fetchurl,
  runCommand,
  ubootTools,
}:

let
  # Mainline-based secondary U-Boot (2021.07-rc3 with Distro Boot + ext4/extlinux)
  # for Phicomm N1 from ophub/u-boot, pinned to an immutable commit.
  uBootN1 = fetchurl {
    url = "https://raw.githubusercontent.com/ophub/u-boot/8bd482373bbcb28b5b663277bb228bbcd6867597/u-boot/amlogic/overload/u-boot-n1.bin";
    hash = "sha256-UJTYFEaIxfwgQkSXr7EbBBh8nv34rflc0qn7vZUbjPw=";
  };

  amlAutoscriptCmd = builtins.toFile "aml_autoscript.cmd" ''
    if printenv bootfromsd; then exit; else setenv ab 0; fi;
    setenv bootcmd 'run start_autoscript; run storeboot'
    setenv start_autoscript 'if mmcinfo; then run start_mmc_autoscript; fi; if usb start; then run start_usb_autoscript; fi; run start_emmc_autoscript'
    setenv start_emmc_autoscript 'if fatload mmc 1 1020000 emmc_autoscript; then autoscr 1020000; fi;'
    setenv start_mmc_autoscript 'if fatload mmc 0 1020000 s905_autoscript; then autoscr 1020000; fi;'
    setenv start_usb_autoscript 'for usbdev in 0 1 2 3; do if fatload usb ''${usbdev} 1020000 s905_autoscript; then autoscr 1020000; fi; done'
    setenv upgrade_step 2
    saveenv
    sleep 1
    reboot
  '';

  s905AutoscriptCmd = builtins.toFile "s905_autoscript.cmd" ''
    if fatload mmc 0 0x1000000 u-boot.ext; then go 0x1000000; fi;
    for usbdev in 0 1 2 3; do if fatload usb ''${usbdev} 0x1000000 u-boot.ext; then go 0x1000000; fi; done
  '';

  emmcAutoscriptCmd = builtins.toFile "emmc_autoscript.cmd" ''
    if fatload mmc 1 0x1000000 u-boot.emmc; then go 0x1000000; fi;
  '';
in
runCommand "phicomm-n1-uboot"
  {
    nativeBuildInputs = [ ubootTools ];
    meta = {
      description = "Secondary mainline U-Boot and Amlogic autoscripts for Phicomm N1";
      platforms = lib.platforms.linux;
    };
  }
  ''
    mkdir -p "$out"

    cp "${uBootN1}" "$out/u-boot-n1.bin"
    ln -s u-boot-n1.bin "$out/u-boot.ext"
    ln -s u-boot-n1.bin "$out/u-boot.emmc"

    mkimage -C none -A arm -T script -d "${amlAutoscriptCmd}" "$out/aml_autoscript"
    mkimage -C none -A arm -T script -d "${s905AutoscriptCmd}" "$out/s905_autoscript"
    mkimage -C none -A arm -T script -d "${emmcAutoscriptCmd}" "$out/emmc_autoscript"
  ''
