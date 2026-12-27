#!/bin/bash
# shellcheck disable=SC2015  # «условие && ok … || bad …»: ok всегда успешна, это не if-then-else
# tests/run-tests.sh — проверка snapd-daily-cleaner на заглушке snap (настоящий snapd не трогается).
# Запуск — от root (заглушки, настоящий snapd и Telegram не трогаются); временная папка — SNAPD_CLEANER_TEST_TMP:
#   SNAPD_CLEANER_TEST_TMP=/var/tmp bash tests/run-tests.sh
set -uo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
# mktemp не удался → T пустой → заглушки легли бы в /bin/snap и /bin/curl (тесты — от root): сразу выход
T=$(mktemp -d "${SNAPD_CLEANER_TEST_TMP:-${TMPDIR:-/tmp}}/sdc.XXXXXX") || { echo "mktemp не удался" >&2; exit 1; }
[ -n "$T" ] && [ -d "$T" ] || { echo "нет временной папки" >&2; exit 1; }
trap 'rm -rf "$T"' EXIT
pass=0; fail=0
ok()  { echo "  ок: $1"; pass=$((pass + 1)); }
bad() { echo "  НЕ ОК: $1"; fail=$((fail + 1)); }

# заглушка snap: list/changes из файлов, remove пишет вызов и падает для имён из $T/stub/fail
mkdir -p "$T/bin" "$T/stub" "$T/snaps"
cat > "$T/bin/snap" <<'EOF'
#!/bin/bash
S=$STUB
case $1 in
list)
  if [ -f "$S/list-fail" ]; then echo "error: cannot communicate with server: connection refused" >&2; exit 1; fi
  cat "$S/list" ;;
changes)   # флаги не разбираем: настоящий snap на --color падает (проверяется тестом 18 по вызовам)
  echo "changes $*" >> "$S/changes-calls"
  if [ -f "$S/changes-fail" ]; then echo "error: cannot communicate with server: connection refused" >&2; exit 1; fi
  if [ -f "$S/changes" ]; then cat "$S/changes"; else echo "no changes found" >&2; exit 1; fi ;;
