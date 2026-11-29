{
  config,
  lib,
  ...
}: let
  name = "remote-pi-relay";
  namespace = "proxy";
in {
  imports = [
    ./deployment.nix
    ./pangolin-blueprint.nix
    ./uptime.nix
  ];

  options.workloads.remotePiRelay = {
    enable = lib.mkEnableOption "the private Remote Pi WebSocket relay";
    machineIdKeys = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "SOPS keys holding the identifiers of machines granted relay access.";
    };
  };

  config = lib.mkIf config.workloads.remotePiRelay.enable {
    # The private DNS alias and certificate SAN must agree. DNS-01 needs no
    # public A record, HTTP ingress, or copy of the cluster wildcard key.
    sops.templates."proxy/remote-pi-cert.yaml" = {
      path = "/var/lib/rancher/k3s/server/manifests/remote-pi-cert.yaml";
      mode = "0600";
      content = builtins.toJSON {
        apiVersion = "cert-manager.io/v1";
        kind = "Certificate";
        metadata = {inherit name namespace;};
        spec = {
          secretName = "${name}-tls";
          dnsNames = [config.workloads.pangolinPrivateResources.remote-pi.alias];
          issuerRef = {
            name = "letsencrypt-dns";
            kind = "ClusterIssuer";
          };
        };
      };
    };

    services.k3s.manifests = {
      remote-pi-service.content = {
        apiVersion = "v1";
        kind = "Service";
        metadata = {inherit name namespace;};
        spec = {
          type = "ClusterIP";
          selector.app = name;
          ports = [
            {
              name = "https";
              port = 443;
              targetPort = "https";
            }
            {
              name = "health";
              port = 8081;
              targetPort = "health";
            }
          ];
        };
      };
      remote-pi-policy.content = {
        apiVersion = "networking.k8s.io/v1";
        kind = "NetworkPolicy";
        metadata = {inherit name namespace;};
        spec = {
          podSelector.matchLabels.app = name;
          policyTypes = ["Ingress"];
          ingress = [
            {
              from = [
                {
                  namespaceSelector.matchLabels."kubernetes.io/metadata.name" = "pangolin";
                  podSelector.matchLabels."newt.instance" = "homelab-private";
                }
              ];
              ports = [
                {
                  protocol = "TCP";
                  port = 8443;
                }
              ];
            }
            {
              from = [
                {
                  namespaceSelector.matchLabels."kubernetes.io/metadata.name" = "monitoring";
                  podSelector.matchLabels."app.kubernetes.io/name" = "uptime-kuma";
                }
              ];
              ports = [
                {
                  protocol = "TCP";
                  port = 8081;
                }
              ];
            }
          ];
        };
      };
      remote-pi-pvc.content = {
        apiVersion = "v1";
        kind = "PersistentVolumeClaim";
        metadata = {inherit name namespace;};
        spec = {
          storageClassName = "local-path";
          accessModes = ["ReadWriteOnce"];
          resources.requests.storage = "1Gi";
        };
      };
    };
  };
}
