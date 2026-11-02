{
  config,
  lib,
  ...
}: {
  workloads.localDnsRecords = lib.mkIf config.workloads.questarr.publish {
    questarr = {
      host = config.sops.placeholder."pangolin/resources/questarr/domain";
      ip = config.workloads.pangolinResources.questarr.lanIP;
    };
  };
}
