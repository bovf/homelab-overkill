{...}: {
  services.k3s.manifests.intel-device-plugins-gpu.content = {
    apiVersion = "helm.cattle.io/v1";
    kind = "HelmChart";
    metadata = {
      name = "intel-device-plugins-gpu";
      namespace = "kube-system";
    };
    spec = {
      repo = "https://intel.github.io/helm-charts/";
      chart = "intel-device-plugins-gpu";
      version = "0.37.1";
      targetNamespace = "intel-device-plugins";
      createNamespace = false;
      valuesContent = ''
        # Keep the Helm chart and CRDs unchanged when updating the plugin image.
        image:
          tag: "0.37.3@sha256:020e26fc01a9f22431af8e51b97506767a32f7e50599057546611d8399a0b28b"
        sharedDevNum: 2
      '';
    };
  };
}
