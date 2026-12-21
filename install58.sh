#!/bin/bash
# Run only from a trusted unpacked build in a separate directory.
set -euo pipefail
cd "$(dirname "$0")"
die(){ echo "$*" >&2; exit 1; }
d=/opt/frontier/server
u=frontier-game
unit=/etc/systemd/system/frontier.service
[[ $EUID == 0 && $(uname -m) == x86_64 && -d /run/systemd/system ]] || die 'Use root on Ubuntu x86-64 with systemd'
[[ $(pwd -P) != "$d" ]] || die 'Upload into a separate directory, e.g. /root/frontier58'
command -v flock >/dev/null
exec 8>/run/frontier-install.lock
flock -n 8 || die 'Another install is running'
sha256sum -c SHA256SUMS
arch=x86_64
if ! grep -qw sse4_2 /proc/cpuinfo; then
    arch=x86_32
    grep -qw sse2 /proc/cpuinfo || die 'SSE2 required'
    if [[ ! -x /lib/ld-linux.so.2 ]]; then
        apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends libc6-i386
    fi
fi
echo "CPU -> $arch"
exe=FrontierServer.$arch
for c in ss python3 openssl runuser; do command -v "$c" >/dev/null || die "Missing $c"; done
if ! id "$u" >/dev/null 2>&1; then
    useradd --system --user-group --home-dir "$d" --no-create-home --shell /usr/sbin/nologin "$u"
fi
[[ $(id -u "$u") != 0 && $(getent passwd "$u"|cut -d: -f6) == "$d" ]] || die 'Unexpected service account'
mkdir -p /opt/frontier
[[ ! -L $d ]] || die 'Unexpected server symlink'
if [[ ! -d $d ]]; then install -d -o "$u" -g "$u" -m755 "$d"; fi
as_game(){ runuser -u "$u" -- "$@"; }
as_game test -w "$d" || die "Check access to $d for $u"
stage=$(as_game mktemp -d "$d/.stage.XXXXXX")
trap 'as_game rm -rf -- "$stage"' EXIT
files=("$exe" FrontierServer.pck balance.frontier.json)
for f in "${files[@]}"; do
    as_game tee "$stage/$f" <"$f" >/dev/null
done
as_game chmod 755 "$stage/$exe"
as_game "$stage/$exe" --headless --version || die 'Engine cannot run. For x86_32 check kernel IA32_EMULATION and libc6-i386.'
fresh=0
cfg="$d/server.cfg"
if [[ ! -e $cfg ]]; then
    [[ ! -e $unit && ! -e $d/server_state.json && ! -e $d/saves ]] || die 'Restore missing server.cfg before upgrading'
    fresh=1
    cfg="$stage/server.cfg"
    umask 077
    { cat server.defaults.cfg; printf '\nadmin_password="%s"\nworld="wait"\nmax_players=8\nautosave_min=1.0\nbackup_min=10.0\nbackup_keep=48\npause_empty=true\n' "$(openssl rand -hex 16)"; } | as_game tee "$cfg" >/dev/null
    as_game chmod 600 "$cfg"
    umask 022
    files+=(server.cfg)
else
    [[ -f $unit && ! -L $cfg ]] || die 'Expected existing frontier.service and regular server.cfg'
    as_game grep -Eq '^admin_password="[^"]+"' "$cfg" || die 'Configure admin_password before migration'
fi
port=$(as_game awk -F= '/^port=/{print $2;exit}' "$cfg")
[[ $port =~ ^[0-9]{4,5}$ && $port -ge 1024 && $port -le 65535 ]] || die 'Invalid port'
if ((fresh)); then
    [[ -z $(ss -H -lntu "sport = :$port") ]] || die 'Game port busy'
fi
if [[ -f updates/manifest.txt ]]; then
    test -s updates/FrontierLauncher.zip
    test -d updates/chunks
    ! find updates -type l | grep . || die 'Unexpected update symlinks'
    as_game mkdir -p "$d/updates/chunks"
    tar -C updates -cf - chunks | as_game tar -C "$d/updates" --no-same-owner -xf -
    for f in manifest.txt FrontierLauncher.zip; do as_game tee "$stage/$f" <"updates/$f" >/dev/null; done
fi
backup=$(mktemp -d /opt/frontier/backup-XXXXXXXX)
echo "Backup: $backup"
active=0
if systemctl is-active --quiet frontier; then active=1; fi
if [[ -f $unit ]]; then cp "$unit" "$backup/unit"; fi
for f in 57-start.conf 80-legacy-cpu.conf; do
    if [[ -f $unit.d/$f ]]; then cp "$unit.d/$f" "$backup/$f"; fi
