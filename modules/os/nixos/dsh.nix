{
  config,
  inputs,
  lib,
  pkgs,
  utils,
  ...
}:

let
  cfg = config.services.dsh;

  withPort = address: "${address}:${toString cfg.port}";

  userHome = config.users.users.${cfg.user}.home;

  # dsh exits at once when it cannot bind, and an address from a VPN client
  # shows up some time after boot. Hold the start until the address exists.
  waitForAddress = pkgs.writeShellApplication {
    name = "dsh-wait-for-address";
    runtimeInputs = [ pkgs.iproute2 ];
    text = ''
      until [[ -n "$(ip -o address show to "$1")" ]]; do
        sleep 1
      done
    '';
  };
in
{
  options.services.dsh = {
    enable = lib.mkEnableOption "the DeepSeek Harness (dsh) Web UI";

    package = lib.mkOption {
      type = lib.types.package;
      default = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.dsh;
      defaultText = lib.literalExpression "inputs.llm-agents.packages.\${system}.dsh";
      description = "The dsh package to run.";
    };

    user = lib.mkOption {
      type = lib.types.str;
      description = "User that runs dsh. The agent runs its commands as this user.";
    };

    group = lib.mkOption {
      type = lib.types.str;
      default = "users";
      description = "Group that runs dsh.";
    };

    host = lib.mkOption {
      type = lib.types.str;
      default = "127.0.0.1";
      description = ''
        IP address to listen on. dsh takes one concrete IPv4 or IPv6 address
        of a local interface and rejects wildcard addresses.
      '';
    };

    port = lib.mkOption {
      type = lib.types.port;
      default = 3080;
      description = "TCP port to listen on.";
    };

    trustedHosts = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "dsh.example.com" ];
      description = ''
        Extra Host authorities (host or host:port) that dsh accepts. Loopback
        and the listen address are always accepted.
      '';
    };

    forwardAddresses = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "10.0.0.7" ];
      description = ''
        Extra IPv4 addresses that forward the dsh port to the listen address.
        dsh does not wait for them: an address can appear after the start and
        can go away. dsh accepts them as Host authorities.
      '';
    };

    publicUrl = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "https://dsh.example.com/";
      description = ''
        URL that browsers use, when a reverse proxy is in front of dsh. dsh
        prints it with the launch token and shows it to the agent. It grants
        no trust; also list its host in trustedHosts.
      '';
    };

    workingDirectory = lib.mkOption {
      type = lib.types.path;
      default = userHome;
      defaultText = lib.literalExpression "config.users.users.\${config.services.dsh.user}.home";
      description = "Directory dsh starts in. dsh uses it as its default filesystem location.";
    };
  };

  config = lib.mkIf cfg.enable {
    # `dsh plugin` and the Web UI's plugin manager both run pnpm from PATH. The
    # service PATH below includes the system profile, so this covers both.
    environment.systemPackages = [
      cfg.package
      pkgs.pnpm
    ];

    systemd.services.dsh = {
      description = "DeepSeek Harness Web UI";
      wantedBy = [ "multi-user.target" ];
      after = [ "network.target" ];

      # The agent runs shell commands, so it gets the tools of the user's
      # login shell. dsh's Linux sandbox looks up bwrap on PATH. mkForce
      # replaces the minimal PATH that the NixOS systemd module sets.
      environment.PATH = lib.mkForce (
        lib.concatStringsSep ":" [
          (lib.makeBinPath [ pkgs.bubblewrap ])
          "${userHome}/.nix-profile/bin"
          "${userHome}/.local/state/nix/profile/bin"
          "/etc/profiles/per-user/${cfg.user}/bin"
          "/run/current-system/sw/bin"
          "/run/wrappers/bin"
          "/nix/var/nix/profiles/default/bin"
        ]
      );

      serviceConfig = {
        Type = "simple";
        User = cfg.user;
        Group = cfg.group;
        WorkingDirectory = cfg.workingDirectory;
        ExecStartPre = utils.escapeSystemdExecArgs [
          (lib.getExe waitForAddress)
          cfg.host
        ];
        ExecStart = utils.escapeSystemdExecArgs (
          [
            (lib.getExe cfg.package)
            "web"
            "--no-open"
            "--host"
            cfg.host
            "--port"
            (toString cfg.port)
          ]
          ++ lib.concatMap (host: [
            "--trusted-host"
            host
          ]) (cfg.trustedHosts ++ map withPort cfg.forwardAddresses)
          ++ lib.optionals (cfg.publicUrl != null) [
            "--public-url"
            cfg.publicUrl
          ]
        );
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    systemd.sockets.dsh-forward = lib.mkIf (cfg.forwardAddresses != [ ]) {
      description = "Extra addresses of the DeepSeek Harness Web UI";
      wantedBy = [ "sockets.target" ];
      listenStreams = map withPort cfg.forwardAddresses;
      socketConfig.FreeBind = true;
    };

    systemd.services.dsh-forward = lib.mkIf (cfg.forwardAddresses != [ ]) {
      description = "Forward extra addresses to the DeepSeek Harness Web UI";
      requires = [ "dsh-forward.socket" ];
      after = [ "dsh-forward.socket" ];
      serviceConfig = {
        ExecStart = utils.escapeSystemdExecArgs [
          "${config.systemd.package}/lib/systemd/systemd-socket-proxyd"
          (withPort cfg.host)
        ];
        DynamicUser = true;
        PrivateTmp = true;
      };
    };
  };
}