remove)
  echo "remove $2 $3" >> "$S/calls"
  if grep -qx "$2" "$S/fail" 2>/dev/null; then echo "error: cannot remove \"$2\": boom" >&2; exit 1; fi
  if grep -qx "$2" "$S/busy" 2>/dev/null; then echo "error: snap \"$2\" has \"refresh-snap\" change in progress" >&2; exit 1; fi
  rev=${3#--revision=}; rm -f "$SNAPS/${2}_${rev}.snap"
  # убрать строку ревизии из списка
  awk -v n="$2" -v r="$rev" '!($1 == n && $3 == r)' "$S/list" > "$S/list.new" && mv "$S/list.new" "$S/list"
  ;;
esac
EOF
chmod +x "$T/bin/snap"
# заглушка curl: аргументы и конфиг (stdin, там URL с токеном) — в файлы, ответ 200 (или $STUB/curl-code);
# $STUB/curl-body — тело ответа Bot API: печатается до кода через перевод строки, как у -w '\n%{http_code}'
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
# Telegram в тестах — только заглушка: настоящий /etc/container-notify.env на машине не читается никогда
export SNAPD_CLEANER_CURL=$T/bin/curl SNAPD_CLEANER_NOTIFY_ENV=$T/none SNAPD_CLEANER_TG_RETRY_S=0 SNAPD_CLEANER_QUEUE_GAP_S=0
# 1.4.0: настоящий клиент шлюза (tv-send) на машине с тестами не вызывается никогда — только заглушка в тесте 30
export SNAPD_CLEANER_TV_SEND=$T/none SNAPD_CLEANER_TV_CONF=$T/none
C=$HERE/snapd-daily-cleaner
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
  head -c 3145728 /dev/zero > "$T/snaps/firefox_7500.snap"   # 3 МБ
  head -c 1048577 /dev/zero > "$T/snaps/code_205.snap"       # чуть больше 1 МБ → 2 МБ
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
grep -q 'итог: удалено 2, освобождено ~5 МБ' "$T/log" && ok "итог в журнале" || bad "журнал: $(cat "$T/log")"

echo "3) auto со свежей отметкой — тихо, без вызовов и без строки в журнале"
reset; mkdir -p "$T/state"; touch "$T/state/last-ok"; out=$("$C" auto); rc=$?
[ $rc = 0 ] && [ -z "$out" ] && [ ! -f "$STUB/calls" ] && [ ! -f "$T/log" ] && ok "тихий выход" || bad "rc=$rc out=$out"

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

tg_env() {   # тестовый файл бота (как /etc/container-notify.env)
  printf 'TG_BOT_TOKEN=123456:TESTTOKENxyz\nTG_CHAT_ID=-100777\nHOST_LABEL=test-pc\n' > "$T/notify.env"
  chmod 600 "$T/notify.env"   # как настоящий файл; без chmod папка с ACL other::rwx дала бы 666
  export SNAPD_CLEANER_NOTIFY_ENV=$T/notify.env
}

echo "12) удалено — одно тихое сообщение: заголовок, итог, имена, подпись ПК; токен не в аргументах curl"
reset; tg_env; "$C" run >/dev/null; rc=$?
[ $rc = 0 ] && [ "$(grep -c '^----$' "$STUB/curl-args" 2>/dev/null)" = 1 ] && ok "одно сообщение" || bad "rc=$rc вызовов: $(grep -c '^----$' "$STUB/curl-args" 2>/dev/null)"
a=$(cat "$STUB/curl-args" 2>/dev/null)
grep -q '🧹 snap: старые ревизии очищены' <<<"$a" && ok "заголовок" || bad "заголовок: $a"
grep -q 'удалено 2 · освобождено 5 МБ' <<<"$a" && ok "итог" || bad "итог"
grep -q '^firefox, code$' <<<"$a" && ok "имена" || bad "имена"
grep -q '<i>🖥 test-pc · snapd-daily-cleaner</i>' <<<"$a" && ok "подпись ПК" || bad "подпись"
grep -q 'disable_notification=true' <<<"$a" && ok "без звука" || bad "со звуком"
grep -q 'chat_id=-100777' <<<"$a" && ok "чат" || bad "чат"
grep -q 'TESTTOKEN' <<<"$a" && bad "токен в аргументах curl" || ok "токен не в аргументах"
grep -q 'bot123456:TESTTOKENxyz/sendMessage' "$STUB/curl-cfg" && ok "токен — через -K" || bad "конфиг curl"
grep -q 'Telegram: отправлено' "$T/log" && ok "в журнале «отправлено»" || bad "журнал"

echo "13) ошибка удаления — сообщение со звуком и «не удалилось»"
reset; tg_env; echo firefox > "$STUB/fail"; "$C" run >/dev/null
a=$(cat "$STUB/curl-args" 2>/dev/null)
grep -q '⚠️ snap: не все старые ревизии удалились' <<<"$a" && grep -q 'не удалилось: firefox (повтор через 6 ч)' <<<"$a" && grep -q 'disable_notification=false' <<<"$a" && ok "громкое с ошибкой" || bad "$a"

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
reset; tg_env; chown 65534 "$T/notify.env"; "$C" run >/dev/null
[ ! -f "$STUB/curl-args" ] && ok "не root — пропущен" || bad "отправил при чужом владельце"

echo "23) файл бота не выполняется; HOST_LABEL экранируется; кривой токен — пропуск"
reset; tg_env
# shellcheck disable=SC2016  # $(…) в одинарных кавычках нарочно: строка должна попасть в файл как есть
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
# последние 3 цифры: setgid у временной папки (наследуется) не про доступ других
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
# отметка «чистка была» — следующие запуски таймера только разбирают очередь
rm -f "$STUB/curl-args" "$STUB/calls" "$STUB/fail"; touch "$T/state/last-ok"; "$C" auto >/dev/null   # всё ещё 401
[ "$(find "$T/state/tg-queue" -type f | wc -l)" = 1 ] && grep -q 'очередь: Telegram не принимает бота' "$T/log" && ok "401 при разборе — очередь цела" || bad "очередь стёрта"
rm -f "$STUB/curl-code" "$STUB/curl-args"; "$C" auto >/dev/null             # бота починили
[ "$(find "$T/state/tg-queue" -type f | wc -l)" = 0 ] && grep -q 'disable_notification=false' "$STUB/curl-args" && ok "отправлено громко" || bad "громкость: $(grep disable_notification "$STUB/curl-args")"
reset; mkdir -p "$T/state/tg-queue"; chmod 700 "$T/state/tg-queue"; printf x > "$T/state/tg-queue/1000-1-0"; "$C" auto >/dev/null
grep -q 'Telegram не настроен' "$T/log" && [ -f "$T/state/tg-queue/1000-1-0" ] && ok "нет файла бота — очередь ждёт, строка в журнале" || bad "без файла бота"

echo "28b) 400 про чат/тему (опечатка в TG_CHAT_ID) — бот сломан: в очередь, 1 попытка; 400 про текст — пропуск (1.3.1)"
reset; tg_env; printf 400 > "$STUB/curl-code"
printf '{"ok":false,"error_code":400,"description":"Bad Request: chat not found"}' > "$STUB/curl-body"; "$C" run >/dev/null
q=$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)
[ "$q" = 1 ] && [ "$(grep -c '^----$' "$STUB/curl-args")" = 1 ] && grep -q 'не принимает бота (HTTP 400 Bad Request: chat not found' "$T/log" && ok "chat not found — в очередь" || bad "chat not found: в очереди $q, $(tail -n 2 "$T/log")"
rm -f "$STUB/curl-args"; touch "$T/state/last-ok"; "$C" auto >/dev/null   # всё ещё chat not found
[ "$(find "$T/state/tg-queue" -type f | wc -l)" = 1 ] && grep -q 'очередь: Telegram не принимает бота' "$T/log" && ok "chat not found при разборе — очередь цела" || bad "очередь стёрта"
for d in 'Bad Request: message thread not found' 'Bad Request: group chat was upgraded to a supergroup chat' 'Bad Request: not enough rights to send text messages to the chat'; do
  reset; tg_env; printf 400 > "$STUB/curl-code"; printf '{"ok":false,"error_code":400,"description":"%s"}' "$d" > "$STUB/curl-body"; "$C" run >/dev/null
  [ "$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)" = 1 ] && ok "в очередь: $d" || bad "не в очереди: $d"
