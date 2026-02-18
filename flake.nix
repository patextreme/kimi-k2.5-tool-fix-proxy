{
  description = "Kimi K2.5 Tool Call Fixer - OpenAI-compatible proxy";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
  };

  outputs =
    inputs@{
      self,
      flake-parts,
      ...
    }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];

      perSystem =
        { config, pkgs, ... }:
        let
          python = pkgs.python312;
          pythonPackages =
            ps: with ps; [
              fastapi
              uvicorn
              httpx
              python-dotenv
            ];
          pythonEnv = python.withPackages pythonPackages;
        in
        {
          packages.default = pkgs.stdenvNoCC.mkDerivation {
            pname = "kimi-tool-call-fixer";
            version = "0.1.0";

            src = ./.;

            buildInputs = [ pythonEnv ];

            installPhase = ''
              mkdir -p $out/bin
              mkdir -p $out/share/kimi-tool-call-fixer

              cp main.py $out/share/kimi-tool-call-fixer/
              cp requirements.txt $out/share/kimi-tool-call-fixer/

              cat > $out/bin/kimi-tool-call-fixer << EOF
              #!/usr/bin/env bash
              export PYTHONPATH="${pythonEnv}/${python.sitePackages}:$PYTHONPATH"
              exec ${pythonEnv}/bin/python $out/share/kimi-tool-call-fixer/main.py "\$@"
              EOF

              chmod +x $out/bin/kimi-tool-call-fixer
            '';

            meta = with pkgs.lib; {
              description = "OpenAI-compatible proxy that fixes Kimi K2.5's raw tool call tokens";
              license = licenses.mit;
              mainProgram = "kimi-tool-call-fixer";
            };
          };

          apps.default = {
            type = "app";
            program = "${config.packages.default}/bin/kimi-tool-call-fixer";
            meta = config.packages.default.meta;
          };
        };

      flake = {
        nixosModules.default =
          {
            config,
            lib,
            pkgs,
            ...
          }:
          with lib;
          let
            cfg = config.services.kimi-tool-call-fixer;
          in
          {
            options.services.kimi-tool-call-fixer = {
              enable = mkEnableOption "Kimi K2.5 Tool Call Fixer proxy";

              package = mkOption {
                type = types.package;
                inherit (self.packages.${pkgs.system}) default;
                description = "The package to use for kimi-tool-call-fixer";
              };

              serverUrl = mkOption {
                type = types.str;
                default = "http://localhost:8000";
                description = "Upstream API base URL";
              };

              port = mkOption {
                type = types.port;
                default = 8080;
                description = "Proxy listen port";
              };

              host = mkOption {
                type = types.str;
                default = "0.0.0.0";
                description = "Bind address";
              };

              timeout = mkOption {
                type = types.int;
                default = 600;
                description = "Upstream request timeout (seconds)";
              };

              logLevel = mkOption {
                type = types.str;
                default = "INFO";
                description = "Logging level";
              };

              openFirewall = mkOption {
                type = types.bool;
                default = false;
                description = "Whether to open the firewall port";
              };
            };

            config = mkIf cfg.enable {
              systemd.services.kimi-tool-call-fixer = {
                description = "Kimi K2.5 Tool Call Fixer - OpenAI-compatible proxy";
                after = [ "network.target" ];
                wantedBy = [ "multi-user.target" ];

                serviceConfig = {
                  Type = "simple";
                  ExecStart = "${cfg.package}/bin/kimi-tool-call-fixer";
                  Restart = "on-failure";
                  RestartSec = 5;

                  Environment = [
                    "SERVER_URL=${cfg.serverUrl}"
                    "PORT=${toString cfg.port}"
                    "HOST=${cfg.host}"
                    "TIMEOUT=${toString cfg.timeout}"
                    "LOG_LEVEL=${cfg.logLevel}"
                  ];

                  # Security hardening
                  NoNewPrivileges = true;
                  PrivateTmp = true;
                  ProtectSystem = "strict";
                  ProtectHome = true;
                  ReadWritePaths = [ ];
                };
              };

              networking.firewall = mkIf cfg.openFirewall {
                allowedTCPPorts = [ cfg.port ];
              };
            };
          };
      };
    };
}
