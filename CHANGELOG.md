# CHANGELOG

## Unreleased

- README pictures: animated terminal (`check` → `run`), `status` and timer, example Telegram messages, the snaps folder
  before and after a cleanup, a detailed flow diagram and one row of badges (`docs/`, `tools/render-images.sh`).

## 1.6.0 — 2026-12-28

- Richer message: the header carries the result (`🧹 snap · освобождено 290 МБ`, on failure
  `⚠️ snap · удалено 1 из 2 · освобождено 160 МБ`); a disk line with free space before → after on the partition that
  holds the revision files (`💾 /  41,2 → 41,5 ГБ свободно · занято 68 %`); the folder and one line per removed file
  with size and revision (`• discord_327.snap — 160 МБ (ревизия 327)`, up to 6, then «…и ещё N — X»); failures as
  `❌ … — reason`, deferred revisions as `⏸ …`, then `⏭` next cleanup or `🔁` retry. The log shows the full path of
  every removed revision.
- Gateway call is `tv-send -s "snapd-daily-cleaner X.Y.Z"` (no topic flag).
- 125 checks.

## 1.5.0 — 2026-12-28

- Visible version: `VERSION=` at the top of the script; `snapd-daily-cleaner --version` / `version` prints
  `snapd-daily-cleaner X.Y.Z` (no root needed); every run starts its log with `snapd-daily-cleaner X.Y.Z: auto|run`;
  `check` and `status` start with the version. A quiet run (cleanup not due) writes one line to the systemd journal only.
- Telegram footer is `snapd-daily-cleaner X.Y.Z · machine`, both through the gateway and straight to Telegram.
  Messages queued by 1.4.0 go out unchanged.
- The message lists removed revisions, freed space, what failed and why (up to 3 lines, one ASCII line per reason),
  what was deferred because snapd was busy, and when the next cleanup or retry is due. `status` shows the date of the
  next cleanup. Tests can run without sudo (`unshare --map-root-user --map-auto`).

## 1.4.0 — 2026-12-28

- Optional alert gateway client. If `/usr/local/sbin/tv-send` and a non-empty `/etc/telegram-visord.env` exist, the
  message (without its own footer) goes to `tv-send -s snapd-daily-cleaner -l info|warn`; the gateway queues it and
  adds the footer. If `tv-send` fails, the message goes straight to Telegram as before.
- Paths can be changed with `SNAPD_CLEANER_TV_SEND` / `SNAPD_CLEANER_TV_CONF`; tests never call a real `tv-send`.
- 95 checks.

## 1.3.1 — 2026-12-27

- 400 «chat not found», «message thread not found», «group chat was upgraded to a supergroup», «not enough rights» и
  похожие (опечатка в `TG_CHAT_ID` / `TG_THREAD_ID`, у бота нет прав) — это настройка бота, а не текст: сообщение
  ждёт в очереди, как при 401/403/404 (раньше пропускалось). Тело ответа Bot API теперь читается, пояснение пишется
  в журнал: только безопасные символы, похожее на токен замазано, не длиннее 200.
- Тесты: 86 проверок.

## 1.3.0 — 2026-12-27

- Очередь неотправленного: нет связи с Telegram (десктоп без VPN, сбой сети) — сообщение ждёт в
  `/var/lib/snapd-daily-cleaner/tg-queue/` (права 700, до 20 шт.) и уходит при следующем запуске таймера (каждые 6 ч)
  с пометкой «⏳ задержано»; без связи — одна попытка и стоп, между задержанными пауза 1 с. Сообщение, которое
  Telegram отверг (400, 413), в очередь не ставится; при 401/403/404 (бот сломан) ждёт, пока бота не починят.
  `sudo … status` показывает очередь.
- Тесты: 77 проверок.

## 1.2.0 — 2026-12-24

Первая публичная версия.

- `snapd-daily-cleaner auto|run|check|status`: удаляет только ревизии snap с пометкой `disabled` (в т.ч.
  `disabled,classic`); срок 72 ч от последней удачной чистки; snapd занят — отложено без ошибки; ошибка удаления —
  код 1.
- Таймер: 15 мин после включения, затем каждые 6 ч; служба с самым низким приоритетом ЦП и диска.
- Необязательный алерт в Telegram (`/etc/container-notify.env`, формат container-notify): компактный — заголовок,
  «удалено N · освобождено X», имена snap, подпись машины; со звуком — только при ошибке.
- `install.sh` (install/check/run/status/log/uninstall), `deploy.sh` для установки на несколько машин по ssh.
- Файл бота читается как текст (не `source`), только если принадлежит root и не доступен на запись другим; подпись
  экранируется для HTML; одинаковый сбой — громкий алерт один раз.
- Один запуск за раз (`flock`), журнал — не символическая ссылка, служба с ужесточением systemd.
- Тесты `tests/run-tests.sh` на заглушках snap и curl: 58 проверок.
