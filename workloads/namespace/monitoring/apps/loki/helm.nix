{config, ...}: {
  sops.templates."helm/loki.yaml" = {
    content = ''
      apiVersion: helm.cattle.io/v1
      kind: HelmChart
      metadata:
        name: loki
        namespace: kube-system
      spec:
        repo: https://grafana.github.io/helm-charts
        chart: loki
        version: "7.0.0"
        targetNamespace: monitoring
        createNamespace: false
        valuesContent: |
          deploymentMode: SingleBinary

          loki:
            image:
              tag: 3.7.10@sha256:b43c257ccfc925d4a50b8717cac61a3b51df8c48d01847936057e5c4075a24a7
            auth_enabled: false
            commonConfig:
              replication_factor: 1
            schemaConfig:
              configs:
                - from: "2024-04-01"
                  store: tsdb
                  object_store: s3
                  schema: v13
                  index:
                    prefix: index_
                    period: 24h
            storage:
              type: s3
              bucketNames:
                chunks: loki-chunks
                ruler: loki-chunks
                admin: loki-chunks
              s3:
                endpoint: minio.database.svc.cluster.local:9000
                s3ForcePathStyle: true
                insecure: true
                accessKeyId: ${config.sops.placeholder."database/minio/loki/access_key"}
                secretAccessKey: ${config.sops.placeholder."database/minio/loki/secret_key"}
            limits_config:
              retention_period: 720h
              ingestion_rate_mb: 10
              ingestion_burst_size_mb: 20
              reject_old_samples: true
              reject_old_samples_max_age: 168h
              allow_structured_metadata: true
              volume_enabled: true
            ingester:
              chunk_idle_period: 30m
              chunk_target_size: 1572864
              chunk_retain_period: 30s

          sidecar:
            image:
              tag: 2.14.3@sha256:52d311dcedd587421a236c4d6c621f05614c40a51386e955e0699dca97ec0880

          singleBinary:
            replicas: 1
            persistence:
              enabled: true
              size: 10Gi
              storageClass: local-path
            resources:
              requests:
                cpu: 100m
                memory: 256Mi
              limits:
                memory: 1Gi

          backend:
            replicas: 0
          read:
            replicas: 0
          write:
            replicas: 0

          chunksCache:
            enabled: false
          resultsCache:
            enabled: false

          gateway:
            enabled: false

          minio:
            enabled: false

          lokiCanary:
            enabled: false
          test:
            enabled: false

          monitoring:
            serviceMonitor:
              enabled: true
              metricsInstance:
                enabled: false
            selfMonitoring:
              enabled: false
              grafanaAgent:
                installOperator: false
            dashboards:
              enabled: false
            rules:
              enabled: false
    '';
    path = "/var/lib/rancher/k3s/server/manifests/loki.yaml";
    owner = "root";
    group = "root";
    mode = "0644";
  };
}
