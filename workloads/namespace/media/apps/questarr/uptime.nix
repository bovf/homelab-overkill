{...}: {
  workloads.uptimeMonitors.questarr = {
    name = "Questarr";
    url = "http://questarr.media.svc.cluster.local:8106/api/health";
    acceptedStatusCodes = ["200"];
    group = "Media";
  };
}
