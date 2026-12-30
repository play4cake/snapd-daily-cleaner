#!/bin/bash
# shellcheck disable=SC2015  # "… && ok || bad": ok always succeeds · ok всегда успешна, это не if-then-else
# EN: tests/run-tests.sh: tests of snapd-daily-cleaner with a fake snap (the real snapd is not touched).
#   Run as root (stubs, the real snapd and Telegram are not touched); the temporary folder is SNAPD_CLEANER_TEST_TMP:
#     SNAPD_CLEANER_TEST_TMP=/var/tmp bash tests/run-tests.sh
#   or without sudo, root only in its own namespace (uid 65534 for test 22 comes from /etc/subuid):
#     SNAPD_CLEANER_TEST_TMP=/var/tmp unshare --map-root-user --map-auto bash tests/run-tests.sh
# RU: tests/run-tests.sh: проверка snapd-daily-cleaner на заглушке snap (настоящий snapd не трогается).
#   Запуск от root (заглушки, настоящий snapd и Telegram не трогаются); временная папка SNAPD_CLEANER_TEST_TMP:
#     SNAPD_CLEANER_TEST_TMP=/var/tmp bash tests/run-tests.sh
#   или без sudo, root только в своём пространстве имён (uid 65534 для теста 22 из /etc/subuid):
#     SNAPD_CLEANER_TEST_TMP=/var/tmp unshare --map-root-user --map-auto bash tests/run-tests.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
# EN: if mktemp fails, T is empty and the stubs would go to /bin/snap and /bin/curl (tests run as root): exit at once
# RU: mktemp не удался → T пустой → заглушки легли бы в /bin/snap и /bin/curl (тесты от root): сразу выход
T=$(mktemp -d "${SNAPD_CLEANER_TEST_TMP:-${TMPDIR:-/tmp}}/sdc.XXXXXX") || { echo "mktemp не удался" >&2; exit 1; }
[ -n "$T" ] && [ -d "$T" ] || { echo "нет временной папки" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { echo "  ок: $1"; pass=$((pass + 1)); }
bad() { echo "  НЕ ОК: $1"; fail=$((fail + 1)); }

# EN: snap stub: list/changes from files, remove records the call and fails for names from $T/stub/fail
# RU: заглушка snap: list/changes из файлов, remove пишет вызов и падает для имён из $T/stub/fail
mkdir -p "$T/bin" "$T/stub" "$T/snaps"
cat > "$T/bin/snap" <<'EOF'
#!/bin/bash
S=$STUB
case $1 in
list)
  if [ -f "$S/list-fail" ]; then echo "error: cannot communicate with server: connection refused" >&2; exit 1; fi
  cat "$S/list" ;;
# EN: flags are not parsed: the real snap fails on --color (test 18 checks it by the calls)
# RU: флаги не разбираем: настоящий snap на --color падает (проверяется тестом 18 по вызовам)
changes)
  echo "changes $*" >> "$S/changes-calls"
  if [ -f "$S/changes-fail" ]; then echo "error: cannot communicate with server: connection refused" >&2; exit 1; fi
  if [ -f "$S/changes" ]; then cat "$S/changes"; else echo "no changes found" >&2; exit 1; fi ;;
