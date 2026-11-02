{
  config,
  lib,
  ...
}: let
  cfg = config.workloads.questarr;
  domain = config.sops.placeholder."pangolin/resources/questarr/domain";
  # Do not force HTTPS forwarding for plaintext clients. Publication requires
  # separately verified proxy trust, secure cookies and authenticated Socket.IO.
  externalIPs = lib.optionalString cfg.publish "        externalIPs:\n          - \"100.89.128.16\"\n";
  ingress = lib.optionalString cfg.publish (lib.concatMapStrings (line: "    ${line}\n") (lib.splitString "\n" ''
            ingress:
              main:
                className: traefik
                annotations:
                  traefik.ingress.kubernetes.io/router.entrypoints: websecure
                hosts:
                  - host: ${domain}
                    paths:
                      - path: /
                        pathType: Prefix
                        service:
                          identifier: main
                          port: 8106
  ''));
in {
  sops.templates."helm/questarr.yaml" = {
    content = ''
      apiVersion: helm.cattle.io/v1
      kind: HelmChart
      metadata:
        name: questarr
        namespace: kube-system
      spec:
        repo: https://bjw-s-labs.github.io/helm-charts
        chart: app-template
        version: "4.6.2"
        targetNamespace: media
        createNamespace: false
        valuesContent: |
          defaultPodOptions:
            annotations:
              secret.reloader.stakater.com/reload: "questarr-credentials"

          controllers:
            main:
              replicas: 1
              strategy: Recreate
              containers:
                main:
                  image:
                    repository: docker.io/doezer/questarr
                    tag: "v1.5.0@sha256:8b6a6df437aa3983a4ccffe164f3f33f664646c48cde05d263434e9768598621"
                  # Stock entrypoint starts as root and drops to PUID/PGID.
                  # No pod fsGroup: do not recursively change the shared claim.
                  securityContext:
                    runAsUser: 0
                    runAsGroup: 0
                    capabilities:
                      drop: [ALL]
                      add: [CHOWN, SETUID, SETGID]
                  envFrom:
                    - secretRef:
                        name: questarr-credentials
                  env:
                    TZ: "Europe/Helsinki"
                    PUID: "1000"
                    PGID: "1000"
                    UMASK: "002"
                    SQLITE_DB_PATH: "/app/data/sqlite.db"
                    APP_URL: "https://${domain}"
                    ALLOWED_ORIGINS: "https://${domain}"
                    TRUST_PROXY: ${builtins.toJSON cfg.trustProxy}
                  probes:
                    startup:
                      enabled: true
                      custom: true
                      spec:
                        httpGet:
                          path: /api/health
                          port: 5000
                        periodSeconds: 10
                        timeoutSeconds: 5
                        failureThreshold: 60
                    readiness:
                      enabled: true
                      custom: true
                      spec:
                        httpGet:
                          path: /api/health
                          port: 5000
                        periodSeconds: 10
                        timeoutSeconds: 5
                        failureThreshold: 3
                    liveness:
                      enabled: true
                      custom: true
                      spec:
                        httpGet:
                          path: /api/health
                          port: 5000
                        periodSeconds: 30
                        timeoutSeconds: 5
                        failureThreshold: 5

          service:
            main:
              controller: main
              type: ClusterIP
      ${externalIPs}        ports:
                http:
                  port: 8106
                  targetPort: 5000
                  protocol: TCP

      ${ingress}
          persistence:
            appdata:
              size: 5Gi
              storageClass: local-path
              accessMode: ReadWriteOnce
              advancedMounts:
                main:
                  main:
                    - path: /app/data
            media:
              existingClaim: media-pvc
              advancedMounts:
                main:
                  main:
                    - path: /downloads
    '';
    path = "/var/lib/rancher/k3s/server/manifests/questarr.yaml";
    owner = "root";
    group = "root";
    mode = "0644";
  };
}
