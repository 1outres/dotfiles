{
  inputs,
  options,
  pkgs,
  private,
  username,
  ...
}:

{
  imports = [
    inputs.self.nixosModules.dsh
  ];

  # DeepSeek Harness Web UI. Like Paseo, browsers come through an external
  # reverse proxy that terminates TLS for dsh.netbird.loutres.me and reaches this
  # host over NetBird. That proxy must have Pass Host Header on and target port
  # 3080.
  services.dsh = {
    enable = true;
    user = username;
    host = private.netbird.homeWslIp;
    trustedHosts = [ "dsh.netbird.loutres.me" ];
    publicUrl = "https://dsh.netbird.loutres.me/";
  };

  systemd.services.dsh = {
    after = [ "netbird.service" ];
    wants = [ "netbird.service" ];
  };

  environment.systemPackages = [
    pkgs.pass
    pkgs.gnupg
  ];

  programs.nix-ld.libraries = options.programs.nix-ld.libraries.default ++ [
    pkgs.libsecret
    pkgs.glib
    pkgs.libfido2
  ];
}
