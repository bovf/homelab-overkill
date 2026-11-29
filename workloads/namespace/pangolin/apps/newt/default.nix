{
  config,
  lib,
  ...
}: let
  mkSite = scope: let
    site = "homelab-${scope}";
    prefix = "pangolin/instances/${site}";
    cred = "newt-cred-${site}";
    public = scope == "public";
  in
    lib.mkIf config.workloads.homelabNewt.${scope}.enable {
      workloads.pangolinPrivateSites = lib.optionalAttrs (!public) {${site} = "${prefix}/site_id";};
      # Only the public site is selectable by the public blueprint renderer.
      workloads.pangolinInstances.${site} = lib.mkIf public {
        endpointKey = "${prefix}/endpoint";
        idKey = "${prefix}/newt_id";
        secretKey = "${prefix}/newt_secret";
        siteIdKey = "${prefix}/site_id";
      };

      sops.secrets = {
        "${prefix}/endpoint" = {};
        "${prefix}/newt_id" = {};
        "${prefix}/newt_secret" = {};
        "${prefix}/site_id" = {};
      };

      sops.templates."pangolin/${cred}.yaml" = {
        path = "/var/lib/rancher/k3s/server/manifests/${cred}.yaml";
        mode = "0600";
        content = ''
          apiVersion: v1
          kind: Secret
          metadata:
            name: ${cred}
            namespace: pangolin
          type: Opaque
          stringData:
            PANGOLIN_ENDPOINT: |-
              ${config.sops.placeholder."${prefix}/endpoint"}
            NEWT_ID: |-
              ${config.sops.placeholder."${prefix}/newt_id"}
            NEWT_SECRET: |-
              ${config.sops.placeholder."${prefix}/newt_secret"}
        '';
      };

      services.k3s.manifests."newt-${site}".content = {
        apiVersion = "helm.cattle.io/v1";
        kind = "HelmChart";
        metadata = {
          name = "newt-${site}";
          namespace = "kube-system";
        };
        spec = {
          repo = "https://charts.fossorial.io";
          chart = "newt";
          version = "1.5.0";
          targetNamespace = "pangolin";
          # k3s can start the Helm job before it applies the Namespace AddOn.
          createNamespace = true;
          valuesContent = ''
            global:
              image:
                tag: "1.20.1@sha256:03561e3f3d10b94ee7839318ae46e5acf8b4431550ea1d0e15666ab60caa2e43"
              deploymentAnnotations:
                secret.reloader.stakater.com/reload: "${cred}"
              # The old 200m ceiling throttled Jellyfin; retain the 2-CPU test baseline.
              resources:
                requests: {cpu: 100m, memory: 128Mi}
                limits: {cpu: 2000m, memory: 256Mi}
            newtInstances:
              - name: ${site}
                enabled: true
                disableClients: ${lib.boolToString public}
                auth:
                  existingSecretName: ${cred}
                configFile: /dev/null
                service:
                  enabled: false
          '';
        };
      };
    };
in {
  options.workloads.homelabNewt = {
    private.enable = lib.mkEnableOption "the homelab-private Newt site for enrolled clients";
    public.enable = lib.mkEnableOption "the homelab-public Newt site for public proxy resources";
  };

  config = lib.mkMerge [(mkSite "private") (mkSite "public")];
}
