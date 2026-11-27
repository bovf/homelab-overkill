{lib, ...}: {
  options.workloads.msResearcherKb.enable = lib.mkEnableOption "the MS Researcher KB viewer and publisher";

  imports = [
    ./helm.nix
    ./middleware.nix
    ./pangolin-blueprint.nix
    ./local-dns.nix
    ./uptime.nix
  ];
}
