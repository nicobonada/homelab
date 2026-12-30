# ntfy (lab push notifications)

Self-hosted [ntfy](https://ntfy.sh/) at `https://ntfy.lab.bonada.ca`,
reached through Caddy (`ntfy:80` on `caddy_default`; no host ports).
The `aven-alerts` timer (`aven-alerts.nix`) publishes deduped Aven task
alerts here; seats subscribe to the topic to receive them while off.

```fish
cd ~/src/homelab
./scripts/deploy-containers ntfy
```

`deploy-containers` rsyncs `server.yml` to `/home/nico/ntfy/` on the lab
(bind mounts resolve on the remote daemon). Cache/auth DBs live in that
same host dir (`/var/lib/ntfy` in the container) and are restic'd by
`app-backup`. The official image sets no `User`, so it runs as root and
the host dir is root-owned (see `app-backup.nix` tmpfiles).

## Auth choice (v1)

No ntfy user auth: anyone who can reach the host *and* knows the topic
name can publish/subscribe. That is acceptable here because the name is
reached only over the tailnet (Caddy firewall), the topic is a long
random capability string (sops secret `ntfy/topic`, never committed in
plaintext), and the sender is only the local `aven-alerts` timer.

Hardening path, if needed: set `auth-default-access: deny-all` in
`server.yml`, create users/tokens with `ntfy user add` /
`ntfy token add` (the `auth-file` above is already reserved), and give
subscribers a token instead of relying on the topic name alone.

## Subscribe

On a seat/phone, point a ntfy client at `https://ntfy.lab.bonada.ca`
and subscribe to the topic (decrypt it yourself from
`secrets/ntfy.yaml`; it is not printed in git or docs).