remove)
  echo "remove $2 $3" >> "$S/calls"
  if grep -qx "$2" "$S/fail" 2>/dev/null; then echo "error: cannot remove \"$2\": boom" >&2; exit 1; fi
  if grep -qx "$2" "$S/busy" 2>/dev/null; then echo "error: snap \"$2\" has \"refresh-snap\" change in progress" >&2; exit 1; fi
  rev=${3#--revision=}; rm -f "$SNAPS/${2}_${rev}.snap"
  # EN: remove the revision line from the list
  # RU: убрать строку ревизии из списка
  awk -v n="$2" -v r="$rev" '!($1 == n && $3 == r)' "$S/list" > "$S/list.new" && mv "$S/list.new" "$S/list"
  ;;
esac
EOF
chmod +x "$T/bin/snap"
# EN: curl stub: arguments and config (stdin, it has the URL with the token) go to files, the reply is 200
#   (or $STUB/curl-code); $STUB/curl-body is the Bot API reply body: printed before the code with a newline,
#   as with -w '\n%{http_code}'
# RU: заглушка curl: аргументы и конфиг (stdin, там URL с токеном) в файлы, ответ 200
#   (или $STUB/curl-code); $STUB/curl-body: тело ответа Bot API, печатается до кода через перевод строки,
#   как у -w '\n%{http_code}'
cat > "$T/bin/curl" <<'EOF'
#!/bin/bash
{ printf '%s\n' "$@"; echo "----"; } >> "$STUB/curl-args"
cat > "$STUB/curl-cfg"
if [ -f "$STUB/curl-body" ]; then cat "$STUB/curl-body"; printf '\n'; fi
cat "$STUB/curl-code" 2>/dev/null || printf 200
EOF
chmod +x "$T/bin/curl"
export STUB=$T/stub SNAPS=$T/snaps
export SNAPD_CLEANER_SNAP=$T/bin/snap SNAPD_CLEANER_STATE=$T/state SNAPD_CLEANER_LOG=$T/log SNAPD_CLEANER_SNAPS_DIR=$T/snaps
# EN: Telegram in tests is only a stub: the real /etc/container-notify.env of the machine is never read
# RU: Telegram в тестах только заглушка: настоящий /etc/container-notify.env на машине не читается никогда
export SNAPD_CLEANER_CURL=$T/bin/curl SNAPD_CLEANER_NOTIFY_ENV=$T/none SNAPD_CLEANER_TG_RETRY_S=0 SNAPD_CLEANER_QUEUE_GAP_S=0
# EN: 1.4.0: the real gateway client (tv-send) of the test machine is never called, only the stub in test 30
# RU: 1.4.0: настоящий клиент шлюза (tv-send) на машине с тестами не вызывается никогда, только заглушка в тесте 30
export SNAPD_CLEANER_TV_SEND=$T/none SNAPD_CLEANER_TV_CONF=$T/none
C=$HERE/snapd-daily-cleaner
# EN: 1.5.0: the version comes from the script itself, so tests are not edited for every release
# RU: 1.5.0: версия из самого скрипта, тесты не правятся при каждом выпуске
V=$(sed -n 's/^VERSION="\([0-9.]*\)".*/\1/p' "$C")
SIG="<i>snapd-daily-cleaner $V · test-pc</i>"           # direct path footer (1.5.0) · подпись прямого пути (1.5.0)
reset() {
  rm -rf "$T/state" "$T/log" "$STUB"/{calls,fail,busy,changes,changes-fail,changes-calls,list-fail,curl-args,curl-cfg,curl-code,curl-body} "$T/pwned" "$T/snaps"/* "$T/notify.env"
  cat > "$STUB/list" <<'EOF'
Name              Version  Rev   Tracking       Publisher   Notes
core22            2024     2045  latest/stable  canonical✓  base
firefox           146.0    7600  latest/stable  mozilla✓    -
firefox           145.0    7500  latest/stable  mozilla✓    disabled
code              1.107    210   latest/stable  vscode✓     classic
code              1.106    205   latest/stable  vscode✓     disabled,classic
EOF
  head -c 3145728 /dev/zero > "$T/snaps/firefox_7500.snap"   # 3 MB · 3 МБ
  head -c 1048577 /dev/zero > "$T/snaps/code_205.snap"       # a bit over 1 MB → 2 MB · чуть больше 1 МБ → 2 МБ
}

echo "1) check: показывает 2 ревизии и ~5 МБ, ничего не удаляет"
reset; out=$("$C" check)
grep -q 'старых ревизий: 2, освободится ~5 МБ' <<<"$out" && ok "подсчёт" || bad "подсчёт: $out"
[ ! -f "$STUB/calls" ] && ok "remove не вызывался" || bad "check вызвал remove"
"$C" check >/dev/null; rc=$?; [ $rc = 0 ] && ok "check — код 0, когда snapd не занят" || bad "check код $rc"

echo "2) run: удаляет обе (в т.ч. disabled,classic), ставит отметку, пишет журнал"
reset; "$C" run >/dev/null; rc=$?
[ $rc = 0 ] && ok "код 0" || bad "код $rc"
[ "$(wc -l < "$STUB/calls")" = 2 ] && ok "2 вызова remove" || bad "вызовы: $(cat "$STUB/calls")"
grep -q 'remove code --revision=205' "$STUB/calls" && ok "disabled,classic распознан" || bad "disabled,classic пропущен"
grep -q 'remove firefox --revision=7600' "$STUB/calls" && bad "удалил ТЕКУЩУЮ ревизию" || ok "текущая ревизия не тронута"
[ -f "$T/state/last-ok" ] && ok "отметка last-ok" || bad "нет отметки"
grep -q 'итог: удалено 2, освобождено ~5 МБ; следующая чистка — не раньше чем через 72 ч (' "$T/log" && ok "итог в журнале со сроком" || bad "журнал: $(cat "$T/log")"
head -n 1 "$T/log" | grep -q "^snapd-daily-cleaner $V: run — чистка сейчас" && ok "первая строка журнала — версия и режим" || bad "первая строка: $(head -n 1 "$T/log")"

echo "3) auto со свежей отметкой — без вызовов и без строки в файле журнала; одна строка с версией и сроком (1.5.0)"
reset; mkdir -p "$T/state"; touch "$T/state/last-ok"; out=$("$C" auto); rc=$?
[ $rc = 0 ] && [ ! -f "$STUB/calls" ] && [ ! -f "$T/log" ] && ok "тихий выход" || bad "rc=$rc out=$out"
[ "$(wc -l <<<"$out")" = 1 ] && grep -q "^snapd-daily-cleaner $V: auto — .*срок не подошёл: последняя чистка .*, следующая не раньше " <<<"$out" && ok "строка в журнал systemd: версия, режим, срок" || bad "out=$out"

echo "4) auto с отметкой старше 72 ч — чистит"
reset; mkdir -p "$T/state"; touch -d '-73 hours' "$T/state/last-ok"; "$C" auto >/dev/null; rc=$?
[ $rc = 0 ] && [ "$(wc -l < "$STUB/calls" 2>/dev/null)" = 2 ] && ok "почистил" || bad "rc=$rc"
[ "$(( $(date +%s) - $(stat -c %Y "$T/state/last-ok") ))" -lt 60 ] && ok "отметка обновлена" || bad "отметка старая"

echo "5) auto, отметки нет, snapd занят (Doing) — откладывает, код 0, отметки нет"
reset; printf 'ID   Status  Spawn  Ready  Summary\n12   Doing   today  -      Auto-refresh snap "firefox"\n' > "$STUB/changes"
out=$("$C" auto); rc=$?
[ $rc = 0 ] && ok "код 0" || bad "код $rc"
grep -q 'отложено' <<<"$out" && ok "отложено" || bad "out=$out"
[ ! -f "$STUB/calls" ] && [ ! -f "$T/state/last-ok" ] && ok "ничего не удалено, отметки нет" || bad "удалял или поставил отметку"

echo "6) одна ревизия не удаляется — код 1 (служба упадёт, видно в Beszel), отметки нет, вторая удалена"
reset; echo firefox > "$STUB/fail"; out=$("$C" run); rc=$?
[ $rc = 1 ] && ok "код 1" || bad "код $rc"
grep -q '!!! не удалилась: firefox' <<<"$out" && ok "ошибка видна" || bad "out=$out"
grep -q 'удалена: code ревизия 205' <<<"$out" && ok "вторая удалена" || bad "вторая не удалена"
[ ! -f "$T/state/last-ok" ] && ok "отметки нет — повтор через 6 ч" || bad "отметка при ошибке"

echo "7) remove упал из-за «change in progress» — отложено, код 0, отметки нет"
reset; echo firefox > "$STUB/busy"; out=$("$C" run); rc=$?
[ $rc = 0 ] && grep -q 'отложено: firefox' <<<"$out" && [ ! -f "$T/state/last-ok" ] && ok "отложено" || bad "rc=$rc out=$out"

echo "8) старых ревизий нет — «нет», код 0, отметка ставится"
reset; awk '$NF !~ /disabled/' "$STUB/list" > "$STUB/l2" && mv "$STUB/l2" "$STUB/list"; out=$("$C" run); rc=$?
[ $rc = 0 ] && grep -q 'старых ревизий нет' <<<"$out" && [ -f "$T/state/last-ok" ] && ok "нет ревизий" || bad "rc=$rc out=$out"

echo "9) snap не установлен — код 0"
reset; out=$(SNAPD_CLEANER_SNAP=/nonexistent/snap "$C" run); rc=$?
[ $rc = 0 ] && grep -q 'snap не установлен' <<<"$out" && ok "без snap" || bad "rc=$rc out=$out"

echo "10) журнал обрезается до 500 строк, если стал больше 800"
reset; seq 1 900 > "$T/log"; "$C" run >/dev/null
n=$(wc -l < "$T/log"); [ "$n" -gt 500 ] && [ "$n" -lt 520 ] && ok "обрезан ($n строк)" || bad "строк: $n"

tg_env() {   # test bot file (like /etc/container-notify.env) · тестовый файл бота (как /etc/container-notify.env)
  printf 'TG_BOT_TOKEN=123456:TESTTOKENxyz\nTG_CHAT_ID=-100777\nHOST_LABEL=test-pc\n' > "$T/notify.env"
  # EN: like the real file; without chmod a folder with ACL other::rwx would give 666
  # RU: как настоящий файл; без chmod папка с ACL other::rwx дала бы 666
  chmod 600 "$T/notify.env"
  export SNAPD_CLEANER_NOTIFY_ENV=$T/notify.env
}

echo "12) удалено — одно тихое сообщение: заголовок, итог, имена, подпись ПК; токен не в аргументах curl"
reset; tg_env; "$C" run >/dev/null; rc=$?
[ $rc = 0 ] && [ "$(grep -c '^----$' "$STUB/curl-args" 2>/dev/null)" = 1 ] && ok "одно сообщение" || bad "rc=$rc вызовов: $(grep -c '^----$' "$STUB/curl-args" 2>/dev/null)"
a=$(cat "$STUB/curl-args" 2>/dev/null)
grep -qx 'text=🧹 snap · освобождено 5 МБ' <<<"$a" && ok "заголовок с итогом (1.6.0)" || bad "заголовок: $a"
grep -qx '💾 [^ ]*  [0-9,]* [МГТ]Б → [0-9,]* [МГТ]Б свободно · занято [0-9]* %' <<<"$a" && ok "диск: свободно до → после, занято %" || bad "диск: $a"
grep -qxF "🗑 из $T/snaps/:" <<<"$a" && ok "папка ревизий — полный путь" || bad "папка: $a"
grep -qxF ' • firefox_7500.snap — 3 МБ (ревизия 7500)' <<<"$a" && grep -qxF ' • code_205.snap — 2 МБ (ревизия 205)' <<<"$a" && ok "файлы, размер и ревизия" || bad "файлы: $a"
grep -q '^⏭ следующая чистка — не раньше чем через 72 ч ([0-9][0-9]\.[0-9][0-9] [0-9][0-9]:[0-9][0-9])$' <<<"$a" && ok "когда следующая" || bad "следующая: $a"
grep -B1 -xF "$SIG" <<<"$a" | head -n 1 | grep -qx '' && ok "подпись «имя версия · ПК» через пустую строку" || bad "подпись: $a"
grep -q 'disable_notification=true' <<<"$a" && ok "без звука" || bad "со звуком"
grep -q 'chat_id=-100777' <<<"$a" && ok "чат" || bad "чат"
grep -q 'TESTTOKEN' <<<"$a" && bad "токен в аргументах curl" || ok "токен не в аргументах"
grep -q 'bot123456:TESTTOKENxyz/sendMessage' "$STUB/curl-cfg" && ok "токен — через -K" || bad "конфиг curl"
grep -q 'Telegram: отправлено' "$T/log" && ok "в журнале «отправлено»" || bad "журнал"

echo "13) ошибка удаления — сообщение со звуком и «не удалилось»"
reset; tg_env; echo firefox > "$STUB/fail"; "$C" run >/dev/null
a=$(cat "$STUB/curl-args" 2>/dev/null)
grep -qx 'text=⚠️ snap · удалено 1 из 2 · освобождено 2 МБ' <<<"$a" && grep -q 'disable_notification=false' <<<"$a" && ok "громкое с ошибкой, сколько из скольких" || bad "$a"
grep -qxF ' • code_205.snap — 2 МБ (ревизия 205)' <<<"$a" && ok "удалённая — в списке" || bad "$a"
grep -qxF '❌ не удалилась: firefox_7500.snap (ревизия 7500) — cannot remove "firefox": boom' <<<"$a" && ok "что и почему" || bad "почему: $a"
grep -qx '🔁 повтор — при следующем запуске таймера (в течение 6 ч); журнал: sudo snapd-daily-cleaner status' <<<"$a" && ok "когда повтор и что смотреть" || bad "повтор: $a"

echo "14) нечего удалять / snapd занят — без сообщения"
reset; tg_env; awk '$NF !~ /disabled/' "$STUB/list" > "$STUB/l2" && mv "$STUB/l2" "$STUB/list"; "$C" run >/dev/null
[ ! -f "$STUB/curl-args" ] && ok "нечего — молча" || bad "сообщение при «нечего»"
reset; tg_env; printf 'ID Status Spawn Ready Summary\n1 Doing x - y\n' > "$STUB/changes"; "$C" run >/dev/null
[ ! -f "$STUB/curl-args" ] && ok "занят — молча" || bad "сообщение при «занят»"

echo "15) нет файла бота — код 0, в журнале «итог только в журнале», curl не вызывается"
reset; export SNAPD_CLEANER_NOTIFY_ENV=$T/none; "$C" run >/dev/null; rc=$?
[ $rc = 0 ] && [ ! -f "$STUB/curl-args" ] && grep -q 'итог только в журнале' "$T/log" && ok "без файла" || bad "rc=$rc"

echo "16) Telegram не отвечает — 3 попытки, код службы 0 (чистка удалась)"
reset; tg_env; printf 500 > "$STUB/curl-code"; "$C" run >/dev/null; rc=$?
[ $rc = 0 ] && [ "$(grep -c '^----$' "$STUB/curl-args")" = 3 ] && grep -q 'Telegram: не отправилось' "$T/log" && ok "3 попытки, код 0" || bad "rc=$rc"

echo "17) крупный объём — «1,9 ГБ»"
reset; tg_env; rm -f "$T/snaps"/*; truncate -s 1500M "$T/snaps/firefox_7500.snap"; truncate -s 455M "$T/snaps/code_205.snap"; "$C" run >/dev/null
grep -q 'освобождено 1,9 ГБ' "$STUB/curl-args" && ok "1955 МБ → 1,9 ГБ" || bad "$(grep освобождено "$STUB/curl-args")"

echo "18) snap changes вызывается без --color (у snap changes такого флага нет)"
grep -q -- '--color' "$STUB/changes-calls" && bad "changes с --color" || ok "changes без --color"

echo "19) snapd не отвечает на «snap changes» — отложено, код 0, отметки нет, без сообщения"
reset; tg_env; touch "$STUB/changes-fail"; out=$("$C" run); rc=$?
[ $rc = 0 ] && grep -q 'отложено' <<<"$out" && [ ! -f "$STUB/calls" ] && [ ! -f "$T/state/last-ok" ] && [ ! -f "$STUB/curl-args" ] && ok "занят/не отвечает" || bad "rc=$rc out=$out"

echo "20) snapd не отвечает на «snap list» — код 1, отметки нет (а не «нечего удалять» на 3 дня)"
reset; tg_env; touch "$STUB/list-fail"; out=$("$C" run); rc=$?
[ $rc = 1 ] && grep -q 'snap list не ответил' <<<"$out" && [ ! -f "$T/state/last-ok" ] && ok "сбой snap list" || bad "rc=$rc out=$out"
reset; touch "$STUB/list-fail"; "$C" check >/dev/null 2>&1; rc=$?; [ $rc = 1 ] && ok "check — код 1" || bad "check код $rc"

echo "21) тот же сбой второй раз — второго алерта нет; новый сбой — снова громко"
reset; tg_env; echo firefox > "$STUB/fail"; "$C" run >/dev/null; "$C" run >/dev/null
[ "$(grep -c '^----$' "$STUB/curl-args")" = 1 ] && ok "одно сообщение на два одинаковых сбоя" || bad "сообщений: $(grep -c '^----$' "$STUB/curl-args")"
grep -q 'алерт уже был' "$T/log" && ok "в журнале «алерт уже был»" || bad "журнал"
[ -f "$T/state/failed" ] && ok "файл failed есть" || bad "нет файла failed"
rm -f "$STUB/fail"; "$C" run >/dev/null
[ ! -f "$T/state/failed" ] && ok "после удачи failed убран" || bad "failed остался"

echo "22) файл бота могут менять другие (666) или владелец не root — Telegram пропущен"
reset; tg_env; chmod 666 "$T/notify.env"; "$C" run >/dev/null; rc=$?
[ $rc = 0 ] && [ ! -f "$STUB/curl-args" ] && grep -q 'Telegram пропущен' "$T/log" && ok "666 — пропущен" || bad "rc=$rc"
reset; tg_env
if chown 65534 "$T/notify.env" 2>/dev/null; then "$C" run >/dev/null
else
  # EN: without sudo (unshare) chown is forbidden: Ubuntu (AppArmor) gives no CAP_CHOWN in a user namespace;
  #   a file of the real root looks like 65534 there, which is the same "owner is not root" case
  # RU: без sudo (unshare) chown запрещён: Ubuntu (AppArmor) не даёт CAP_CHOWN в пространстве имён
  #   пользователя; файл настоящего root там виден как 65534, тот же случай «владелец не root»
  SNAPD_CLEANER_NOTIFY_ENV=/etc/hostname "$C" run >/dev/null
fi
[ ! -f "$STUB/curl-args" ] && grep -q 'владелец не root' "$T/log" && ok "не root — пропущен" || bad "отправил при чужом владельце"

echo "23) файл бота не выполняется; HOST_LABEL экранируется; кривой токен — пропуск"
reset; tg_env
# shellcheck disable=SC2016  # $(…) in single quotes on purpose: goes to the file as is · нарочно: в файл как есть
printf 'HOST_LABEL=$(touch %s/pwned)<b>x</b>\n' "$T" >> "$T/notify.env"
"$C" run >/dev/null
[ ! -e "$T/pwned" ] && ok "\$(…) не выполнен" || bad "файл бота выполнился"
grep -q '&lt;b&gt;x&lt;/b&gt;' "$STUB/curl-args" && ok "HOST_LABEL экранирован" || bad "$(grep '🖥' "$STUB/curl-args")"
reset; tg_env; sed -i 's/^TG_BOT_TOKEN=.*/TG_BOT_TOKEN=abc def/' "$T/notify.env"; "$C" run >/dev/null
[ ! -f "$STUB/curl-args" ] && grep -q 'не похож на токен' "$T/log" && ok "кривой токен — пропуск" || bad "кривой токен"
export SNAPD_CLEANER_NOTIFY_ENV=$T/none

echo "24) вторая чистка, пока первая держит блокировку — «уже идёт», код 0, ничего не удалено"
reset; mkdir -p "$T/state"; flock "$T/state/lock" sleep 3 & sleep 0.5
out=$("$C" run); rc=$?; wait
[ $rc = 0 ] && grep -q 'уже идёт' <<<"$out" && [ ! -f "$STUB/calls" ] && ok "блокировка" || bad "rc=$rc out=$out"

echo "25) журнал — символическая ссылка: отказ, в цель не пишет"
reset; echo keep > "$T/target"; ln -s "$T/target" "$T/log"; "$C" run >/dev/null 2>&1; rc=$?
[ $rc = 1 ] && [ "$(cat "$T/target")" = keep ] && ok "ссылка — отказ" || bad "rc=$rc"
rm -f "$T/log" "$T/target"

echo "26) нет связи с Telegram (код 000) — сообщение в очереди, код службы 0"
reset; tg_env; printf 000 > "$STUB/curl-code"; "$C" run >/dev/null; rc=$?
q=$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)
[ $rc = 0 ] && [ "$q" = 1 ] && grep -q 'в очереди (1)' "$T/log" && ok "в очереди" || bad "rc=$rc в очереди: $q"
# EN: the last 3 digits: setgid of the temporary folder (inherited) is not about access for others
# RU: последние 3 цифры: setgid у временной папки (наследуется) не про доступ других
perm=$(stat -c %a "$T/state/tg-queue" 2>/dev/null); [ "${perm: -3}" = 700 ] && ok "папка очереди 700" || bad "права очереди: $perm"
! grep -rq TESTTOKEN "$T/state/tg-queue" && ok "токена в очереди нет" || bad "токен в файле очереди"

echo "27) связь появилась — следующий запуск таймера (чистка ещё не нужна) отправляет задержанное, очередь пуста"
rm -f "$STUB/curl-code" "$STUB/curl-args" "$STUB/calls"; "$C" auto >/dev/null; rc=$?
q=$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)
[ $rc = 0 ] && [ "$q" = 0 ] && [ "$(grep -c '^----$' "$STUB/curl-args")" = 1 ] && ok "отправлено одно" || bad "rc=$rc осталось $q"
grep -q 'задержано: не было связи' "$STUB/curl-args" && grep -q 'test-pc' "$STUB/curl-args" && ok "пометка «задержано» и подпись" || bad "текст: $(grep -c задержано "$STUB/curl-args")"
grep -q 'очередь: задержанное сообщение отправлено' "$T/log" && ok "в журнале" || bad "журнал"
[ ! -f "$STUB/calls" ] && ok "чистка не запускалась (срок не подошёл)" || bad "чистка запускалась"

