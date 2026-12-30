#!/bin/bash
# EN: deploy.sh: from your workstation, copy the repo to /root/snapd-daily-cleaner on machines, run install.sh <command>.
#     ./deploy.sh <ssh-host>… <install|check|run|status|log|uninstall>
#     example: ./deploy.sh root@pc1 root@pc2 install
#   ssh hosts are the same as for ssh (root@address or an alias from ~/.ssh/config), login is root by key (BatchMode).
#   On your own machine, without ssh: sudo ./install.sh <command> (from this folder).
# RU: deploy.sh: с рабочей машины скопировать репо на машины в /root/snapd-daily-cleaner, запустить install.sh <команда>.
#     ./deploy.sh <ssh-хост>… <install|check|run|status|log|uninstall>
#     пример: ./deploy.sh root@pc1 root@pc2 install
#   ssh-хосты: как для ssh (root@адрес или алиас из ~/.ssh/config), вход root по ключу (BatchMode).
#   На своей машине, без ssh: sudo ./install.sh <команда> (из этой папки).
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
[ $# -ge 2 ] || {
  case ${LC_ALL:-${LC_MESSAGES:-${LANG:-}}} in ru*) l=RU ;; *) l=EN ;; esac
  awk -v l="$l:" 'NR > 1 && !/^#/ {exit} /^# (EN|RU): / {on = $2 == l; sub(/(EN|RU): /, "")} on {sub(/^# ?/, ""); print}' "$0"
  exit 2
}
CMD=${*: -1}; HOSTS=("${@:1:$#-1}")
case $CMD in install|check|run|status|log|uninstall) ;; *) echo "неизвестная команда: $CMD" >&2; exit 2 ;; esac

# EN: uninstall also removes the repo copy in /root (install and the rest keep it: install.sh runs from there)
# RU: uninstall убирает и копию репо в /root (install и прочие её оставляют: оттуда запускается install.sh)
POST=; [ "$CMD" = uninstall ] && POST='; rm -rf /root/snapd-daily-cleaner'

rc=0
for h in "${HOSTS[@]}"; do
  echo "##### $h: $CMD"
  # EN: only the working files, without .git and tests
  # RU: только рабочие файлы, без .git и тестов
  if tar -C "$HERE" -cf - snapd-daily-cleaner snapd-daily-cleaner.service snapd-daily-cleaner.timer install.sh |
     ssh -o BatchMode=yes -o ConnectTimeout=10 -- "$h" \
       "set -e; rm -rf /root/snapd-daily-cleaner; install -d -m 700 /root/snapd-daily-cleaner; tar -C /root/snapd-daily-cleaner -xf - --no-same-owner; bash /root/snapd-daily-cleaner/install.sh $CMD$POST"; then
    :
  else
    echo "!!! $h: ошибка (код $?)"; rc=1
  fi
done
exit $rc
