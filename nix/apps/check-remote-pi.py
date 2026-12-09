"""Evaluate the pilot and a synthetic two-machine grant; no decryption or cluster."""
import json
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def run(*args, stdin=None):
    return subprocess.run(args, input=stdin, cwd=ROOT, text=True, capture_output=True,
                          check=True, timeout=90).stdout


def evaluate(overrides):
    expr = '''e: let c = (e.extendModules {modules = [({lib,...}: { OVERRIDES })];}).config;
      in { blueprint = c.sops.templates."pangolin-kwg/blueprint.yaml".content;
           placeholders = c.sops.placeholder;
           manifests = builtins.mapAttrs (_: m: m.content) (e.pkgs.lib.filterAttrs
             (k: _: e.pkgs.lib.hasPrefix "remote-pi-" k) c.services.k3s.manifests);
           cert = (c.sops.templates."proxy/remote-pi-cert.yaml" or {content = "null";}).content;
           monitors = c.sops.templates."uptime-kuma/monitors.yaml".content;
           dns = c.workloads.localDnsRecords;
           pihole = c.sops.templates."helm/pihole.yaml".content; }'''.replace('OVERRIDES', overrides)
    v = json.loads(run('nix', 'eval', '--offline', '--no-write-lock-file', '--json',
                       '.#nixosConfigurations.engineer', '--apply', expr))
    # Exercise the actual wire format: substitute realistic scalar values BEFORE YAML parsing.
    bp, cert, pihole = v['blueprint'], v['cert'], v['pihole']
    for k, value in {'admin/base_domain': 'example.test',
                     'pangolin/instances/homelab-private/site_id': 'private-site-2',
                     'fixture/a': 'pilot-a', 'fixture/b': 'pilot-b'}.items():
        if k in v['placeholders']:
            bp = bp.replace(v['placeholders'][k], value)
            cert = cert.replace(v['placeholders'][k], value)
            pihole = pihole.replace(v['placeholders'][k], value)
    v['blueprint'] = json.loads(run('yq', '-o=json', '.', '-', stdin=bp))
    v['cert'] = json.loads(cert)
    values = run('yq', '-r', '.spec.valuesContent', '-', stdin=pihole)
    v['host_entries'] = run('yq', '-r', '.extraEnvVars.FTLCONF_dns_hosts', '-', stdin=values).strip().split(';')
    monitors = json.loads(run('yq', '-r', '.data."monitors.json"', '-', stdin=v['monitors']))
    v['monitors'] = [m for m in monitors if m['name'] == 'Remote Pi relay']
    return v


off = evaluate('workloads.remotePiRelay = { enable = lib.mkForce false; machineIdKeys = ["fixture/a"]; };')
assert not off['manifests'] and off['cert'] is None and not off['monitors']
assert 'remote-pi' not in off['blueprint'].get('private-resources', {})
assert 'remote-pi' not in off['dns']
paused = evaluate('workloads.pangolinPrivateResources.remote-pi.enabled = false;')
assert paused['blueprint']['private-resources']['remote-pi']['enabled'] is False
for lan, machines in ((False, []), (True, []), (True, ['pilot-a', 'pilot-b'])):
    keys = '["fixture/a" "fixture/b"]' if machines else '[]'
    overrides = f'workloads.remotePiRelay.machineIdKeys = lib.mkForce {keys};'
    v = evaluate(overrides if lan else overrides + ' workloads.remotePiRelay.lanIP = lib.mkForce null;')
    bp = v['blueprint']
    assert bp['public-resources'] == off['blueprint']['public-resources']
    assert 'remote-pi' not in bp['public-resources']
    assert {k: r for k, r in v['dns'].items() if k != 'remote-pi'} == off['dns']
    assert ('remote-pi' in v['dns']) == lan
    assert ('192.168.2.24 pi-relay.example.test' in v['host_entries']) == lan
    assert bp['private-resources']['remote-pi'] == {
        'name': 'Remote Pi relay', 'mode': 'host', 'sites': ['private-site-2'],
        'destination': 'remote-pi-relay.proxy.svc.cluster.local', 'alias': 'pi-relay.example.test',
        'tcp-ports': '443', 'udp-ports': '', 'disable-icmp': True,
        'machines': machines, 'enabled': True}
    cert = v['cert']['spec']
    assert cert['dnsNames'] == ['pi-relay.example.test'] and cert['issuerRef']['name'] == 'letsencrypt-dns'
    m = v['manifests']
    svc = m['remote-pi-service']['spec']
    assert svc['type'] == 'ClusterIP' and 'externalIPs' not in svc
    assert svc['ports'] == [{'name': 'https', 'port': 443, 'targetPort': 'https'},
                            {'name': 'health', 'port': 8081, 'targetPort': 'health'}]
    assert ('remote-pi-lan-service' in m) == lan
    if lan:
        assert m['remote-pi-lan-service']['spec'] == {
            'type': 'LoadBalancer', 'selector': svc['selector'], 'loadBalancerIP': v['dns']['remote-pi']['ip'],
            'ports': [{'name': 'https', 'port': 443, 'protocol': 'TCP', 'targetPort': 'https'}],
            'externalTrafficPolicy': 'Local', 'allocateLoadBalancerNodePorts': False,
            'loadBalancerSourceRanges': ['192.168.1.0/24']}
    monitor, = v['monitors']
    assert monitor['url'] == 'http://remote-pi-relay.proxy.svc.cluster.local:8081/health'
    assert monitor['group'] == 'Private' and monitor['accepted_statuscodes'] == ['200']
    pod = m['remote-pi-deployment']['spec']['template']
    policy = m['remote-pi-policy']['spec']
    assert policy['podSelector']['matchLabels'] == svc['selector'] == pod['metadata']['labels']
    assert policy['ingress'] == [{'from': [{
        'namespaceSelector': {'matchLabels': {'kubernetes.io/metadata.name': 'pangolin'}},
        'podSelector': {'matchLabels': {'newt.instance': 'homelab-private'}}}]
        + ([{'ipBlock': {'cidr': '192.168.1.0/24'}}] if lan else []),
        'ports': [{'port': 8443, 'protocol': 'TCP'}]}, {'from': [{
        'namespaceSelector': {'matchLabels': {'kubernetes.io/metadata.name': 'monitoring'}},
        'podSelector': {'matchLabels': {'app.kubernetes.io/name': 'uptime-kuma'}}}],
        'ports': [{'port': 8081, 'protocol': 'TCP'}]}]
    tls = next(c for c in pod['spec']['containers'] if c['name'] == 'tls')
    assert {p['name']: p['containerPort'] for p in tls['ports']} == {'https': 8443, 'health': 8081}
    assert not any(obj['kind'] in ('Ingress', 'IngressRoute') for obj in m.values())
    assert m['remote-pi-deployment']['spec']['strategy']['type'] == 'Recreate'
    volumes = {vol['name']: vol for vol in pod['spec']['volumes']}
    assert volumes['tls']['secret']['secretName'] == cert['secretName']
    assert volumes['data']['persistentVolumeClaim']['claimName'] == m['remote-pi-pvc']['metadata']['name']
print('PASS: LAN DNS/HTTPS, Pangolin relay, TLS, storage and Kuma isolation')
