#!/usr/bin/env bash
# First-time setup for an unpacked Build 57 Linux server, Ubuntu 24.04.
set -euo pipefail
die() { echo "$*" >&2; exit 1; }
[[ $EUID == 0 ]] || die 'Запустите через sudo bash.'
dir=/opt/frontier/server
unit=/etc/systemd/system/frontier.service
cd "$dir" || die "Нет каталога $dir"
if systemctl cat frontier.service >/dev/null 2>&1; then
    echo 'Служба уже есть. Настройки не изменены.'
    systemctl status frontier.service --no-pager || true
    exit 0
fi
for path in server.cfg server_state.json saves server.cmd "$unit"; do
    [[ ! -e $path && ! -L $path ]] || die "Обнаружен $path. Остановка без перезаписи прежней установки."
done
for file in FrontierServer.x86_64 FrontierServer.pck balance.frontier.json server.defaults.cfg; do
    [[ -s $file && -f $file && ! -L $file ]] || die "Проверьте файл $dir/$file"
done
[[ $(uname -m) == x86_64 ]] || die 'Нужен Linux x86-64.'
[[ -z $(ss -H -lntu 'sport = :24680') ]] || die 'Порт 24680 занят. Проверьте уже запущенный сервер.'
grep -Eq '^port[[:space:]]*=[[:space:]]*24680[[:space:]]*$' server.defaults.cfg || die 'В редакторе указан другой порт. Проверьте server.defaults.cfg.'
command -v openssl >/dev/null
if ! id frontier-game >/dev/null 2>&1; then
    useradd --system --user-group --home-dir "$dir" --no-create-home --shell /usr/sbin/nologin frontier-game
fi
[[ $(id -u frontier-game) != 0 && $(getent passwd frontier-game | cut -d: -f6) == "$dir" ]] || die 'Конфликт пользователя frontier-game'
if ! runuser -u frontier-game -- test -x /opt/frontier; then
    chgrp frontier-game /opt/frontier
    chmod g+x /opt/frontier
fi
chmod 755 FrontierServer.x86_64
chmod 644 FrontierServer.pck balance.frontier.json
umask 077
secret=$(openssl rand -hex 16)
set -C
cat >server.cfg <<EOF
[server]
port=24680
admin_password="$secret"
world="wait"
max_players=8
public=false
lobby=false
autosave_min=1.0
backup_min=10.0
backup_keep=48
pause_empty=true
EOF
cat >"$unit" <<'UNIT'
[Unit]
Description=Frontier Corp dedicated server
After=network-online.target
Wants=network-online.target

[Service]
User=frontier-game
WorkingDirectory=/opt/frontier/server
Environment=HOME=/opt/frontier/server
ExecStart=/opt/frontier/server/FrontierServer.x86_64 --headless -- --as-game --server --restart_loop
ExecStop=/bin/sh -c 'echo stop >server.cmd; while kill -0 "$MAINPID" 2>/dev/null; do sleep 1; done'
Restart=on-failure
RestartSec=5
TimeoutStopSec=90
UMask=0077
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=/opt/frontier/server

[Install]
WantedBy=multi-user.target
UNIT
chmod 644 "$unit"
chown frontier-game:frontier-game server.cfg .
runuser -u frontier-game -- test -x "$dir/FrontierServer.x86_64" || die "Проверьте права прохода через /opt/frontier"
systemctl daemon-reload
systemctl enable --now frontier.service
echo "Пароль управления (сохраните, не отправляйте в чат): $secret"
echo 'Ожидание запуска...'
for i in {1..90}; do
    if ss -Hltn "sport = :24680" | grep -q . && systemctl is-active --quiet frontier.service; then
        echo 'Сервер готов. Создайте мир в игре через «Управление сервером».'
        exit 0
    fi
    sleep 1
done
journalctl -u frontier.service -n 12 --no-pager
exit 1
