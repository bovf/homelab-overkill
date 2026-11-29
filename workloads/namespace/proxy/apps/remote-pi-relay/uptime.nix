{
  config,
  lib,
  ...
}: {
  workloads.uptimeMonitors.remote-pi = lib.mkIf config.workloads.remotePiRelay.enable {
    name = "Remote Pi relay";
    url = "http://remote-pi-relay.proxy.svc.cluster.local:8081/health";
    acceptedStatusCodes = ["200"];
    group = "Private";
  };
}
