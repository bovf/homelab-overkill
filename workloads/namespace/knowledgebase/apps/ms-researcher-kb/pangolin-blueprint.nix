{config, ...}: {
  workloads.pangolinResources.ms_researcher_kb = {
    name = "MS Researcher KB";
    protocol = "http";
    domainKey = "pangolin/resources/ms_kb/domain";
    enabled = config.workloads.msResearcherKb.enable;
    ssoEnabled = true;
    targetHostname = "ms-researcher-kb.knowledgebase.svc.cluster.local";
    targetMethod = "http";
    targetPort = 8101;
    newtInstance = "engineer-kernel";
    viaKernelWg = true;
    lanIP =
      if config.workloads.msResearcherKb.enable
      then "192.168.2.77"
      else null;
  };

  sops.secrets."pangolin/resources/ms_kb/domain" = {};
}
