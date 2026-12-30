{
  config,
  lib,
  pkgs,
  ...
}:
{
  # Publicly trusted cert for aven.lab.bonada.ca only (DNS-01 via
  # Cloudflare). Every other *.lab.bonada.ca host keeps Caddy's
  # local CA; see stacks/caddy/Caddyfile + README.
  security.acme = {
    acceptTerms = true;
    defaults.email = "hostmaster@bonada.ca";
    certs."aven.lab.bonada.ca" = {
      # Internal Technitium resolver returns SOA for
      # lab.bonada.ca, but the Cloudflare zone is bonada.ca;
      # lego's SOA walk must use public DNS to find that zone.
      dnsResolver = "1.1.1.1:53";
      dnsProvider = "cloudflare";
      # Pinned nixpkgs renamed credentialsFile -> environmentFile;
      # the sops template is handed to lego as an EnvironmentFile.
      environmentFile = config.sops.templates."cloudflare.env".path;
      # PATH prefix only finds the docker client; the acme service
      # path is lego/coreutils/openssl only. Tolerant: a down caddy
      # container must not fail renewal.
      postRun = ''
        PATH=${
          lib.makeBinPath [ pkgs.docker-client ]
        }:$PATH docker exec caddy caddy reload --config /etc/caddy/Caddyfile || true
      '';
    };
  };

  # Renewal reloads the caddy container via the docker socket.
  users.users.acme.extraGroups = [ "docker" ];

  sops = {
    secrets."cloudflare/dns_token" = {
      sopsFile = ./secrets/cloudflare.yaml;
    };
    templates."cloudflare.env" = {
      owner = "acme";
      content = ''
        CLOUDFLARE_DNS_API_TOKEN=${config.sops.placeholder."cloudflare/dns_token"}
      '';
    };
  };
}
