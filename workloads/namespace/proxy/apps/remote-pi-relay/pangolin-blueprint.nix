{
  config,
  lib,
  ...
}: {
  workloads.pangolinPrivateResources.remote-pi = lib.mkIf config.workloads.remotePiRelay.enable {
    name = "Remote Pi relay";
    enabled = lib.mkDefault true; # Admin access now; machine grants are separate.
    site = "homelab-private";
    destination = "remote-pi-relay.proxy.svc.cluster.local";
    alias = "pi-relay.${config.sops.placeholder."admin/base_domain"}";
    tcpPort = 443;
    inherit (config.workloads.remotePiRelay) machineIdKeys;
  };
}
