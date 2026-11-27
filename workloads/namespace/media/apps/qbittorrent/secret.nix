{config, ...}: {
  sops = {
    templates = {
      "qbittorrent/qbittorrent-conf.yaml" = {
        content = ''
          apiVersion: v1
          kind: Secret
          metadata:
            name: qbittorrent-conf
            namespace: media
          type: Opaque
          stringData:
            QBIT_USERNAME: admin
            QBIT_PASSWORD: "${config.sops.placeholder."qbittorrent/password"}"
            qbittorrent.conf: |
              [AutoRun]
              enabled=false
              program=

              [BitTorrent]
              Session\AddTorrentStopped=false
              Session\DefaultSavePath=/downloads/downloads/
              Session\Interface=tun0
              Session\InterfaceName=tun0
              Session\Port=6881
              Session\QueueingSystemEnabled=true
              Session\SSL\Port=41258
              Session\ShareLimitAction=Stop
              Session\TempPath=/downloads/downloads/incomplete/
              Session\DHTEnabled=true
              Session\LSDEnabled=true
              Session\PeXEnabled=true

              [LegalNotice]
              Accepted=true

              [Meta]
              MigrationVersion=8

              [Network]
              PortForwardingEnabled=false
              Proxy\HostnameLookupEnabled=false
              Proxy\Profiles\BitTorrent=true
              Proxy\Profiles\Misc=true
              Proxy\Profiles\RSS=true

              [Preferences]
              Connection\PortRangeMin=6881
              Connection\UPnP=false
              Downloads\SavePath=/downloads/
              Advanced\AnonymousMode=true
              Downloads\TempPath=/downloads/incomplete/
              WebUI\Address=*
              WebUI\ServerDomains=*
              WebUI\HostHeaderValidation=false
              WebUI\CSRFProtection=false
              WebUI\Username=admin
              WebUI\Password_PBKDF2="${config.sops.placeholder."qbittorrent/password_hash"}"
        '';
        path = "/var/lib/rancher/k3s/server/manifests/qbittorrent-conf.yaml";
        owner = "root";
        group = "root";
        mode = "0644";
      };
    };
  };
}
