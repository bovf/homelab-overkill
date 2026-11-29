# Private host resources are independent of public blueprints and LAN Services.
{
  config,
  lib,
  ...
}: let
  inherit (lib) mkOption types;
  inherit (config.workloads) pangolinPrivateResources pangolinPrivateSites;
  machineKeys = lib.unique (lib.concatMap (r: r.machineIdKeys) (lib.attrValues pangolinPrivateResources));
in {
  options.workloads = {
    pangolinPrivateSites = mkOption {
      type = types.attrsOf types.str;
      default = {};
      description = "Enabled private Newt site names mapped to their SOPS site Identifier keys.";
    };
    pangolinPrivateResources = mkOption {
      default = {};
      description = "Private host resources with explicit machine grants.";
      type = types.attrsOf (types.submodule ({config, ...}: {
        options = {
          enabled = mkOption {
            type = types.bool;
            default = config.machineIdKeys != [];
            description = "Enable the resource. With no machine grants only Pangolin's built-in Admin role has access.";
          };
          name = mkOption {type = types.str;};
          site = mkOption {
            type = types.str;
            description = "Key in pangolinPrivateSites (not a public or Basic WireGuard site).";
          };
          destination = mkOption {
            type = types.str;
            description = "Single hostname or IP reachable from this site's connector.";
          };
          alias = mkOption {type = types.str;};
          tcpPort = mkOption {type = types.port;};
          machineIdKeys = mkOption {
            type = types.listOf types.str;
            default = [];
            description = "SOPS paths containing Pangolin machine Identifiers (niceIds), never enrollment secrets.";
          };
        };
      }));
    };
  };

  config = {
    assertions =
      lib.mapAttrsToList (key: r: {
        assertion = builtins.hasAttr r.site pangolinPrivateSites;
        message = "Private resource ${key} requires an enabled private Newt site: ${r.site}";
      })
      pangolinPrivateResources;
    sops.secrets = lib.genAttrs machineKeys (_: {});
  };
}
