{lib, ...}: {
  imports = [
    ./helm.nix
    ./networking.nix
    ./secret.nix
    ./pangolin-blueprint.nix
    ./local-dns.nix
    ./uptime.nix
  ];

  options.workloads.questarr = {
    publish = lib.mkEnableOption "Questarr LAN and Pangolin publication after restricted native-account bootstrap and proxy verification";
    trustProxy = lib.mkOption {
      type = lib.types.str;
      default = "false";
      description = "Questarr TRUST_PROXY value; leave untrusted until actual proxy peers and HTTPS forwarding are independently verified, then use narrow trusted peers.";
    };
  };
}
