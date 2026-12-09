{
  config,
  lib,
  ...
}: let
  name = "remote-pi-relay";
  namespace = "proxy";
  lockedDown = {
    allowPrivilegeEscalation = false;
    readOnlyRootFilesystem = true;
    capabilities.drop = ["ALL"];
  };
in {
  config = lib.mkIf config.workloads.remotePiRelay.enable {
    services.k3s.manifests.remote-pi-nginx.content = {
      apiVersion = "v1";
      kind = "ConfigMap";
      metadata = {inherit name namespace;};
      data."nginx.conf" = builtins.readFile ./nginx.conf;
    };

    services.k3s.manifests.remote-pi-deployment.content = {
      apiVersion = "apps/v1";
      kind = "Deployment";
      metadata = {
        inherit name namespace;
        annotations = {
          "configmap.reloader.stakater.com/reload" = name;
          "secret.reloader.stakater.com/reload" = "${name}-tls";
        };
      };
      spec = {
        # Presence lives in memory; do not split peers across relay processes.
        replicas = 1;
        strategy.type = "Recreate";
        selector.matchLabels.app = name;
        template = {
          metadata.labels.app = name;
          # Docker Hub's legacy v1.0.x tags predate the relay's mesh API.
          metadata.annotations."pin-major.version-checker.io/relay" = "0";
          spec = {
            automountServiceAccountToken = false;
            securityContext = {
              runAsNonRoot = true;
              runAsUser = 10001;
              runAsGroup = 10001;
              fsGroup = 10001;
              seccompProfile.type = "RuntimeDefault";
            };
            containers = [
              {
                name = "relay";
                # Same relay code as the remote-pi@0.7.0 npm gitHead (0.3.0);
                # upstream's 0.3.1 publish commit only bumped Cargo versions.
                image = "docker.io/jacobmoura7/remote-pi-relay:v0.3.1@sha256:7255159041fe32b02a30ba2e09a671fa00783f24c217750cbdf74c5f8b77a7b6";
                # Upstream 0.3.1 listens for Ctrl-C, not Kubernetes' default SIGTERM.
                lifecycle.preStop.exec.command = ["/bin/sh" "-c" "kill -INT 1"];
                securityContext = lockedDown;
                env = [
                  {
                    name = "REMOTEPI_MESH_DB_PATH";
                    value = "/data/mesh.db";
                  }
                ];
                volumeMounts = [
                  {
                    name = "data";
                    mountPath = "/data";
                  }
                ];
                livenessProbe.httpGet = {
                  path = "/health";
                  port = 3000;
                };
                resources = {
                  requests = {
                    cpu = "25m";
                    memory = "32Mi";
                  };
                  limits.memory = "128Mi";
                };
              }
              {
                name = "tls";
                image = "docker.io/library/nginx:1.31.10@sha256:a786635fd3c7b9a57ea089ab1c0713e510f3b548b65fe699ce3d59e4a926b37e";
                command = ["nginx" "-c" "/etc/relay/nginx.conf" "-g" "daemon off;"];
                ports = [
                  {
                    name = "https";
                    containerPort = 8443;
                  }
                  {
                    name = "health";
                    containerPort = 8081;
                  }
                ];
                securityContext = lockedDown;
                volumeMounts = [
                  {
                    name = "config";
                    mountPath = "/etc/relay";
                    readOnly = true;
                  }
                  {
                    name = "tls";
                    mountPath = "/etc/relay-tls";
                    readOnly = true;
                  }
                  {
                    name = "tmp";
                    mountPath = "/tmp";
                  }
                ];
                readinessProbe.httpGet = {
                  path = "/health";
                  port = "https";
                  scheme = "HTTPS";
                };
                resources = {
                  requests = {
                    cpu = "10m";
                    memory = "16Mi";
                  };
                  limits.memory = "64Mi";
                };
              }
            ];
            volumes = [
              {
                name = "data";
                persistentVolumeClaim.claimName = name;
              }
              {
                name = "config";
                configMap.name = name;
              }
              {
                name = "tls";
                secret = {
                  secretName = "${name}-tls";
                  defaultMode = 288;
                };
              } # 0440
              {
                name = "tmp";
                emptyDir.sizeLimit = "16Mi";
              }
            ];
          };
        };
      };
    };
  };
}
