#!/bin/bash
# deploy.sh — с рабочей машины: скопировать репо на машины в /root/snapd-daily-cleaner и выполнить там install.sh <команда>.
#   ./deploy.sh <ssh-хост>… <install|check|run|status|log|uninstall>
#   пример: ./deploy.sh root@pc1 root@pc2 install
# ssh-хосты — как для ssh (root@адрес или алиас из ~/.ssh/config), вход — root по ключу (BatchMode).
# На своей машине — без ssh: sudo ./install.sh <команда> (из этой папки).
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
[ $# -ge 2 ] || { sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 2; }
CMD=${*: -1}; HOSTS=("${@:1:$#-1}")
case $CMD in install|check|run|status|log|uninstall) ;; *) echo "неизвестная команда: $CMD" >&2; exit 2 ;; esac

# uninstall убирает и копию репо в /root (install и прочие её оставляют — оттуда запускается install.sh)
POST=; [ "$CMD" = uninstall ] && POST='; rm -rf /root/snapd-daily-cleaner'

rc=0
for h in "${HOSTS[@]}"; do
  echo "##### $h: $CMD"
  # только рабочие файлы, без .git и тестов
  if tar -C "$HERE" -cf - snapd-daily-cleaner snapd-daily-cleaner.service snapd-daily-cleaner.timer install.sh |
     ssh -o BatchMode=yes -o ConnectTimeout=10 -- "$h" \
       "set -e; rm -rf /root/snapd-daily-cleaner; install -d -m 700 /root/snapd-daily-cleaner; tar -C /root/snapd-daily-cleaner -xf - --no-same-owner; bash /root/snapd-daily-cleaner/install.sh $CMD$POST"; then
    :
  else
    echo "!!! $h: ошибка (код $?)"; rc=1
  fi
done
exit $rc
