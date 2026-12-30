# stacks

Docker Compose projects for the lab host. The NixOS system lives in the repo
root; this directory is **apps only** and is deployed separately.

## Layout

| Directory | Stack |
|-----------|--------|
| `bookorbit/` | Reading platform + PostgreSQL |
| `papra/` | Documents |
| `homepage/` | Dashboard (+ `config/`) |
| `monitoring/` | Glances + Gatus + Honeycomb hostmetrics |
| `caddy/` | HTTP front door + Honeycomb traces (tailnet only) |
| `aven-sync/` | Aven E2E task sync |
| `aven-replica/` | Headless Aven replica read by the alerts timer |
| `ntfy/` | Push notifications for Aven alerts (`aven-alerts.nix`) |

Each stack has `compose.yaml`. Deploy secrets live in the 1Password Environment
**Homelab** (not in this public tree). Example key lists remain as `*.env.example`
/ `secrets.env.example` for documentation only.

## Apply from a workstation

Uses the Docker CLI against the lab daemon over SSH (`DOCKER_HOST`). You do
not need a compose checkout on the server. `deploy-containers` reads the
Homelab Environment mount, writes a filtered gitignored env file next to
compose, then runs `docker compose up`.

```fish
# docker client on PATH; 1Password unlocked (Homelab mount)
nix develop   # or: nix shell nixpkgs#docker-client

cd ~/src/homelab
./scripts/deploy-containers monitoring
./scripts/deploy-containers homepage
./scripts/deploy-containers bookorbit
# ./scripts/deploy-containers --all
```

`--all` starts with monitoring (homepage and caddy join
`monitoring_default`), then the apps, then caddy, then ntfy and
aven-sync (join `caddy_default`) and aven-replica.

Default remote: the repo devShell sets `DOCKER_HOST=ssh://nico@homelab` (override if needed).

Mount path (override with `HOMELAB_ENV_MOUNT`):

```text
~/.config/grok/environments/Homelab.env
```

NixOS system deploys stay separate (`nh os switch` with `--target-host`).
