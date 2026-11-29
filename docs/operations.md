# Operations

[README](../README.md) · [Project map](project-context.md) · [Checks](development.md#checks)

Run commands from the repository root in Bash. They operate on the current
checkout; commit/push is not a prerequisite for deploying it. Never deploy and
prune the same node's store concurrently.

## Workstation access

Prerequisites: Nix with flakes, an authorized SSH identity, SOPS decryption access,
and Bitwarden access if refreshing secrets.

```bash
umask 077
nix develop
```

Shell startup installs formatting/scan hooks, generates `.cache/ssh/config`, and
may decrypt the encrypted `nodes` block into `.cache/nodes.json`. This is an
operator environment, not a side-effect-free inspection command. Direnv runs
the same shell hook when allowed.

| Target | Connection |
| --- | --- |
| `engineer-local` | Engineer LAN IP, SSH port 22 |
| `engineer-remote` | Encrypted Pangolin SSH resource host/port; disabled by default at the edge |
| `pangolin-remote` (alias `pangolin`) | VPS address, SSH port 22 |

There is no `pangolin-local`. Addresses and SSH user come from encrypted node
metadata. The shell uses `~/.ssh/$USER` as the operator identity; it does not use
a configurable identity path from that metadata.

If metadata is missing, `nix run .#bootstrap` decrypts just the node block. With no
age identity, it offers to derive one from `~/.ssh/$(hostname -s)`—a different
convention from runtime SSH. Re-enter the shell after bootstrapping metadata.
Use `nix run .#deploy -- status engineer-local` to test SSH; the standalone
`status` app only pings cached node IPs, even for its “remote” result.

### Kubernetes access

```bash
umask 077
eval "$(nix run .#kubeconfig -- engineer-local)"
kubectl config current-context
kubectl get nodes
k9s
```

This fetches the **cluster-admin** kubeconfig over SSH and caches it at
`.cache/kubeconfig/engineer.yaml`. LAN mode uses cached metadata without SOPS;
remote mode decrypts the full secret document to a temporary file to find the
API endpoint. `engineer-remote` also needs its public SSH resource temporarily
enabled. Protect existing cache-file permissions too; `umask` only affects new
files. Never paste kubeconfig or Secret contents into logs/chat.

## Secrets

Source: [secrets app](../nix/apps/secrets.nix),
[declarations](../secrets/default.nix), [recipient rules](../.sops.yaml).

```text
Bitwarden notes → ignored bitwarden/ plaintext → SOPS-encrypted secrets/secrets.yaml
                                                    ↓
                              host runtime secret files / Kubernetes templates
```

Bitwarden's `homelab-secrets` folder has one YAML note per top-level key; SSH keys
come from a separate folder. Edit those notes in Bitwarden; the app reads them,
it does not push edits back. Direct SOPS edits must also be reconciled there
before a later pull/sync overwrites them.

**Stop on any encryption error.** The current script copies plaintext over the
encrypted destination before encrypting it. Do not assume a failed command left
the old ciphertext intact. Ignoring `bitwarden/` is not filesystem access control.

For a normal refresh, after editing the secure source:

```bash
umask 077
nix run .#secrets -- pull
nix run .#secrets -- sync
sops filestatus secrets/secrets.yaml
```

Confirm the result reports encrypted before staging. Tighten existing plaintext
file permissions too; `umask` only protects newly created files.

Two different bootstrap commands:

| Command | Purpose |
| --- | --- |
| `nix run .#bootstrap` | Materialize local node connection metadata |
| `nix run .#secrets -- bootstrap engineer` | Add SOPS recipients and stage private install files under `.cache/extra-files/engineer` |

On a fresh workstation, `nix run .#secrets -- init` derives the local age identity
from the pulled **Engineer** SSH private key. Do not run it over an existing
identity you need to retain. Recipient additions do not rekey existing ciphertext
by default: review `.sops.yaml`, then explicitly run `nix run .#secrets -- rekey`.

| Host | Current runtime decryption identity |
| --- | --- |
| Engineer | `/root/.ssh/id_ed25519` |
| Pangolin | `/root/.ssh/theadministrator` |

Bootstrap stages named and compatibility keys for installation. Matching private
keys must exist before activation; adding public recipients alone is insufficient.
SOPS replacement is not full credential rotation: database accounts, completed
bootstrap Jobs, app restarts and external permissions may need coordinated work.

## Homelab Newt sites

Both connectors run in the `pangolin` k3s namespace on **Engineer**. Each has
its own Pangolin site identity, HelmChart and credential Secret. Engineer
enables both connectors; each uses only its own credentials.

| Site | Enable option | Intended traffic |
| --- | --- | --- |
| `homelab-private` | `workloads.homelabNewt.private.enable` | Enrolled clients; Remote Pi pilot first. Not registered in the public blueprint renderer. |
| `homelab-public` | `workloads.homelabNewt.public.enable` | Future public proxy resources. Private client connections disabled. No current workload targets this site. |

1. Create separate `homelab-private` and `homelab-public` Newt sites in Pangolin,
   with no initial targets or machine grants. Do not start the generated `sudo nix run` command
   on Engineer: the pod will own that identity. Never put a site secret into a
   command line, Git or a Nix expression.
2. Follow [Secrets](#secrets) to populate `endpoint`, `newt_id`, `newt_secret`
   and `site_id` under `pangolin/instances/homelab-private` in Bitwarden/SOPS.
   Copy `newt_id` from **Credentials → ID** and `site_id` from **Sites → homelab-private
   → General → Identifier** after creation. The pod needs only the first three
   fields; the host blueprint sync uses the private site identifier.
   When provisioning `homelab-public`, use the same four fields under
   `pangolin/instances/homelab-public` with that site's own credentials and identifier.
3. Set only the selected enable option to `true` in
   [Engineer's node config](../nodes/engineer/default.nix). Evaluate/build and
   deploy Engineer during an approved window. The `pangolin` namespace is always
   declared, like `proxy`. The flags control only the sites and their credentials.
   Each Newt HelmChart also sets `createNamespace: true` so a first install does
   not depend on k3s applying the Namespace manifest before the Helm job.
4. Check `kubectl -n kube-system get helmchart newt-homelab-private newt-homelab-public`,
   `kubectl -n pangolin get pods -L newt.instance`, and that both sites show
   connected in Pangolin. The connector alone grants
   no access. See [Remote Pi](#remote-pi-private-relay) for machine enrollment.

Keep CI on `cicd-gitops` and Jellyfin on `engineer-kernel`. To retire one
connector, revoke its site access, disable only its option and deploy. Verify
its HelmChart/release and namespaced Secret are removed; manifest symlink
cleanup does **not** uninstall live objects. Do not delete the shared namespace.

## Remote Pi private relay

Engineer declares [one relay](../workloads/namespace/proxy/apps/remote-pi-relay/default.nix)
and a private **host** resource keyed `remote-pi`. The initial blueprint registers
it **enabled** for the built-in Admin role, with no machine grants. The host activation sync owns both public
and private declarations. Verify the existing public routes in the same apply;
do not send a second partial blueprint or maintain this resource by hand.

1. After deploying, verify the Newt site above, then
   `kubectl -n proxy get certificate/remote-pi-relay pvc/remote-pi-relay` and
   `kubectl -n proxy rollout status deploy/remote-pi-relay`. The relay PVC should
   be bound and its Certificate Ready. On Engineer check
   `systemctl status pangolin-kwg-blueprint-sync.service`; in Pangolin confirm
   **Private Resources → Remote Pi relay** is enabled and attached only to
   `homelab-private`. A successful Nix activation alone does not prove sync.
2. Enroll one Pangolin **machine client per PC** and protect each client's own
   enrollment secret on that PC. Put the two **Machines → Identifier** values
   (not their IDs/secrets for login, and not Remote Pi public keys) in Bitwarden/SOPS.
   After syncing those values, replace the empty list in `nodes/engineer/default.nix`, e.g.:

   ```nix
   workloads.remotePiRelay.machineIdKeys = [
     "pangolin/machines/pi-a/identifier"
     "pangolin/machines/pi-b/identifier"
   ];
   ```

   These are example **key paths**, not credentials. The module declares just
   those SOPS keys. Rebuild/deploy, then verify the resource is enabled, both
   intended machines are assigned, TCP is limited to 443, and UDP and ICMP
   are off. Upstream Pangolin also retains its built-in Admin role.
3. With alias resolution enabled on each client, check
   `curl --fail https://pi-relay.<base-domain>/health` returns `OK` with a
   trusted certificate. The alias uses the existing `admin/base_domain` value;
   DNS-01 issues a dedicated cert (the name appears in certificate transparency).
   No public A record, Ingress, VPS ACME key sync or MetalLB IP is required.
   Verify the relay is **unreachable** off VPN and from an enrolled, unassigned
   non-admin client. The [private blueprint](../workloads/namespace/proxy/apps/remote-pi-relay/pangolin-blueprint.nix)
   owns the alias; there is no Pi-hole record or Traefik middleware because the
   relay has no LAN ingress. Only private Newt pods may reach the relay on 8443.
   [Uptime Kuma](../workloads/namespace/proxy/apps/remote-pi-relay/uptime.nix) uses
   a separate cluster-only listener on 8081 that proxies only `/health`; it cannot
   pair devices or reach mesh routes. The monitor appears under **Private** on the
   existing Kuma status page. Its green status is not a VPN, TLS or pairing test.
   Confirm NetworkPolicy enforcement on the running cluster.
4. On each Remote Pi 0.7.0 client save the **previous** effective URL, then
   `/remote-pi relay url https://pi-relay.<base-domain>`, `/remote-pi relay stop`,
   `/remote-pi relay start` and `/remote-pi config`. An environment override
   (`REMOTE_PI_RELAY`) takes precedence. Ensure the Owner-signed mesh listing both
   PCs has been published to **this** relay (the old relay's database is not
   migrated). If using a pairing app, it too needs an authorized private path.
   Discover the remote peer with `list_peers`, send a fresh unicast each way and
   require `received`. Repeat after a pod restart. A healthy HTTPS probe is not
   a message-delivery test.

**Rollback:** clearing `machineIdKeys` revokes machine grants but leaves Admin access.
To pause the route as well, set `workloads.pangolinPrivateResources.remote-pi.enabled = false;`,
apply and verify it is disabled **before** removing both the workload and its override. Restore the clients' old URLs.
If retiring the service, disable `workloads.remotePiRelay.enable`, reconcile
remaining k3s/Pangolin objects explicitly, and retain the PVC. Back up the
SQLite membership database using a consistent snapshot or stopped writer;
it stores authorization metadata, not message history. The relay operator
is in the trust path; transport TLS is not end-to-end encryption.

## Install a new machine

**Destructive: partitions disks, installs NixOS and reboots. The wrapper has no
install confirmation gate.** This is not the update procedure.

Before proceeding:

1. Check the target's SSH identity and hostname through an independent channel.
2. Review its exact disk device/partitions: [Engineer](../nodes/engineer/disko.nix)
   or [Pangolin](../nodes/pangolin/disk-config.nix). These are machine-specific.
3. Verify recoverable off-host data backups and staged SOPS keys. For a new site,
   complete [Pangolin/WireGuard provisioning](../nodes/engineer/bootstrapping.md).
4. Review Engineer's [initial account/SSH defaults](housekeeping-audit.md#access-and-secrets)
   before exposing a fresh installation.

For **one chosen host**, stage keys, review recipient changes, and rekey if needed:

```bash
nix run .#secrets -- bootstrap engineer
# After reviewing any recipient changes:
nix run .#secrets -- rekey
nix run .#deploy -- install engineer-local
```

For the VPS use `bootstrap pangolin` and `install pangolin-remote` instead. The
installer builds remotely and uses `.cache/extra-files/<node>` when present.
Per-node rescue/install images are also available:
`nix build .#engineer-install-iso` or `nix build .#pangolin-install-iso`.

## Update an existing machine

**GitLab:** before a version change, check the running release against GitLab's
[required upgrade stops](https://docs.gitlab.com/update/upgrade_paths/) and
[chart mappings](https://docs.gitlab.com/charts/installation/version_mappings/).
Complete backups and background migrations before advancing. See
[GitLab and Redis](#gitlab-and-redis) for the current deployment and recovery boundaries.

1. Review the diff and run [local checks](development.md#checks).
2. For stateful changes, complete the [data checklist](#data-and-recovery) first.
3. Activate **one target at a time**:

```bash
nix run .#deploy -- update engineer-local
# Or, for the VPS:
nix run .#deploy -- update pangolin-remote --low-cost
```

`update`/`switch` use nixos-rebuild-ng with both build and target host set to the
selected SSH target. `test` also performs live activation. `--low-cost` is accepted
only for update/switch/test and forwards `--max-jobs 1 --cores 1`. These are
scheduling limits, **not a CPU/RAM cap**, and do not alter an already-running build.
Do not start another deployment to “apply” the flag to one in progress.

After Engineer activation, with the correct kubeconfig:

```bash
kubectl -n kube-system get helmcharts
kubectl get pods -A
kubectl get pvc -A
ssh engineer-local 'systemctl --no-pager status k3s.service pangolin-kwg-blueprint-sync.service'
```

After VPS activation:

```bash
ssh pangolin-remote 'systemctl --no-pager status pangolin.service gerbil.service traefik.service livekit.service lk-jwt-service.service'
```

Inspect failed Helm Jobs/events, the changed app's rollout, logs and actual
behavior. Test the intended LAN/public path. A successful Nix switch is not proof
that charts reconciled, the whole-org blueprint synced, or a backend works.
For [SearXNG](../workloads/namespace/dashboard/apps/searxng/settings.nix), test a
real search in a fresh browser session; `/healthz` alone does not test engines.

## GitLab and Redis

GitLab's [Helm values](../workloads/namespace/cicd/apps/gitlab/helm.nix) use
PostgreSQL, MinIO and Redis outside the GitLab chart. Redis is a permanent
[Nix-managed k3s workload](../workloads/namespace/cicd/apps/gitlab/redis.nix) in
`cicd`, not a native NixOS service or a second Helm release.

- Deployment, Service and PVC are named `gitlab-redis-external`.
- The Service is cluster-only on port 6379, with exporter metrics on 9121.
- One replica with `Recreate` uses an 8 GiB `local-path` claim and AOF persistence
  (`appendfsync everysec`). This is single-node storage, not high availability.
- Redis and GitLab share `cicd/gitlab-redis-secret`, key `secret`. Preserve that
  generated credential alongside the data; it is not declared as a SOPS value.
- Startup configures authentication without placing the password in process
  arguments. There is no migration marker: **an empty PVC starts an empty Redis**.
  Never replace the existing claim as a routine fix for a startup failure.

With configured cluster access:

```bash
kubectl -n cicd rollout status deployment/gitlab-redis-external
kubectl -n cicd exec deployment/gitlab-redis-external -c redis -- redis-cli ping
kubectl -n cicd get pvc gitlab-redis-external
```

### Backup and recovery

Protect PostgreSQL, Gitaly/repositories, MinIO GitLab buckets, the full Redis AOF
directory/manifest, and generated Secrets, especially `gitlab-rails-secret` and
`gitlab-redis-secret`. Keep encrypted copies off Engineer and test restoration.

Toolbox backup storage is wired to the existing `gitlab-backups`/`gitlab-tmp`
MinIO buckets. This does not enable a backup schedule or create off-host copies.
The standard backup command is:

```bash
kubectl -n cicd exec deployment/gitlab-toolbox -c toolbox -- backup-utility --s3tool s3cmd
```

Inspect `:skipped` in `backup_information.yml`: a successful archive can omit
object-store components. Back up omitted objects and required MinIO metadata
separately. Redis persistence and Rails secrets also require separate handling.
For a cold Redis copy, stop its clients and Redis first; never copy a changing
AOF or mount one writable volume in two Redis servers.

Recover a matched GitLab version with consistent SQL, repositories, objects,
Redis data and keys. Restore data into the intended PVC **before** starting
Redis/GitLab, and validate the AOF without `--fix` on the only recovery copy.
An older Helm revision or NixOS generation does not undo database migrations.
See the [official backup/restore guide](https://docs.gitlab.com/charts/backup-restore/).

### Native MCP

The configured GitLab release provides native HTTP MCP at
`https://gitlab.dobryops.com/api/v4/mcp`. Verify **Admin > Settings > General >
Visibility and access controls > MCP client access > Allow connection to GitLab**.
Authorize the client in the browser with the `mcp` scope; no legacy experiment
flags, separate MCP proxy, or new public port is required. GitLab's public route
does not use Pangolin SSO. See [GitLab MCP](https://docs.gitlab.com/user/model_context_protocol/mcp_server/).

## Questarr

Sources: [options/imports](../workloads/namespace/media/apps/questarr/default.nix),
[workload and storage](../workloads/namespace/media/apps/questarr/helm.nix),
[public route](../workloads/namespace/media/apps/questarr/pangolin-blueprint.nix),
[selected credentials](../workloads/namespace/media/apps/questarr/secret.nix).
These are configuration declarations, not evidence of deployment or safe imports.

### Restricted setup and publication

The Questarr module defaults `workloads.questarr.publish` to `false` for first-run
bootstrap. Engineer explicitly enables it after native-account setup, publishing
LAN ingress, MetalLB/DNS and the SSO-protected public resource. To return to the
unpublished configuration, set the option to `false` and deploy. The internal
ClusterIP Service remains on port 8106 (container port 5000);
**ClusterIP is not isolation from other cluster workloads.** Use separately
authorized, operator-controlled restricted access for native administrator setup.
Create the administrator before ordinary exposure, then verify subsequent setup
is rejected. Native login must protect both eventual LAN and public routes;
public Pangolin SSO is additional protection, with no bypass rules.

`workloads.questarr.trustProxy` defaults to the string `"false"`. Engineer trusts
its verified pod subnet (`10.42.0.0/24`) and edge peer (`100.89.128.1/32`), while the
[app ingress policy](../workloads/namespace/media/apps/questarr/networking.nix)
limits port 5000 to Traefik, Kuma and that edge. The external-IP Service uses
`externalTrafficPolicy: Local`; a Questarr-only NAT exception preserves the edge
identity before the shared WG masquerade rule. Other WG services are unchanged.

`APP_URL` and `ALLOWED_ORIGINS` use the SOPS domain with HTTPS. The public WG path
still reaches the HTTP backend directly, not LAN Traefik. Check forwarding,
secure cookies, protected APIs and authenticated Socket.IO on both routes after
proxy/network changes; never fabricate HTTPS for plaintext clients or expand
proxy trust without checking ingress restrictions. LAN IP is `192.168.2.54` and
the WG Service port is 8106.

The stock entrypoint is configured to start as root with only CHOWN/SETUID/SETGID
capabilities and drop to UID/GID 1000. Verify that drop and appdata/shared-file
access at rollout; do not fix permissions by recursively changing shared media
ownership. One replica with `Recreate` uses a dedicated 5 GiB local-path RWO
claim at `/app/data`, with SQLite at `/app/data/sqlite.db`. Confirm actual
local-path placement and retain both this claim and `media-pvc`.

### Credentials and existing integrations

The selected SOPS inputs are `media/questarr/jwt_secret`,
`media/questarr/igdb/client_id`, `media/questarr/igdb/client_secret`, plus
`pangolin/resources/questarr/domain`. Maintain them through the existing
[manual Bitwarden/SOPS workflow](#secrets); do not replace operator-provisioned
ciphertext as part of app setup. Presence of keys does not prove their validity.
`CREDENTIALS_ENCRYPTION_KEY`, `NEXUSMODS_API_KEY` and `STEAM_API_KEY` are deliberately
not injected; do not add optional keys without reviewing logging exposure.

Integration credentials and settings are application-managed state, not additional
Nix-provisioned connections. Configure the existing services in Questarr:

- Prowlarr: `http://prowlarr.media.svc.cluster.local:9696`. Plain HTTP requires
  the supported `allowInsecureLan` opt-in; do not assume HTTP is accepted by default.
- qBittorrent: `http://qbittorrent.media.svc.cluster.local:8080`.
- NZBGet: `http://nzbget.media.svc.cluster.local:6789`.

Questarr offers optional [RomM folder mapping and API integration](https://github.com/Doezer/Questarr/blob/v1.6.0/docs/LIBRARY_IMPORT.md#romm-integration).
Neither is configured by Nix. Leave automatic imports, RomM sync/rescans,
overwrite and source deletion off until the handoff has been tested in staging.

### Shared paths and RomM handoff

The whole existing `media-pvc` is mounted read/write at `/downloads`, without a
`subPath`. Questarr can therefore change other consumers' files: this is an
accepted shared-storage trust boundary, not a private downloads volume.

These are aliases of the same existing directory, not a migration:

| View | N64 directory |
| --- | --- |
| Engineer host | `<actual local-path PV directory>/roms/n64` |
| `media-pvc` relative path | `roms/n64` |
| RomM container | `/romm/library/roms/n64` |
| Questarr container | `/downloads/roms/n64` |

Resolve the actual bound PV directory; do not guess its generated host path or
create a host `romm/library` directory. RomM folder mapping is a separate
application setting and does not require an API token. Don't assume it is on:
verify that the generated path uses the existing lowercase `n64`, not `N64`,
before ever pointing automatic import at the library.

Use a reviewed manual handoff, or an ordinary staging directory on the same PVC
such as `/downloads/questarr-staging`, followed by reviewed placement into the
existing lowercase tree. This needs no new PVC, symlink, postprocessor or consumer
migration. Before real imports, separately authorize disposable synthetic tests
of computed and final destinations, collision behavior and source preservation.
Serialize reviewed handoffs to avoid cross-download collisions; keep source
deletion off and do not treat a successful download as proof of safe placement.

Glance's bookmark does not imply reachability while unpublished. Kuma uses
`http://questarr.media.svc.cluster.local:8106/api/health`, accepting only 200,
independently of publication; its versioned bootstrap Job reconciles the monitor.
Startup, readiness and liveness probes also use `/api/health`, not the
IGDB-dependent `/api/ready`. A health 200 proves neither authentication,
integration correctness nor import safety. See [data and recovery](#data-and-recovery)
before upgrading or reverting Questarr.

## Store maintenance

```bash
nix run .#store-cleanup -- engineer-local --report
# Destructive to rollback history; prompts for the exact target:
nix run .#store-cleanup -- engineer-local --clean
# Also permits a service-interrupting reboot:
nix run .#store-cleanup -- engineer-local --clean --reboot
```

Use `pangolin-remote` for the VPS. **Never reboot through `engineer-remote`**:
startup blueprint sync disables its SSH resource. If a reboot completed but the
health wait failed, resolve the error and retry `--clean` alone.

Cleanup requires the selected system to be active and booted, SSH plus node-core
services healthy, and no unresolved newer generations after rollback. Unrelated
failed units warn. It keeps current + one previous system generation, refreshes
boot entries, garbage-collects and optimizes. Errors stop subsequent steps, not
undo completed ones. App/PVC data, user profiles and other GC roots are untouched.
Both hosts also have weekly automatic GC with 30-day retention; manual cleanup
does not change that policy.

## Data and recovery

The repository does **not** establish a complete off-host backup/restore system.
Before a reinstall or stateful upgrade, confirm where these copies exist and
verify an isolated restore—not merely that an archive can be listed.

| State | Protect together |
| --- | --- |
| PostgreSQL | Databases, roles/grants, migration state, app credentials and coordinated uploads/files |
| MinIO and GitLab | Objects/buckets, Git repositories, configuration and keys; GitLab depends on SQL, S3 and Redis |
| GitLab Redis | Full multi-part AOF directory/manifest and authentication Secret; see [backup and recovery](#backup-and-recovery) |
| Application/media PVCs | Local-path contents and app keys; requested PVC size is not a disk quota or a backup |
| Questarr | Consistent complete `/app/data`, SQLite/journal state and generated encryption material, plus shared-media files; see [Questarr](#questarr) |
| Pangolin | `/var/lib/pangolin`, organization/site identities, API and WG credentials, ACME state |
| Grafana/Kuma | SQLite/data plus keys; see [manual monitoring backups](monitoring-storage-backups.md) |
| Agents and research KB | Mutable `.hermes` profiles/OAuth, campaign state, authoritative KB/Git repository |
| Secret recovery | Bitwarden/SSH/SOPS identities stored securely outside the machines being recovered |

Grafana declares a 10 GiB Helm-owned PVC with `Recreate`; Kuma declares its existing
2 GiB PVC with `Recreate`. **Enabling persistence does not copy an older Grafana
`emptyDir`.** Check actual storage before replacing a legacy pod. Homarr board
JSON snapshots are not automatically imported by the Nix configuration.

Questarr appdata and its backups are credential-bearing: integration settings
and generated encryption material live there, and not all settings should be
assumed encrypted. Preserve a consistent complete copy, not just `sqlite.db`.
For Questarr recovery, disable publication and pause writers as needed while
retaining both claims. Restore compatible pre-change appdata and image together;
a NixOS rollback does not reverse SQLite migrations. No automatic Questarr backup
or tested restore is established by these declarations. Do not delete PVCs or
clean shared media as a recovery shortcut.

For rollback after a database migration: stop writers, preserve evidence, and
restore compatible pre-upgrade data/files/keys before starting the old image.
Reverting image pins or selecting a NixOS generation alone does not reverse it.
Keep required PVC settings when reverting; do not accidentally return Grafana to
`emptyDir`. Removing an app requires an explicit resource/data/credential removal
plan, not just deleting its Nix import.
