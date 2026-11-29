{...}: {
  imports = [./apps/newt];

  services.k3s.manifests.pangolin-ns.content = {
    apiVersion = "v1";
    kind = "Namespace";
    metadata.name = "pangolin";
  };
}