echo "28) Telegram отверг сообщение (400) — не в очередь, 1 попытка"
reset; tg_env; printf 400 > "$STUB/curl-code"; "$C" run >/dev/null
q=$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)
[ "$q" = 0 ] && [ "$(grep -c '^----$' "$STUB/curl-args")" = 1 ] && grep -q 'отверг' "$T/log" && ok "400 — пропущено" || bad "в очереди $q"
reset; tg_env; printf 429 > "$STUB/curl-code"; "$C" run >/dev/null
[ "$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)" = 1 ] && ok "429 — в очередь" || bad "429"

echo "28a) бот сломан (401 — токен отозван/опечатка): сообщение ждёт, очередь не стирается; громкое остаётся громким"
reset; tg_env; echo firefox > "$STUB/fail"; printf 401 > "$STUB/curl-code"; "$C" run >/dev/null
q=$(find "$T/state/tg-queue" -type f -name '*-1' 2>/dev/null | wc -l)
[ "$q" = 1 ] && [ "$(grep -c '^----$' "$STUB/curl-args")" = 1 ] && grep -q 'не принимает бота' "$T/log" && ok "401 — в очередь (громкое), без 3 попыток" || bad "громких в очереди: $q"
# EN: the "cleanup was done" mark: the next timer runs only work through the queue
# RU: отметка «чистка была»: следующие запуски таймера только разбирают очередь
# EN: still 401
# RU: всё ещё 401
rm -f "$STUB/curl-args" "$STUB/calls" "$STUB/fail"; touch "$T/state/last-ok"; "$C" auto >/dev/null
[ "$(find "$T/state/tg-queue" -type f | wc -l)" = 1 ] && grep -q 'очередь: Telegram не принимает бота' "$T/log" && ok "401 при разборе — очередь цела" || bad "очередь стёрта"
rm -f "$STUB/curl-code" "$STUB/curl-args"; "$C" auto >/dev/null             # the bot is fixed · бота починили
[ "$(find "$T/state/tg-queue" -type f | wc -l)" = 0 ] && grep -q 'disable_notification=false' "$STUB/curl-args" && ok "отправлено громко" || bad "громкость: $(grep disable_notification "$STUB/curl-args")"
reset; mkdir -p "$T/state/tg-queue"; chmod 700 "$T/state/tg-queue"; printf x > "$T/state/tg-queue/1000-1-0"; "$C" auto >/dev/null
grep -q 'Telegram не настроен' "$T/log" && [ -f "$T/state/tg-queue/1000-1-0" ] && ok "нет файла бота — очередь ждёт, строка в журнале" || bad "без файла бота"

