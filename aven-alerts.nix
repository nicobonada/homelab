{
  config,
  lib,
  pkgs,
  ...
}:
let
  envFile = config.sops.templates."ntfy.env".path;

  # Reads the headless Aven replica DB (stacks/aven-replica) and publishes
  # each newly-available / newly-overdue open task to ntfy exactly once
  # (sent-file dedupe in the state dir). The topic comes from the sops
  # template below; it is never committed in plaintext.
  aven-alerts = pkgs.writeShellApplication {
    name = "aven-alerts";
    runtimeInputs = with pkgs; [
      docker-client
      jq
      curl
      coreutils
    ];
    text = ''
      set -euo pipefail

      state_dir="''${STATE_DIRECTORY:-/var/lib/aven-alerts}"
      sent_file="$state_dir/sent"
      mkdir -p "$state_dir"
      touch "$sent_file"

      : "''${NTFY_TOPIC:?NTFY_TOPIC missing from sops template}"

      if ! docker info >/dev/null 2>&1; then
        echo "aven-alerts: docker unavailable (skip)" >&2
        exit 0
      fi

      # Replica not deployed/joined yet: skip quietly, next tick retries.
      if ! data=$(
        docker exec \
          -e HOME=/data -e XDG_CONFIG_HOME=/data/config \
          aven-replica aven --db /data/db.sqlite list -A --json 2>/dev/null
      ); then
        echo "aven-alerts: aven-replica unreadable (skip)" >&2
        exit 0
      fi

      now_epoch=$(date +%s)
      today=$(date +%F)
      today_start=$(date -d "$today 00:00:00" +%s)

      # Emit one compact JSON object per alert:
      #   avail:<ref>:<available_at>    available_at epoch in [today_start, now]
      #   overdue:<ref>:<due_on>        due_on date before today
      # Open = inbox/backlog/todo/active, and not deleted. Field-name //
      # fallbacks keep this working across minor aven JSON shape changes.
      alerts=$(
        jq -c \
          --argjson now "$now_epoch" \
          --argjson today_start "$today_start" \
          --arg today "$today" \
          '
          def epoch_of:
            if . == null or . == "" then null
            elif type == "number" then .
            elif type == "string" and test("^-?[0-9]+(\\.[0-9]+)?$") then tonumber
            elif type == "string" then
              (try fromdateiso8601 catch
                (try (strptime("%Y-%m-%dT%H:%M:%S%z") | mktime) catch
                  (try (strptime("%Y-%m-%d %H:%M:%S") | mktime) catch
                    (try (strptime("%Y-%m-%d") | mktime) catch null))))
            else null end;
          def is_deleted:
            ((.deleted // false) == true)
            or (((.deleted_at // null) != null)
                and ((.deleted_at // false) != false)
                and ((.deleted_at // "") != ""));
          def is_open:
            ((.status // "") | tostring) as $s
            | (["inbox", "backlog", "todo", "active"] | index($s)) != null;
          def task_ref:
            ((.ref // .id // .task_ref // "") | tostring);
          def task_title:
            ((.title // .name // "") | tostring);
          def avail_raw:
            (.available_at // .availableAt // .available // null);
          def due_raw:
            (.due_on // .dueOn // .due // .due_date // null);
          (if type == "array" then . else (.tasks // .items // []) end)
          | .[]
          | select(is_open)
          | select(is_deleted | not)
          | select(task_ref != "")
          | avail_raw as $avail
          | due_raw as $due
          | (
              if (($avail | epoch_of) != null)
                 and (($avail | epoch_of) <= $now)
                 and (($avail | epoch_of) >= $today_start)
              then {
                key: "avail:\(task_ref):\($avail)",
                kind: "available",
                title: task_title,
                ref: task_ref,
                due: ""
              } else empty end,
              if ((($due // "") | tostring) | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}"))
                 and (((($due // "") | tostring)[0:10]) < $today)
              then {
                key: "overdue:\(task_ref):\($due)",
                kind: "overdue",
                title: task_title,
                ref: task_ref,
                due: (($due // "") | tostring)
              } else empty end
            )
          ' <<<"$data"
      )

      printf '%s\n' "$alerts" | while IFS= read -r alert; do
        if [[ -z $alert ]]; then
          continue
        fi
        key=$(jq -r .key <<<"$alert")
        kind=$(jq -r .kind <<<"$alert")
        title=$(jq -r .title <<<"$alert")
        ref=$(jq -r .ref <<<"$alert")
        due=$(jq -r .due <<<"$alert")

        if grep -Fxq -- "$key" "$sent_file"; then
          continue
        fi

        display_title=$title
        if [[ -z $display_title ]]; then
          display_title=$ref
        fi

        if [[ $kind == overdue ]]; then
          msg="$display_title (due $due)"
        else
          msg="$display_title"
        fi

        # -f: mark sent only on HTTP success; a failed publish retries
        # on the next tick instead of being deduped away.
        if curl -fs \
          -H "Title: Aven: $display_title" \
          -H "Tags: alarm_clock" \
          -d "$msg" \
          "https://ntfy.lab.bonada.ca/$NTFY_TOPIC" >/dev/null; then
          printf '%s\n' "$key" >>"$sent_file"
        else
          echo "aven-alerts: ntfy publish failed for $key (will retry)" >&2
        fi
      done
    '';
  };
in
{
  environment.systemPackages = [
    aven-alerts
  ];

  sops = {
    secrets."ntfy/topic" = {
      sopsFile = ./secrets/ntfy.yaml;
    };

    templates."ntfy.env" = {
      content = ''
        NTFY_TOPIC=${config.sops.placeholder."ntfy/topic"}
      '';
    };
  };

  systemd.services.aven-alerts = {
    description = "Publish deduped Aven task alerts to ntfy";
    wants = [
      "network-online.target"
      "docker.service"
    ];
    after = [
      "network-online.target"
      "docker.service"
    ];
    unitConfig = {
      ConditionPathExists = envFile;
    };
    serviceConfig = {
      Type = "oneshot";
      EnvironmentFile = envFile;
      StateDirectory = "aven-alerts";
      ExecStart = lib.getExe aven-alerts;
    };
  };

  systemd.timers.aven-alerts = {
    description = "Poll the Aven replica for ntfy alerts every 2 minutes";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      # OnUnitActiveSec alone never schedules the first elapse (it only
      # counts from a prior service activation). OnBootSec arms the first
      # run at boot; OnActiveSec guarantees a finite elapse after any
      # mid-boot timer restart too (OnBootSec alone, already in the past
      # at a switch restart, did not fire in practice on 26.11).
      # OnUnitActiveSec then
      # chains every run after that.
      OnActiveSec = "2min";
      OnBootSec = "2min";
      OnUnitActiveSec = "2min";
      Persistent = true;
      Unit = "aven-alerts.service";
    };
  };
}
