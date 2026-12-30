#!/bin/bash
# EN: install.sh: install snapd-daily-cleaner on a machine, as root (from a copy of this repo on that machine).
#   From your workstation to other machines: ./deploy.sh <ssh-host>… install|check|status|log|run|uninstall
#
#     install    install the script, the service and the timer, enable the timer (the first cleanup is 15 min after
#                power-on or at once if you call "run")
#     check      only show what would be removed, change nothing
#     run        clean now, regardless of the schedule
#     status     timer state, the last cleanup and the end of the log
#     log        the last 60 lines of /var/log/snapd-daily-cleaner.log
#     uninstall  disable the timer and remove the files; the log and the mark of the last cleanup stay
# RU: install.sh: установка snapd-daily-cleaner на машине, от root (из копии этого репо на машине).
#   С рабочей машины на другие: ./deploy.sh <ssh-хост>… install|check|status|log|run|uninstall
#
#     install    положить скрипт, службу и таймер, включить таймер (первая чистка через 15 мин после включения
#                или сразу же, если вызвать «run»)
#     check      только показать, что будет удалено, ничего не менять
#     run        почистить сейчас, не глядя на срок
#     status     состояние таймера, последняя чистка и конец журнала
#     log        последние 60 строк /var/log/snapd-daily-cleaner.log
#     uninstall  выключить таймер и удалить файлы; журнал и отметка о последней чистке остаются
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
BIN=/usr/local/sbin/snapd-daily-cleaner
UNITS=/etc/systemd/system

die() { echo "ошибка: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || die "нужен root"

case ${1:-} in
install)
  for c in systemctl awk stat tee flock mktemp; do command -v "$c" >/dev/null || die "нет программы $c"; done
  command -v snap >/dev/null || echo "ВНИМАНИЕ: snap не установлен — таймер будет ставиться, но служба ничего не делает (ConditionPathIsDirectory)"
  install -m 755 "$HERE/snapd-daily-cleaner" "$BIN"
  install -m 644 "$HERE/snapd-daily-cleaner.service" "$HERE/snapd-daily-cleaner.timer" "$UNITS/"
  install -d -m 755 /var/lib/snapd-daily-cleaner
  systemctl daemon-reload
  # EN: --now: the timer counts OnUnitActiveSec from the service start; before the first start OnBootSec applies
  #   (if the machine has been up for more than 15 min, systemd starts it right after the timer is enabled)
  # RU: --now: таймер считает OnUnitActiveSec от запуска службы; до первого запуска сработает OnBootSec
  #   (если машина уже работает дольше 15 мин, systemd запустит его сразу после включения таймера)
  systemctl enable --now snapd-daily-cleaner.timer
  echo "установлено: $BIN, $UNITS/snapd-daily-cleaner.{service,timer}; таймер включён"
  "$BIN" check
  ;;
check) "$BIN" check ;;
run) "$BIN" run ;;
status) "$BIN" status ;;
log) tail -n 60 /var/log/snapd-daily-cleaner.log 2>/dev/null || echo "журнала ещё нет" ;;
uninstall)
  systemctl disable --now snapd-daily-cleaner.timer 2>/dev/null || true
  systemctl stop snapd-daily-cleaner.service 2>/dev/null || true
  rm -f "$BIN" "$UNITS/snapd-daily-cleaner.service" "$UNITS/snapd-daily-cleaner.timer"
  systemctl daemon-reload
  systemctl reset-failed snapd-daily-cleaner.service 2>/dev/null || true
  echo "удалено; журнал /var/log/snapd-daily-cleaner.log и /var/lib/snapd-daily-cleaner оставлены"
  ;;
*)
  case ${LC_ALL:-${LC_MESSAGES:-${LANG:-}}} in ru*) l=RU ;; *) l=EN ;; esac
  awk -v l="$l:" 'NR > 1 && !/^#/ {exit} /^# (EN|RU): / {on = $2 == l; sub(/(EN|RU): /, "")} on {sub(/^# ?/, ""); print}' "$0"
  exit 2
  ;;
esac