echo "28b) 400 про чат/тему (опечатка в TG_CHAT_ID) — бот сломан: в очередь, 1 попытка; 400 про текст — пропуск (1.3.1)"
reset; tg_env; printf 400 > "$STUB/curl-code"
printf '{"ok":false,"error_code":400,"description":"Bad Request: chat not found"}' > "$STUB/curl-body"; "$C" run >/dev/null
q=$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)
[ "$q" = 1 ] && [ "$(grep -c '^----$' "$STUB/curl-args")" = 1 ] && grep -q 'не принимает бота (HTTP 400 Bad Request: chat not found' "$T/log" && ok "chat not found — в очередь" || bad "chat not found: в очереди $q, $(tail -n 2 "$T/log")"
rm -f "$STUB/curl-args"; touch "$T/state/last-ok"; "$C" auto >/dev/null  # still chat not found · всё ещё chat not found
[ "$(find "$T/state/tg-queue" -type f | wc -l)" = 1 ] && grep -q 'очередь: Telegram не принимает бота' "$T/log" && ok "chat not found при разборе — очередь цела" || bad "очередь стёрта"
for d in 'Bad Request: message thread not found' 'Bad Request: group chat was upgraded to a supergroup chat' 'Bad Request: not enough rights to send text messages to the chat'; do
  reset; tg_env; printf 400 > "$STUB/curl-code"; printf '{"ok":false,"error_code":400,"description":"%s"}' "$d" > "$STUB/curl-body"; "$C" run >/dev/null
  [ "$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)" = 1 ] && ok "в очередь: $d" || bad "не в очереди: $d"
