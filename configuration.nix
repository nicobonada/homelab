{
  config,
  lib,
  pkgs,
  ...
}:

{
  imports = [
    ./hardware-configuration.nix
    ./vzdump-b2.nix
    ./music-backup.nix
    ./app-backup.nix
    ./music-share.nix
    ./samba.nix
    ./printing.nix
    ./technitium.nix
    ./caddy-firewall.nix
    ./atticd.nix
    ./acme.nix
    ./aven-alerts.nix
  ];

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  # 487M ESP; each kernel+initrd is ~41M. Without a cap, lock switches
  # fail copying the new initrd (ENOSPC).
  boot.loader.systemd-boot.configurationLimit = 8;
  boot.kernelPackages = pkgs.linuxPackages_latest;

  swapDevices = [
    {
      device = "/swapfile";
      size = 2048; # MB
    }
  ];

  # flakes + nix-command come from the Determinate Nix module; keep trusted rebuilders.
  nix.settings = {
    experimental-features = [
      "nix-command"
      "flakes"
    ];
    trusted-users = [
      "root"
      "@wheel"
    ];
  };

  networking = {
    hostName = "homelab";
    networkmanager.enable = true;
  };

  time.timeZone = "America/Argentina/Mendoza";

  users.users.nico = {
    isNormalUser = true;
    uid = 1000;
    extraGroups = [
      "wheel"
      "networkmanager"
      "docker"
    ];
    # Workstation keys (seyruun + oakhill) for classic SSH when Tailscale is off.
    openssh.authorizedKeys.keys = [
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDfCbF/qHMrvFvPF3pwN78vu/HV9zLATmy1m0H+9wUl3 nico@seyruun"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGiS0WGMF1xtibs+k+4WjkpPCv0stUUGY7E75Nuh2Fib nico@oakhill"
    ];
    packages = with pkgs; [
      tree
      duf
      bat
      btop
      htop
    ];
  };

  environment.systemPackages = with pkgs; [
    docker-compose
    wget
    git
    dix # nh os switch needs it to diff the closure on the remote
  ];

  services.qemuGuest.enable = true;

  virtualisation.docker = {
    enable = true;
    daemon.settings.dns = [
      "100.100.100.100" # Tailscale MagicDNS
      "1.1.1.1"
    ];
  };

  services.openssh = {
    enable = true;
    settings = {
      # Keys + Tailscale SSH only (workstation keys declared above).
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };

  services.tailscale = {
    enable = true;
    useRoutingFeatures = "client";
    # Tailscale SSH (identity) as primary remote path; see ACLs in tailscale-policy.
    extraSetFlags = [ "--ssh" ];
  };
  # A remote switch rides this Tailscale SSH session. Restarting either
  # unit drops it and aborts the rest of the activation. New binaries wait
  # for a reboot; these packages change rarely.
  systemd.services.sshd.restartIfChanged = false;
  systemd.services.tailscaled.restartIfChanged = false;

  services.resolved.enable = true;

  programs.neovim = {
    enable = true;
    vimAlias = true;
    viAlias = true;
    defaultEditor = true;
  };

  programs.nh.enable = true;

  security.sudo = {
    enable = true;
    # Single-admin VM: workstations deploy with
    #   nh os switch . -H homelab --target-host nico@homelab \
    #     -e passwordless --no-systemd-run
    # 26.05 systemd-run has no --output=cat, so nh's default remote
    # wrapper fails. Direct switch-to-configuration is fine: sshd and
    # tailscaled use restartIfChanged = false. Remote activation still
    # runs `sudo sh -c 'nix-env …'` / switch-to-configuration —
    # path-exact NOPASSWD rules cannot cover that. Root SSH stays off
    # (PermitRootLogin = no).
    wheelNeedsPassword = false;
  };

  # https://nixos.wiki/wiki/FAQ/When_do_I_update_stateVersion
  system.stateVersion = "25.11";
}
