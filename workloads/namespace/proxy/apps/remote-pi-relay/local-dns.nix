{
  config,
  lib,
  ...
}: let
  cfg = config.workloads.remotePiRelay;
in {
  workloads.localDnsRecords.remote-pi = lib.mkIf (cfg.enable && cfg.lanIP != null) {
    host = config.workloads.pangolinPrivateResources.remote-pi.alias;
    ip = cfg.lanIP;
  };
}
