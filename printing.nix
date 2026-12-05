{
  lib,
  pkgs,
  ...
}:
{
  # HL-1210W is host-based. Its IPP service advertises an empty pdl
  # and rejects jobs, so phones cannot print to the printer directly.
  # brlaser renders the page; the queue sends it to raw port 9100.
  # CUPS on this host advertises AirPrint / IPP Everywhere.
  # Unicast name, not the printer's .local mDNS name: its mDNS responder
  # stops answering in sleep, which stalled jobs until the printer woke
  # on its own. Technitium resolves this name to the LAN address, which
  # stays out of this public repo.
  services.printing = {
    enable = true;
    drivers = [ pkgs.brlaser ];
    # Stay up at boot. Socket activation would not advertise until
    # some local client connects.
    startWhenNeeded = false;
    # Phones need IPP. The admin web UI stays off.
    webInterface = false;
    defaultShared = true;
    browsing = true;
    listenAddresses = [ "*:631" ];
    # Connected networks plus the tailnet, so any seat can read job state
    # with `lpstat -h homelab:631`. @LOCAL skips point-to-point links, so
    # the Tailscale TUN needs naming separately: ranges only, never a host
    # address (this repo is public).
    allowFrom = [
      "@LOCAL"
      "100.64.0.0/10"
      "fd7a:115c:a1e0::/48"
    ];
    openFirewall = true;
    # Avahi would otherwise start cups-browsed, which would ingest
    # the printer's broken IPP advertisement.
    browsed.enable = false;
    # Phones treat a self-signed IPPS listener as unavailable.
    extraConf = ''
      DefaultEncryption Never
    '';
    # CreateSelfSignedCerts is a cups-files.conf directive.
    # cupsd.conf ignores it, so the cert would still be created.
    extraFilesConf = ''
      CreateSelfSignedCerts No
    '';
  };

  systemd.services.cups.preStart = lib.mkAfter ''
    # Cupsd advertises IPPS when a cert exists. Phones then refuse
    # the self-signed listener. Keep the share on cleartext IPP.
    rm -f /var/lib/cups/ssl/server.crt /var/lib/cups/ssl/server.key
  '';

  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
    settings.publish = {
      disable-publishing = false;
      disable-user-service-publishing = false;
      publish-addresses = true;
    };
  };

  hardware.printers = {
    ensureDefaultPrinter = "HL-1210W";
    ensurePrinters = [
      {
        name = "HL-1210W";
        description = "Brother HL-1210W via homelab";
        deviceUri = "socket://printer.lab.bonada.ca:9100";
        model = "drv:///brlaser.drv/br1210.ppd";
        ppdOptions.PageSize = "A4";
      }
    ];
  };
}
