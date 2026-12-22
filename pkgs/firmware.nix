{
  lib,
  runCommand,
  raspberrypiWirelessFirmware,
  enableWifi ? true,
  enableBluetooth ? true,
  wifiMac ? null,
}:

let
  sedMacCmd =
    if wifiMac != null then
      ''sed -i "s/^macaddr=.*/macaddr=${wifiMac}/" "$out/lib/firmware/brcm/brcmfmac43455-sdio.phicomm,n1.txt"''
    else
      "";
in
runCommand "phicomm-n1-brcm-firmware"
  {
    meta = {
      description = "Minimal BCM43455 Wi-Fi and Bluetooth firmware bundle for Phicomm N1";
      platforms = lib.platforms.linux;
    };
  }
  ''
    mkdir -p "$out/lib/firmware/brcm"

    ${lib.optionalString enableWifi ''
      # Wi-Fi firmware and CLM blob (from nixpkgs raspberrypiWirelessFirmware, ~600KB)
      cp -L "${raspberrypiWirelessFirmware}/lib/firmware/cypress/cyfmac43455-sdio.bin" \
        "$out/lib/firmware/brcm/brcmfmac43455-sdio.bin"
      cp -L "${raspberrypiWirelessFirmware}/lib/firmware/cypress/cyfmac43455-sdio.clm_blob" \
        "$out/lib/firmware/brcm/brcmfmac43455-sdio.clm_blob"
      ln -s brcmfmac43455-sdio.bin "$out/lib/firmware/brcm/brcmfmac43455-sdio.phicomm,n1.bin"
      ln -s brcmfmac43455-sdio.clm_blob "$out/lib/firmware/brcm/brcmfmac43455-sdio.phicomm,n1.clm_blob"

      # Board-specific NVRAM config for brcmfmac (optional per-device MAC override)
      cp "${raspberrypiWirelessFirmware}/lib/firmware/brcm/brcmfmac43455-sdio.txt" \
        "$out/lib/firmware/brcm/brcmfmac43455-sdio.phicomm,n1.txt"
      chmod u+w "$out/lib/firmware/brcm/brcmfmac43455-sdio.phicomm,n1.txt"
      ${sedMacCmd}
    ''}

    ${lib.optionalString enableBluetooth ''
      # Bluetooth firmware for BCM4345C0 (UART HCI)
      cp -L "${raspberrypiWirelessFirmware}/lib/firmware/brcm/BCM4345C0.hcd" \
        "$out/lib/firmware/brcm/BCM4345C0.hcd"
      ln -s BCM4345C0.hcd "$out/lib/firmware/brcm/BCM4345C0.phicomm,n1.hcd"
    ''}
  ''