done
reset; tg_env; printf 400 > "$STUB/curl-code"
printf '{"ok":false,"error_code":400,"description":"Bad Request: can'"'"'t parse entities: unexpected end tag"}' > "$STUB/curl-body"; "$C" run >/dev/null
[ "$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)" = 0 ] && grep -q 'отверг сообщение (HTTP 400 Bad Request: can' "$T/log" && ok "400 про текст — пропущено" || bad "400 про текст: $(tail -n 2 "$T/log")"
# EN: the description goes to the log without markup and substitutions, anything like a token is masked
# RU: пояснение в журнал без разметки и подстановок, похожее на токен замазано
reset; tg_env; printf 404 > "$STUB/curl-code"
# shellcheck disable=SC2016  # "$(" is reply text, no expansion wanted · «$(» тут текст ответа, без подстановки
printf '{"ok":false,"description":"Not Found: /bot123456:AAEabcdefghijklmnopqrstuvwxyz/x $(touch PWN) <b>"}' > "$STUB/curl-body"; "$C" run >/dev/null
grep -q '<токен>' "$T/log" && ! grep -q 'AAEabcdefghij' "$T/log" && ok "токен в пояснении замазан" || bad "токен: $(grep -c AAEabc "$T/log")"
# shellcheck disable=SC2016  # "$(" is reply text, no expansion wanted · «$(» тут текст ответа, без подстановки
! grep -q '<b>\|\$(' "$T/log" && [ ! -e PWN ] && ok "разметка и \$( из ответа в журнал не попали" || bad "мусор в журнале"
grep -qxF -- '\n%{http_code}' "$STUB/curl-args" && ok "curl: тело + код через -w" || bad "формат -w"

