#!/bin/bash
# Recovery for the first-run Build 57 unit. No world or website files are replaced.
set -euo pipefail
export LC_ALL=C
dir=/opt/frontier/server
unit=frontier.service
drop=/etc/systemd/system/frontier.service.d
[[ $EUID == 0 ]] || exit 1
cd "$dir"
[[ $(systemctl show -p User --value "$unit") == frontier-game ]] || exit 1
systemctl stop "$unit"
umask 077
install -d -m 755 "$drop"
cat > "$drop/57-start.conf" <<'UNIT'
[Unit]
StartLimitIntervalSec=180
StartLimitBurst=3
[Service]
Restart=no
LimitCORE=0
Environment=HOME=/opt/frontier/server
Environment=XDG_DATA_HOME=/opt/frontier/server/.local/share
Environment=XDG_CONFIG_HOME=/opt/frontier/server/.config
Environment=XDG_CACHE_HOME=/opt/frontier/server/.cache
ExecStart=
ExecStart=/opt/frontier/server/FrontierServer.x86_64 --headless --log-file /opt/frontier/server/engine-57.log -- --as-game --server --restart_loop
UNIT
chmod 644 "$drop/57-start.conf"
systemctl daemon-reload
runuser -u frontier-game -- python3 -I - <<'PY'
import os,re,tempfile,secrets,pathlib
p=pathlib.Path('server.cfg')
if p.is_symlink() or not p.is_file(): raise SystemExit('Invalid server.cfg')
data,n=re.subn(r'(?m)^admin_password=.*$', 'admin_password="'+secrets.token_hex(16)+'"',p.read_text())
if n!=1: raise SystemExit('Unexpected admin_password field count')
with tempfile.NamedTemporaryFile('w',dir='.',delete=False) as f:
    f.write(data)
os.replace(f.name,p)
print("Admin password rotated. No password in diagnostics.")
PY
free -h
df -h .
nproc
runuser -u frontier-game -- sha256sum -c - <<'SUMS'
aae0fe6d28337255a2c158e55d4f46b03ad0aaa0f89bac962f7f428e0ec4817f  FrontierServer.pck
d9f79ab89b5ae369aeed11c6052d402e8218cd503bf85b4a235f9c30c46a7c63  FrontierServer.x86_64
SUMS
runuser -u frontier-game -- test -r balance.frontier.json
systemctl reset-failed "$unit" || true
since=$(date '+%F %T')
systemctl start "$unit" || true
for i in {1..90};do
    sleep 1
    systemctl is-active --quiet "$unit" || break
    pid=$(systemctl show "$unit" -p MainPID --value)
    if [[ "$pid" != 0 ]] && ss -Hltnp "sport = :24680" | grep -q "pid=$pid,"; then
        sleep 3
        systemctl is-active --quiet "$unit" || break
        sed -i 's/^Restart=no$/Restart=on-failure/' "$drop/57-start.conf"
        systemctl daemon-reload
        echo 'READY: TCP 24680. Restart limit 3/180s.'
        exit 0
    fi
done
echo 'DIAGNOSTICS (auto-restart disabled)'
systemctl show "$unit" -p ActiveState -p Result -p ExecMainStatus
{
    journalctl -u "$unit" --since "$since" --no-pager -o cat -n 25
    runuser -u frontier-game -- tail -15 engine-57.log 2>/dev/null || true
    journalctl -k --since "$since" --no-pager -o cat | grep -Ei 'FrontierServer|out of memory|oom-kill' | tail -4 || true
} | sed -E '/pass(word)?|парол/I d;s/[[:xdigit:]]{32,}/[redacted]/g'
exit 1