done
reset; tg_env; printf 400 > "$STUB/curl-code"
printf '{"ok":false,"error_code":400,"description":"Bad Request: can'"'"'t parse entities: unexpected end tag"}' > "$STUB/curl-body"; "$C" run >/dev/null
[ "$(find "$T/state/tg-queue" -type f 2>/dev/null | wc -l)" = 0 ] && grep -q 'отверг сообщение (HTTP 400 Bad Request: can' "$T/log" && ok "400 про текст — пропущено" || bad "400 про текст: $(tail -n 2 "$T/log")"
# пояснение в журнал — без разметки и подстановок, похожее на токен замазано
reset; tg_env; printf 404 > "$STUB/curl-code"
# shellcheck disable=SC2016  # «$(» тут — текст ответа, подстановки быть не должно
printf '{"ok":false,"description":"Not Found: /bot123456:AAEabcdefghijklmnopqrstuvwxyz/x $(touch PWN) <b>"}' > "$STUB/curl-body"; "$C" run >/dev/null
grep -q '<токен>' "$T/log" && ! grep -q 'AAEabcdefghij' "$T/log" && ok "токен в пояснении замазан" || bad "токен: $(grep -c AAEabc "$T/log")"
# shellcheck disable=SC2016  # «$(» тут — текст ответа, подстановки быть не должно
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
# при «нет связи» разбор очереди — одна попытка, дальше стоп (25 сообщений не ждут по 20 с каждое)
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
grep -qx -- '-s snapd-daily-cleaner -l info' "$STUB/tv-args" 2>/dev/null && ok "через шлюз, тихое — info" || bad "аргументы: $(cat "$STUB/tv-args" 2>/dev/null)"
grep -qx "$T/tv.env" "$STUB/tv-conf" && ok "файл ключа передан (TV_CONF)" || bad "TV_CONF"
grep -q '🧹 snap: старые ревизии очищены' "$STUB/tv-stdin" && ! grep -q '🖥' "$STUB/tv-stdin" && ok "текст без своей подписи" || bad "текст: $(cat "$STUB/tv-stdin")"
[ ! -f "$STUB/curl-args" ] && ok "напрямую не слали" || bad "был curl"
grep -q 'отправлено через шлюз' "$T/log" && ok "в журнале «через шлюз»" || bad "журнал"
tvreset; echo firefox > "$STUB/fail"; "$C" run >/dev/null
grep -qx -- '-s snapd-daily-cleaner -l warn' "$STUB/tv-args" && ok "ошибка удаления — warn" || bad "уровень: $(cat "$STUB/tv-args")"
tvreset; echo 2 > "$STUB/tv-code"; "$C" run >/dev/null
[ -f "$STUB/curl-args" ] && grep -q '<i>🖥 test-pc · snapd-daily-cleaner</i>' "$STUB/curl-args" && ok "шлюз отказал — напрямую со своей подписью" || bad "запасной путь"
grep -q 'tv-send код 2' "$T/log" && ok "код отказа в журнале" || bad "журнал отказа"
tvreset; : > "$T/tv.env"; "$C" run >/dev/null
[ ! -f "$STUB/tv-args" ] && [ -f "$STUB/curl-args" ] && ok "пустой файл ключа — шлюз не зовём" || bad "пустой ключ"
export SNAPD_CLEANER_TV_SEND=$T/none SNAPD_CLEANER_TV_CONF=$T/none

echo "11) синтаксис"
for f in snapd-daily-cleaner install.sh deploy.sh; do bash -n "$HERE/$f" && ok "bash -n $f" || bad "bash -n $f"; done
# только замечания к нашим юнитам: чужие юниты системы тоже печатают предупреждения; бинарника в /usr/local/sbin
# до установки нет — это не ошибка юнита
if command -v systemd-analyze >/dev/null; then
  v=$(systemd-analyze verify "$HERE/snapd-daily-cleaner.timer" "$HERE/snapd-daily-cleaner.service" 2>&1 | grep 'snapd-daily-cleaner' | grep -v 'is not executable')
  [ -z "$v" ] && ok "systemd-analyze verify" || bad "verify: $v"
fi

echo "ИТОГО: прошло $pass, не прошло $fail"
[ "$fail" = 0 ]