echo "29) очередь: не больше 20, чужие файлы не трогаются; без связи — стоп на первом"
reset; tg_env; mkdir -p "$T/state/tg-queue"; chmod 700 "$T/state/tg-queue"
for i in $(seq 1 25); do printf 'старое %s' "$i" > "$T/state/tg-queue/$((1000 + i))-1-0"; done
echo evil > "$T/state/tg-queue/evil"; echo half > "$T/state/tg-queue/999-1-0.tmp"; ln -s /etc/hostname "$T/state/tg-queue/998-1-0"
printf 000 > "$STUB/curl-code"; "$C" run >/dev/null
q=$(find "$T/state/tg-queue" -type f -name '*-*-[01]' | wc -l)
old6=0; for i in 1 2 3 4 5 6; do [ -e "$T/state/tg-queue/$((1000 + i))-1-0" ] && old6=$((old6 + 1)); done
[ "$q" = 20 ] && [ "$old6" = 0 ] && [ -f "$T/state/tg-queue/1007-1-0" ] && ok "20: шесть самых старых выпали" || bad "в очереди $q, старых осталось $old6"
[ -f "$T/state/tg-queue/evil" ] && [ -f "$T/state/tg-queue/999-1-0.tmp" ] && [ -L "$T/state/tg-queue/998-1-0" ] && ok "чужие файлы, .tmp и ссылка не тронуты" || bad "чужие файлы"
new=$(find "$T/state/tg-queue" -type f -regextype posix-extended -regex '.*/[0-9]{9,}-[0-9]+-[01]' | wc -l)
[ "$new" = 1 ] && ok "новое сообщение в очереди" || bad "нового: $new"
# EN: with no connection the queue run makes one attempt, then stops (25 messages do not wait 20 s each)
# RU: при «нет связи» разбор очереди: одна попытка, дальше стоп (25 сообщений не ждут по 20 с каждое)
grep -q 'связи с Telegram всё ещё нет' "$T/log" && ok "стоп на первом" || bad "журнал"
[ "$(grep -c '^----$' "$STUB/curl-args")" = 4 ] && ok "1 попытка очереди + 3 нового" || bad "вызовов curl: $(grep -c '^----$' "$STUB/curl-args")"
out=$("$C" status); grep -q 'в очереди Telegram (не было связи): 20' <<<"$out" && ok "status показывает очередь" || bad "status: $out"

