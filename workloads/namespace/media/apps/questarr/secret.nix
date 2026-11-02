{config, ...}: {
  # Only selected environment credentials are declarative. Integration settings
  # and generated encryption material remain in the credential-bearing appdata.
  sops.templates."media/questarr-credentials.yaml" = {
    content = ''
      apiVersion: v1
      kind: Secret
      metadata:
        name: questarr-credentials
        namespace: media
      type: Opaque
      stringData:
        JWT_SECRET: "${config.sops.placeholder."media/questarr/jwt_secret"}"
        IGDB_CLIENT_ID: "${config.sops.placeholder."media/questarr/igdb/client_id"}"
        IGDB_CLIENT_SECRET: "${config.sops.placeholder."media/questarr/igdb/client_secret"}"
    '';
    path = "/var/lib/rancher/k3s/server/manifests/questarr-credentials.yaml";
    owner = "root";
    group = "root";
    mode = "0644";
  };
}