done
if ((active)); then systemctl stop frontier; fi
restart_old(){ if ((active)); then systemctl start frontier; fi; }
if ! (cd "$d"; for f in server.cfg server_state.json saves FrontierServer.x86_64 FrontierServer.x86_32 FrontierServer.pck balance.frontier.json updates/manifest.txt updates/FrontierLauncher.zip; do
    if [[ -e $f ]]; then cp -a --parents "$f" "$backup/" || exit 1; fi
done); then restart_old; die 'Backup failed'; fi
rollback(){
    trap - ERR
    set +e
    systemctl stop frontier
    for f in "${files[@]}" updates/manifest.txt updates/FrontierLauncher.zip; do
        if [[ -f $backup/$f ]]; then as_game tee "$d/$f" <"$backup/$f" >/dev/null; fi
    done
    if [[ -f $backup/unit ]]; then
        cp "$backup/unit" "$unit"
        for f in 57-start.conf 80-legacy-cpu.conf; do
            if [[ -f $backup/$f ]]; then cp "$backup/$f" "$unit.d/"; fi
        done
        systemctl daemon-reload
        restart_old
    fi
    die "Install failed. Check journalctl -u frontier. Backup: $backup"
}
trap rollback ERR
for f in "${files[@]}"; do as_game mv -fT "$stage/$f" "$d/$f"; done
rm -f "$unit.d/57-start.conf" "$unit.d/80-legacy-cpu.conf"
cat >"$unit" <<UNIT
[Unit]
Description=Frontier Corp dedicated server
After=network-online.target
Wants=network-online.target
StartLimitIntervalSec=180
StartLimitBurst=3
[Service]
User=frontier-game
WorkingDirectory=$d
Environment=HOME=$d
Environment=XDG_DATA_HOME=$d/.local/share
Environment=XDG_CONFIG_HOME=$d/.config
Environment=XDG_CACHE_HOME=$d/.cache
ExecStart=$d/$exe --headless --log-file $d/engine.log -- --as-game --server --restart_loop
ExecStop=/bin/sh -c 'echo stop >server.cmd; while kill -0 "\$MAINPID" 2>/dev/null; do sleep 1; done'
Restart=on-failure
RestartSec=5
TimeoutStopSec=90
UMask=0077
LimitCORE=0
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=$d
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload
systemctl enable frontier
systemctl reset-failed frontier || true
systemctl start frontier
ready=0
for i in {1..120}; do
    sleep 1
    pid=$(systemctl show frontier -p MainPID --value)
    if [[ $pid != 0 ]] && ss -Hltnp "sport = :$port" | grep -q "pid=$pid,"; then
        sleep 6
        if [[ $pid == $(systemctl show frontier -p MainPID --value) ]]; then ready=1; break; fi
    fi
done
((ready)) || rollback
if [[ -f $stage/manifest.txt ]]; then
    for f in FrontierLauncher.zip manifest.txt; do
        as_game chmod 644 "$stage/$f"
        as_game mv -fT "$stage/$f" "$d/updates/$f"
    done
fi
trap - ERR
echo "READY: admin 127.0.0.1:$port TCP, game $port UDP after world loads"
echo "Keep TCP private. Admin password: see $d/server.cfg privately."
if [[ -f updates/manifest.txt ]]; then
    echo "Serve $d/updates/ via your HTTPS web server. Publish only that directory."
fi
download=$(awk -F= '/^download_port=/{print $2;exit}' server.defaults.cfg)
if [[ -n $download && -f updates/manifest.txt ]]; then
    [[ $download =~ ^[0-9]{4,5}$ && $download -ge 1024 && $download -le 65535 && $download != "$port" ]] || die 'Invalid download port'
    cat >/etc/systemd/system/frontier-download.service <<UNIT
[Unit]
Description=Frontier LAN update server
After=network.target
[Service]
User=frontier-game
WorkingDirectory=$d/updates
ExecStart=/usr/bin/python3 -m http.server $download --bind 0.0.0.0
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
[Install]
WantedBy=multi-user.target
UNIT
    systemctl daemon-reload
    systemctl enable frontier-download
    systemctl restart frontier-download
    sleep 2
    systemctl is-active --quiet frontier-download || die 'HTTP port busy. Check journalctl -u frontier-download'
    echo "Test only: HTTP on TCP $download. Use HTTPS for public releases."
elif [[ -e /etc/systemd/system/frontier-download.service ]]; then
    systemctl disable --now frontier-download
fi
