{config, ...}: {
  workloads.uptimeMonitors.ms_researcher_kb = {
    enabled = config.workloads.msResearcherKb.enable;
    name = "MS Researcher KB";
    domainKey = "pangolin/resources/ms_kb/domain";
    group = "Personal";
  };
}
