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

Engineer runs `homelab-private` and `homelab-public` in the `pangolin` namespace.
For each site, store `endpoint`, `newt_id`, `newt_secret` and `site_id` under
`pangolin/instances/<site>` in [Bitwarden/SOPS](#secrets). Use **Credentials → ID**
for `newt_id` and **General → Identifier** for `site_id`. After deploying Engineer,
check `kubectl -n pangolin get pods -L newt.instance` and confirm both sites are connected in Pangolin.

## Remote Pi private relay

- **LAN:** With Pangolin disconnected, clients on `192.168.1.0/24` using Pi-hole
  resolve `pi-relay.<base-domain>` to `192.168.2.24`. HTTPS goes straight to the
  relay; no Pangolin grant is checked. Remote Pi pairing is still required.
- **Off LAN:** Connect to `homelab-private` with DNS alias override enabled. Admins
  have access; grant other machines via `workloads.remotePiRelay.machineIdKeys` on Engineer.
- **Squid:** `workloads.remotePiRelay.allowSquid` routes proxy requests to the relay’s
  internal Service instead of the LAN IP. Anyone who can use Squid can reach the
  relay through it; Remote Pi authentication still applies. From WSL with the
  proxy on, check for `CONNECT=200 HTTPS=200`, then confirm a fresh Pi session sees
  its remote peers:

  ```bash
  curl -fsS -w '\nCONNECT=%{http_connect} HTTPS=%{http_code}\n' https://pi-relay.dobryops.com/health
  ```

- **Check:** `curl -fsS https://pi-relay.<base-domain>/health` should return `OK`.
  Use that URL without `/health` in Remote Pi. Do not forward the LAN port from the WAN.
- **Pause:** Set `workloads.remotePiRelay.lanIP = null;` to withdraw LAN access and
  `workloads.pangolinPrivateResources.remote-pi.enabled = false;` to pause off-LAN access.
  Set `workloads.remotePiRelay.allowSquid = false;` to revoke the Squid path.
  If disabling LAN access, remove any stale `remote-pi-relay-lan` Service in `proxy`
  after deploying; retain the PVC.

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
