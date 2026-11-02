{
  config,
  lib,
  ...
}: let
  # Preserve the edge identity before the shared WG-to-LAN masquerade rule.
  # Match the original Service destination so other WG backends are unchanged.
  preserveEdge = "-p tcp -s 100.89.128.1/32 -m conntrack --ctorigdst 100.89.128.16 --ctorigdstport 8106 -j ACCEPT";
in {
  config = lib.mkIf config.workloads.questarr.publish {
    networking.firewall.extraCommands = ''
      iptables -t nat -I POSTROUTING ${preserveEdge}
    '';
    networking.firewall.extraStopCommands = ''
      iptables -t nat -D POSTROUTING ${preserveEdge} 2>/dev/null || true
    '';

    services.k3s.manifests.questarr-ingress-policy.content = {
      apiVersion = "networking.k8s.io/v1";
      kind = "NetworkPolicy";
      metadata = {
        name = "questarr";
        namespace = "media";
      };
      spec = {
        podSelector.matchLabels."app.kubernetes.io/name" = "questarr";
        policyTypes = ["Ingress"];
        ingress = [
          {
            from = [
              {
                namespaceSelector.matchLabels."kubernetes.io/metadata.name" = "kube-system";
                podSelector.matchLabels."app.kubernetes.io/name" = "traefik";
              }
              {
                namespaceSelector.matchLabels."kubernetes.io/metadata.name" = "monitoring";
                podSelector.matchLabels."app.kubernetes.io/name" = "uptime-kuma";
              }
              {ipBlock.cidr = "100.89.128.1/32";}
            ];
            ports = [
              {
                protocol = "TCP";
                port = 5000;
              }
            ];
          }
        ];
      };
    };
  };
}
