# Run: nix eval --offline --no-write-lock-file --impure --file nix/apps/check-homelab-newt.nix
let
  engineer = (builtins.getFlake (toString ../..)).nixosConfigurations.engineer;
  inherit (engineer.pkgs) lib;
  # Compare connector toggles without the app (which requires its private site).
  baseline = (engineer.extendModules {modules = [{workloads.remotePiRelay.enable = lib.mkForce false;}];}).config;
  blueprint = "pangolin-kwg/blueprint.yaml";
  checkSite = c: scope: enabled: let
    site = "homelab-${scope}";
    release = "newt-${site}";
    cred = "newt-cred-${site}";
    template = "pangolin/${cred}.yaml";
    prefix = "pangolin/instances/${site}/";
    public = scope == "public";
    chart = c.services.k3s.manifests.${release}.content;
  in
    assert builtins.hasAttr release c.services.k3s.manifests == enabled;
    assert !enabled || chart.spec.createNamespace;
    assert builtins.hasAttr template c.sops.templates == enabled;
    assert lib.all (k: builtins.hasAttr (prefix + k) c.sops.secrets == enabled) ["endpoint" "newt_id" "newt_secret" "site_id"];
    assert builtins.hasAttr site c.workloads.pangolinInstances == (enabled && public);
    assert builtins.hasAttr site c.workloads.pangolinPrivateSites == (enabled && !public);
    assert !enabled || !(lib.hasInfix c.sops.placeholder."${prefix}site_id" c.sops.templates.${template}.content);
      !enabled || (chart.spec.targetNamespace == "pangolin" && chart.metadata.name == release && c.sops.templates.${template}.mode == "0600" && lib.hasInfix "existingSecretName: ${cred}" chart.spec.valuesContent && lib.hasInfix "disableClients: ${lib.boolToString public}" chart.spec.valuesContent && lib.hasInfix c.sops.placeholder."${prefix}newt_secret" c.sops.templates.${template}.content);
  check = private: public: let
    c =
      (engineer.extendModules {
        modules = [
          {
            workloads.homelabNewt = {
              private.enable = lib.mkForce private;
              public.enable = lib.mkForce public;
            };
            workloads.remotePiRelay.enable = lib.mkForce false;
          }
        ];
      }).config;
  in
    assert c.services.k3s.manifests.pangolin-ns.content
    == {
      apiVersion = "v1";
      kind = "Namespace";
      metadata.name = "pangolin";
    };
    assert checkSite c "private" private && checkSite c "public" public;
    assert c.services.k3s.manifests.newt-cicd.content == baseline.services.k3s.manifests.newt-cicd.content;
    assert c.sops.templates.${blueprint}.content == baseline.sops.templates.${blueprint}.content;
      c.workloads.pangolinResources == baseline.workloads.pangolinResources;
in
  assert check false false && check true false && check false true && check true true; "Homelab private/public Newt isolation checks passed"
