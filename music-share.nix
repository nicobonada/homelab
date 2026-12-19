{
  pkgs,
  ...
}:
let
  # Same virtiofs share as vzdump-b2 (host /mnt/backup → guest /mnt/pve-backup).
  shareRoot = "/mnt/pve-backup";
  musicPath = "${shareRoot}/music";
  beetsPath = "${shareRoot}/beets-state";
in
{
  # Seats push their local libraries here over SSH/rsync (nix-config
  # music-sync); Navidrome, Samba, and restic read this tree.
  # Folder roots after virtiofs is up (tmpfiles races nofail mounts).
  # Trees are nico:users 0775 so SSH rsync / Samba can write/read them.
  systemd.services.music-share-dirs = {
    description = "Ensure music share paths on pve-backup";
    wantedBy = [ "samba-smbd.service" ];
    before = [ "samba-smbd.service" ];
    after = [ "local-fs.target" ];
    unitConfig.RequiresMountsFor = [ shareRoot ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "music-share-dirs" ''
        set -euo pipefail
        ${pkgs.coreutils}/bin/install -d -o nico -g users -m 0775 ${musicPath}
        ${pkgs.coreutils}/bin/install -d -o nico -g users -m 0775 ${beetsPath}
      '';
    };
  };
}
