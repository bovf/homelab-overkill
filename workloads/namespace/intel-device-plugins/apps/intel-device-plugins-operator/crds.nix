{...}: {
  # Helm skips existing CRDs in crds/ on upgrade. Apply the upstream GPU
  # schema in place: the GPU chart emits fields absent from older clusters.
  # Source: intel-device-plugins-operator 0.37.1, crds/deviceplugin.intel.com_gpudeviceplugins.yaml.
  services.k3s.manifests.intel-device-plugins-gpu-crd.content =
    builtins.fromJSON (builtins.readFile ./gpudeviceplugins-crd.json);

  # Clusters upgraded from 0.32.x also lack the NPU CRD watched by the operator.
  services.k3s.manifests.intel-device-plugins-npu-crd.content =
    builtins.fromJSON (builtins.readFile ./npudeviceplugins-crd.json);
}
