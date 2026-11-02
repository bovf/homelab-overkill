{config, ...}: {
  workloads.pangolinResources.questarr = {
    name = "Questarr";
    protocol = "http";
    domainKey = "pangolin/resources/questarr/domain";
    enabled = config.workloads.questarr.publish;
    ssoEnabled = true;
    rules = [];
    targetHostname = "questarr.media.svc.cluster.local";
    targetMethod = "http";
    targetPort = 8106;
    newtInstance = "engineer-kernel";
    viaKernelWg = true;
    lanIP = if config.workloads.questarr.publish then "192.168.2.54" else null;
  };
}
