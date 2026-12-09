{
  config,
  lib,
  ...
}: let
  relay = config.workloads.remotePiRelay;
  deployment = {
    apiVersion = "apps/v1";
    kind = "Deployment";
    metadata = {
      name = "squid";
      namespace = "proxy";
      labels.app = "squid";
    };
    spec = {
      replicas = 1;
      selector.matchLabels.app = "squid";
      template = {
        metadata.labels.app = "squid";
        spec = {
          # Avoid the LAN VIP source-range check; keep the HTTPS name and SNI.
          hostAliases = lib.optional (relay.enable && relay.allowSquid) {
            ip = config.services.k3s.manifests.remote-pi-service.content.spec.clusterIP;
            hostnames = [config.workloads.pangolinPrivateResources.remote-pi.alias];
          };
          securityContext.runAsUser = 13; # proxy user in ubuntu/squid image
          containers = [
            {
              name = "squid";
              image = "ubuntu/squid:6.6-24.04_edge";
              ports = [
                {
                  containerPort = 3128;
                  name = "proxy";
                }
              ];
              volumeMounts = [
                {
                  name = "squid-config";
                  mountPath = "/etc/squid/squid.conf";
                  subPath = "squid.conf";
                }
              ];
              resources = {
                requests = {
                  cpu = "100m";
                  memory = "256Mi";
                };
                limits = {
                  cpu = "500m";
                  memory = "512Mi";
                };
              };
            }
          ];
          volumes = [
            {
              name = "squid-config";
              configMap.name = "squid-config";
            }
          ];
        };
      };
    };
  };
in {
  # Keep the existing AddOn filename; SOPS renders the relay alias at activation.
  sops.templates."proxy/squid-deployment.yaml" = {
    path = "/var/lib/rancher/k3s/server/manifests/squid-deployment.yaml";
    content = builtins.toJSON deployment;
  };
}
