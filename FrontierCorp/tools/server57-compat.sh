#!/bin/bash
# Godot 4.7.2 official x86_32 export template for Build 57 on SSE2-only VPS.
set -euo pipefail
export LC_ALL=C
die() { echo "$*" >&2; exit 1; }
d=/opt/frontier/server
unit=frontier.service
drop=/etc/systemd/system/frontier.service.d/80-legacy-cpu.conf
[[ $EUID == 0 && $(uname -m) == x86_64 ]] || die 'Run on the Ubuntu x86-64 VPS as root.'
cd "$d"
[[ $(systemctl show "$unit" -p User --value) == frontier-game ]] || die 'Unexpected service user.'
if systemctl is-active --quiet "$unit"; then die 'Service already running. No change.'; fi
if grep -qw sse4_2 /proc/cpuinfo; then die 'SSE4.2 present. Use the standard 64-bit server.'; fi
[[ -f server.cfg && -f FrontierServer.pck && -f balance.frontier.json ]] || die 'Missing Build 57 files.'
as_game() { runuser -u frontier-game -- "$@"; }
as_game grep -Eq '^admin_password="[a-f0-9]{32}"' server.cfg || die 'Check admin password configuration.'
as_game sha256sum -c - <<'SUM'
aae0fe6d28337255a2c158e55d4f46b03ad0aaa0f89bac962f7f428e0ec4817f  FrontierServer.pck
SUM
if [[ ! -x /lib/ld-linux.so.2 ]]; then
    apt-get update -qq
    DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends libc6-i386
fi
# Fetch only the deflated linux_release.x86_32 entry. Verify both size and SHA-256 before installation.
url=https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_export_templates.tpz
curl --proto '=https' --proto-redir '=https' -fsSL --retry 2 --max-filesize 28774265 -r 806186333-834960597 "$url" |
as_game python3 -I -c '
import sys, os, hashlib, zlib, tempfile
data=sys.stdin.buffer.read(28774266)
if len(data)!=28774265: sys.exit("Incomplete template")
dec=zlib.decompressobj(-15)
engine=dec.decompress(data,75679865)
if not dec.eof or len(engine)!=75679864 or hashlib.sha256(engine).hexdigest()!="9fb91a3df61c81490006b07f72f0da5468f3981865af6d3900995aeb0e07509e":
    sys.exit("Template integrity check failed")
with tempfile.NamedTemporaryFile(dir=".",delete=False) as t:
    t.write(engine)
    os.fchmod(t.fileno(),0o755)
os.replace(t.name,"FrontierServer.x86_32")
print("Official Godot 4.7.2 template verified")
'
as_game ./FrontierServer.x86_32 --headless --version || die 'Check kernel IA32_EMULATION and libc6-i386.'
install -d -m755 /etc/systemd/system/frontier.service.d
cat >"$drop" <<'UNIT'
[Unit]
StartLimitIntervalSec=180
StartLimitBurst=3
[Service]
Restart=no
LimitCORE=0
ExecStart=
ExecStart=/opt/frontier/server/FrontierServer.x86_32 --headless --log-file /opt/frontier/server/engine-57.log -- --as-game --server --restart_loop
UNIT
systemctl daemon-reload
systemctl reset-failed "$unit" || true
systemctl start "$unit" || true
for i in {1..120}; do
    sleep 1
    systemctl is-active --quiet "$unit" || break
    pid=$(systemctl show "$unit" -p MainPID --value)
    if [[ "$pid" != 0 ]] && ss -Hltnp 'sport = :24680' | grep -q "pid=$pid,"; then
        sleep 3
        systemctl is-active --quiet "$unit" || break
        sed -i 's/^Restart=no$/Restart=on-failure/' "$drop"
        systemctl daemon-reload
        echo 'READY: TCP 24680 (official x86_32).'
        exit 0
    fi
done
systemctl show "$unit" -p ActiveState -p Result -p ExecMainStatus
as_game tail -15 engine-57.log | sed -E '/pass(word)?|парол/I d;s/[[:xdigit:]]{32,}/[redacted]/g'
exit 1