echo "30) шлюз telegram-visord (1.4.0): есть tv-send и ключ — через шлюз; отказ — напрямую; нет ключа — шлюз не зовём"
cat > "$T/bin/tv-send" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" > "$STUB/tv-args"; echo "$TV_CONF" > "$STUB/tv-conf"; cat > "$STUB/tv-stdin"
exit "$(cat "$STUB/tv-code" 2>/dev/null || echo 0)"
EOF
chmod +x "$T/bin/tv-send"
tvreset() { reset; tg_env; rm -f "$STUB"/tv-args "$STUB"/tv-conf "$STUB"/tv-stdin "$STUB"/tv-code; echo TV_TOKEN=x > "$T/tv.env"; }
export SNAPD_CLEANER_TV_SEND=$T/bin/tv-send SNAPD_CLEANER_TV_CONF=$T/tv.env
tvreset; "$C" run >/dev/null
grep -qx -- "-s snapd-daily-cleaner $V -l info" "$STUB/tv-args" 2>/dev/null && ok "через шлюз: служба с версией, без -T (1.6.0), тихое — info" || bad "аргументы: $(cat "$STUB/tv-args" 2>/dev/null)"
grep -qx "$T/tv.env" "$STUB/tv-conf" && ok "файл ключа передан (TV_CONF)" || bad "TV_CONF"
grep -qx '🧹 snap · освобождено 5 МБ' "$STUB/tv-stdin" && ! grep -q '<i>' "$STUB/tv-stdin" && ok "текст без своей подписи" || bad "текст: $(cat "$STUB/tv-stdin")"
grep -qxF ' • firefox_7500.snap — 3 МБ (ревизия 7500)' "$STUB/tv-stdin" && grep -q '^💾 ' "$STUB/tv-stdin" && grep -q '^⏭ следующая чистка — не раньше чем через 72 ч' "$STUB/tv-stdin" && ok "итог через шлюз тот же" || bad "текст: $(cat "$STUB/tv-stdin")"
[ ! -f "$STUB/curl-args" ] && ok "напрямую не слали" || bad "был curl"
grep -q 'отправлено через шлюз' "$T/log" && ok "в журнале «через шлюз»" || bad "журнал"
tvreset; echo firefox > "$STUB/fail"; "$C" run >/dev/null
grep -qx -- "-s snapd-daily-cleaner $V -l warn" "$STUB/tv-args" && ok "ошибка удаления — warn" || bad "уровень: $(cat "$STUB/tv-args")"
tvreset; echo 2 > "$STUB/tv-code"; "$C" run >/dev/null
[ -f "$STUB/curl-args" ] && grep -qxF "$SIG" "$STUB/curl-args" && ok "шлюз отказал — напрямую со своей подписью (с версией)" || bad "запасной путь"
grep -q 'tv-send код 2' "$T/log" && ok "код отказа в журнале" || bad "журнал отказа"
tvreset; : > "$T/tv.env"; "$C" run >/dev/null
[ ! -f "$STUB/tv-args" ] && [ -f "$STUB/curl-args" ] && ok "пустой файл ключа — шлюз не зовём" || bad "пустой ключ"
export SNAPD_CLEANER_TV_SEND=$T/none SNAPD_CLEANER_TV_CONF=$T/none

