# Caddy (lab front door)

HTTPS reverse proxy for Compose UIs. OpenTelemetry traces go to
Honeycomb. **Not** on the public internet. Tailscale Serve stays as-is.
All `*.lab.bonada.ca` hosts use one publicly trusted Let's Encrypt
wildcard cert (below), still reached over the tailnet.

| Listen               | Purpose                                                                      |
|----------------------|------------------------------------------------------------------------------|
| host `:80`           | HTTP → HTTPS redirect (published 0.0.0.0)                                    |
| host `:443`          | TLS (Let's Encrypt wildcard; `local_certs` fallback), TCP + UDP              |
| `:2019` in-container | Admin API (Homepage widget). Shared `monitoring_default` only; not published. |

NixOS `caddy-firewall.nix` keeps host 80/443 on `tailscale0` (DOCKER-USER).
A Tailscale HostIp bind in compose fails on dockerd restart and leaves the
container running with empty `Networks`.

## Hosts

| Host | Upstream |
|------|----------|
| `https://dashboard.lab.bonada.ca` | Homepage `:3000` |
| `https://status.lab.bonada.ca` | Gatus `:3001` |
| `https://docs.lab.bonada.ca` | Papra `:1221` |
| `https://books.lab.bonada.ca` | BookOrbit (`BOOKORBIT_PORT`, default 6060) |
| `https://music.lab.bonada.ca` | Navidrome (Subsonic, `:3040`) |
| `https://dns.lab.bonada.ca` | Technitium `:5380` |
| `https://aven.lab.bonada.ca` | Aven sync (compose DNS `aven-sync:3746`)                         |
| `https://ntfy.lab.bonada.ca` | ntfy push notifications (compose DNS `ntfy:80`)                  |
| `https://pve.lab.bonada.ca` | Proxmox (`PVE_UPSTREAM`, usually `:8006`) |
| `https://cache.lab.bonada.ca` | Attic (`host.docker.internal:8080`) |

Glances and Technitium are not behind this proxy. Proxmox is: the
hypervisor is a different machine, so Homepage `siteMonitor` and Gatus
hairpin here. PVE returns 501 for HEAD; Caddy sends GET upstream for those.

Other Homepage widgets and Gatus probes keep using `host.docker.internal` —
do not route those scrapes through Caddy. The Caddy card itself talks to
`http://caddy:2019` on `monitoring_default` (admin API; no auth — keep it
off the host publish list).

## Trust

All `*.lab.bonada.ca` hosts now serve one Let's Encrypt wildcard cert
via DNS-01 (below), so seats no longer need lab-CA trust for these
hosts. Caddy's local CA is retained in `/data` as fallback: the global
`local_certs` in the Caddyfile still covers any other name.

Seats previously trusted Caddy’s CA from nix-config
(`nixos/common/lab-ca.nix`): system bundle plus a Brave managed
policy. That trust is no longer required for these hosts.

If the lab PKI is recreated, replace `nixos/common/caddy-lab-root.crt` from:

```fish
ssh homelab -- docker exec caddy cat /data/caddy/pki/authorities/local/root.crt
```

## Let's Encrypt wildcard

NixOS `security.acme` (`acme.nix` in the repo root) obtains and renews
one wildcard cert for `*.lab.bonada.ca` with Let's Encrypt via DNS-01
(Cloudflare / lego); no inbound port is opened for the challenge. The
cert name is `lab.bonada.ca` with `domain = "*.lab.bonada.ca"` (the
name cannot contain `*`), so it lands in `/var/lib/acme/lab.bonada.ca/`
on the lab and is mounted read-only into the caddy container at
`/acme-wildcard` (compose.yaml); the common site block in the
Caddyfile points `tls` at `/acme-wildcard/fullchain.pem` +
`/acme-wildcard/key.pem`.

Credentials are a host sops secret, not the 1Password compose env:
`cloudflare/dns_token` in `secrets/cloudflare.yaml`, rendered by the
`cloudflare.env` sops template (owner `acme`) as
`CLOUDFLARE_DNS_API_TOKEN` for lego. The committed file is a
`CHANGE_ME` placeholder — put the real token in with `sops` from the
workstation devShell. The token must be scoped to the `bonada.ca`
zone with **DNS Edit** and **Zone Read**.

Renewal is automatic: the `security.acme` timer renews before expiry
and its `postRun` reloads the running caddy container
(`docker exec caddy caddy reload --config /etc/caddy/Caddyfile`,
tolerant of the container being down). Rotating the token is just a
sops edit + switch; the next renewal picks it up.

## Secrets

Add to 1Password Environment **Homelab** (see `.env.example`):

- `HONEYCOMB_API_KEY` — ingest key
- `BOOKLORE_PORT` — optional if not 6060
- `PVE_UPSTREAM` — Proxmox API/UI URL

```fish
cd ~/src/homelab
./scripts/deploy-containers caddy
```

`deploy-containers` rsyncs `Caddyfile` to `/home/nico/caddy/` on the lab (bind mounts resolve on the remote daemon). PKI lives in `/home/nico/caddy/data`.

## Later

Move the rest of this Caddyfile to NixOS when the domain
is on the internet (the wildcard cert, above, already is public).
