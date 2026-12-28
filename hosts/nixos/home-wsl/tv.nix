{
  inputs,
  lib,
  pkgs,
  private,
  ...
}:

let
  tunerBusId = "4-3";
  usbipModulesUnit = "xit-brk100w-usbip-modules.service";
in
{
  imports = [
    inputs.xit-brk100w-linux.nixosModules.default
  ];

  wsl.interop.register = true;

  wsl.usbip = {
    enable = true;
    autoAttach = [ tunerBusId ];
    snippetIpAddress = "127.0.0.1";
  };

  services.xit-brk100w = {
    enable = true;
    firmwarePath = "/var/lib/xit/mb86m01_assp_osec_idle.bin";
    listenAddress = "0.0.0.0";
    allowedClients = [ private.netbird.tv1Ip ];
  };

  systemd.services.xit-brk100w-usbip-modules = {
    description = "Load the USB/IP client driver for the XIT-BRK100W tuner";
    wantedBy = [ "multi-user.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${lib.getExe' pkgs.kmod "modprobe"} vhci-hcd";
    };
  };

  systemd.services."usbip-auto-attach@" = {
    requires = [ usbipModulesUnit ];
    after = [ usbipModulesUnit ];
  };

  systemd.services.xit-brk100w-driver = {
    requires = [ usbipModulesUnit ];
    after = [ usbipModulesUnit ];
  };
}