echo "31) версия (1.5.0): --version и version — «snapd-daily-cleaner X.Y.Z», код 0; в check и status — первой строкой"
[[ $V =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && ok "VERSION=$V в начале скрипта" || bad "VERSION не найдена: «$V»"
for a in --version version; do
  out=$("$C" "$a"); rc=$?
  [ $rc = 0 ] && [ "$out" = "snapd-daily-cleaner $V" ] && ok "$a" || bad "$a: rc=$rc out=$out"
done
if [ -f "$HERE/CHANGELOG.md" ]; then
  grep -m1 '^## ' "$HERE/CHANGELOG.md" | grep -q "^## $V " && ok "CHANGELOG начинается с $V" || bad "CHANGELOG: $(grep -m1 '^## ' "$HERE/CHANGELOG.md")"
fi
reset; out=$("$C" check); [ "$(head -n 1 <<<"$out")" = "snapd-daily-cleaner $V: check — только показ, ничего не удаляется" ] && ok "check: версия первой строкой" || bad "check: $(head -n 1 <<<"$out")"
reset; "$C" run >/dev/null; out=$("$C" status)
[ "$(head -n 1 <<<"$out")" = "snapd-daily-cleaner $V" ] && ok "status: версия первой строкой" || bad "status: $(head -n 1 <<<"$out")"
grep -q 'следующая — не раньше [0-9][0-9]\.[0-9][0-9] [0-9][0-9]:[0-9][0-9] (раз в 72 ч)' <<<"$out" && ok "status: дата следующей чистки" || bad "status: $out"
reset; mkdir -p "$T/state"; touch -d '-73 hours' "$T/state/last-ok"; "$C" auto >/dev/null
head -n 1 "$T/log" | grep -q "^snapd-daily-cleaner $V: auto — по таймеру, чистка раз в 72 ч (" && ok "auto: первая строка журнала" || bad "auto: $(head -n 1 "$T/log")"
reset; mkdir -p "$T/state"; flock "$T/state/lock" sleep 3 & sleep 0.5
out=$("$C" run); wait
head -n 1 <<<"$out" | grep -q "^snapd-daily-cleaner $V: run" && grep -q 'уже идёт' <<<"$out" && ok "«уже идёт» — тоже с версией" || bad "out=$out"

echo "32) snapd занят — в журнале что отложено и когда повтор; в чистке часть отложена — это в сообщении"
reset; tg_env; printf 'ID Status Spawn Ready Summary\n1 Doing x - y\n' > "$STUB/changes"; "$C" run >/dev/null
grep -q 'snapd занят (идёт обновление или не отвечает) — отложено: firefox 7500, code 205; повтор — при следующем запуске таймера (в течение 6 ч)' "$T/log" && ok "занят: что и когда" || bad "журнал: $(cat "$T/log")"
[ ! -f "$STUB/curl-args" ] && ok "занят — по-прежнему молча" || bad "сообщение при «занят»"
reset; tg_env; echo firefox > "$STUB/busy"; "$C" run >/dev/null; a=$(cat "$STUB/curl-args" 2>/dev/null)
grep -qx 'text=🧹 snap · освобождено 2 МБ · отложено 1' <<<"$a" && grep -qx '⏸ отложено (у snapd шло обновление): firefox_7500.snap' <<<"$a" && ok "отложенное в сообщении" || bad "$a"
grep -qx '🔁 повтор — при следующем запуске таймера (в течение 6 ч)' <<<"$a" && grep -q 'disable_notification=true' <<<"$a" && ok "повтор, без звука" || bad "$a"

echo "33) много ошибок — до 3 строк «почему» и «…и ещё N»; причина — одна строка, разметка экранирована"
reset; tg_env
printf 'Name Version Rev Tracking Publisher Notes\n' > "$STUB/list"
r=10; for x in a b c d e; do r=$((r + 1)); printf '%s 1 %s latest/stable p disabled\n' "$x" "$r" >> "$STUB/list"; echo "$x" >> "$STUB/fail"; done
"$C" run >/dev/null; a=$(cat "$STUB/curl-args" 2>/dev/null)
[ "$(grep -c '^❌ не удалилась: ' <<<"$a")" = 3 ] && grep -qx '…и ещё 2 — см. журнал' <<<"$a" && grep -qx 'text=⚠️ snap · удалено 0 из 5 · освобождено 0 МБ' <<<"$a" && ok "5 ошибок — 3 строки и «ещё 2»" || bad "$a"
! grep -q '^💾 \|^🗑 ' <<<"$a" && ok "ничего не удалено — без строк диска и файлов" || bad "$a"
reset; tg_env
cat > "$T/bin/snap-html" <<'EOF'
#!/bin/bash
[ "$1" = remove ] && { printf 'error: cannot remove "%s": <b>x</b> & y\n\tвторая строка\n' "$2" >&2; exit 1; }
exec "$STUB_SNAP" "$@"
EOF
chmod +x "$T/bin/snap-html"
STUB_SNAP=$T/bin/snap SNAPD_CLEANER_SNAP=$T/bin/snap-html "$C" run >/dev/null; a=$(cat "$STUB/curl-args" 2>/dev/null)
grep -qxF '❌ не удалилась: firefox_7500.snap (ревизия 7500) — cannot remove "firefox": &lt;b&gt;x&lt;/b&gt; &amp; y' <<<"$a" && ok "причина: одна строка, без не-ASCII, экранирована" || bad "$(grep 'не удалилась' <<<"$a")"

echo "34) очередь от 1.4.0 (старая подпись) — уходит как есть, с пометкой «задержано»; новая — с новой подписью"
reset; tg_env; mkdir -p "$T/state/tg-queue"; chmod 700 "$T/state/tg-queue"; touch "$T/state/last-ok"
printf '🧹 snap: старые ревизии очищены\nудалено 1 · освобождено 135 МБ\ntelegram-desktop\n<i>🖥 test-pc · snapd-daily-cleaner</i>' > "$T/state/tg-queue/1766880000-42-0"
"$C" auto >/dev/null; a=$(cat "$STUB/curl-args" 2>/dev/null)
[ ! -e "$T/state/tg-queue/1766880000-42-0" ] && [ "$(grep -c '^----$' <<<"$a")" = 1 ] && ok "старое сообщение отправлено и убрано" || bad "очередь: $(ls "$T/state/tg-queue")"
grep -qxF '<i>🖥 test-pc · snapd-daily-cleaner</i>' <<<"$a" && grep -q '^<i>⏳ задержано: не было связи с Telegram (событие от ' <<<"$a" && ! grep -qF "$SIG" <<<"$a" && ok "текст 1.4.0 не изменён, пометка добавлена" || bad "$a"
reset; tg_env; printf 000 > "$STUB/curl-code"; "$C" run >/dev/null
f=$(find "$T/state/tg-queue" -type f | head -n 1)
[ -n "$f" ] && grep -qxF "$SIG" "$f" && ok "в очереди 1.5.0 — новая подпись" || bad "очередь: $(cat "$f" 2>/dev/null)"

echo "35) много ревизий (1.6.0) — в сообщении 6 файлов и «…и ещё N — X»; точка монтирования — та, где лежат ревизии"
reset; tg_env; rm -f "$T/snaps"/*
printf 'Name Version Rev Tracking Publisher Notes\n' > "$STUB/list"
for i in 1 2 3 4 5 6 7 8; do printf 'app%s 1 %s latest/stable p disabled\n' "$i" "$((100 + i))" >> "$STUB/list"; head -c 1048576 /dev/zero > "$T/snaps/app${i}_$((100 + i)).snap"; done
"$C" run >/dev/null; a=$(cat "$STUB/curl-args" 2>/dev/null)
[ "$(grep -c '^ • app[0-9]_1[0-9][0-9]\.snap — 1 МБ (ревизия 1[0-9][0-9])$' <<<"$a")" = 6 ] && grep -qx ' …и ещё 2 — 2 МБ' <<<"$a" && ok "6 строк и «…и ещё 2 — 2 МБ»" || bad "$a"
m=$(df -P -- "$T/snaps" | awk 'NR == 2 { print $6 }')
grep -q "^💾 $m  " <<<"$a" && ok "раздел ревизий: $m" || bad "диск: $(grep '💾' <<<"$a")"
grep -q "удалена: app1 ревизия 101 (1 МБ, $T/snaps/app1_101.snap)" "$T/log" && ok "в журнале — полный путь" || bad "журнал: $(grep удалена "$T/log" | head -n 1)"

echo "11) синтаксис"
for f in snapd-daily-cleaner install.sh deploy.sh; do bash -n "$HERE/$f" && ok "bash -n $f" || bad "bash -n $f"; done
# EN: only remarks about our units: other system units print warnings too; there is no binary in /usr/local/sbin
#   before the installation, this is not a unit error
# RU: только замечания к нашим юнитам: чужие юниты системы тоже печатают предупреждения; бинарника в /usr/local/sbin
#   до установки нет, это не ошибка юнита
if command -v systemd-analyze >/dev/null; then
  v=$(systemd-analyze verify "$HERE/snapd-daily-cleaner.timer" "$HERE/snapd-daily-cleaner.service" 2>&1 | grep 'snapd-daily-cleaner' | grep -v 'is not executable')
  [ -z "$v" ] && ok "systemd-analyze verify" || bad "verify: $v"
fi

echo "ИТОГО: прошло $pass, не прошло $fail"
[ "$fail" = 0 ]
