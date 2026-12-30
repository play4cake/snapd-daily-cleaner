<p align="center"><img src="docs/banner.png" alt="snapd-daily-cleaner" width="100%"></p>

<p align="center"><a href="#english">🇬🇧 English</a> · <a href="#russian">🇷🇺 Русский</a></p>

<p align="center">
  <a href="https://github.com/play4cake/snapd-daily-cleaner/releases/latest"><img src="https://img.shields.io/github/v/release/play4cake/snapd-daily-cleaner?style=for-the-badge&amp;color=ff9a5a&amp;labelColor=231b4a&amp;logo=github&amp;logoColor=white" alt="Latest release" height="28"></a>
  <a href="https://github.com/play4cake/snapd-daily-cleaner/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/play4cake/snapd-daily-cleaner/ci.yml?branch=main&amp;style=for-the-badge&amp;label=CI&amp;labelColor=231b4a&amp;logo=githubactions&amp;logoColor=white" alt="CI" height="28"></a>
  <a href="LICENSE"><img src="https://img.shields.io/github/license/play4cake/snapd-daily-cleaner?style=for-the-badge&amp;color=7cc4ff&amp;labelColor=231b4a" alt="MIT license" height="28"></a>
  <img src="docs/badges/ubuntu-snap.svg" alt="Ubuntu · snap" height="28">
  <img src="docs/badges/systemd-timer.svg" alt="systemd timer: every 6 h" height="28">
  <img src="docs/badges/bash.svg" alt="bash 5+" height="28">
  <img src="docs/badges/telegram.svg" alt="Telegram alerts" height="28">
  <img src="docs/badges/tests.svg" alt="tests: 125 checks" height="28">
</p>

<a id="contents"></a>

## 📖 Contents · Содержание

| 🇬🇧 English | 🇷🇺 Русский |
| --- | --- |
| [🧹 snapd-daily-cleaner](#english) | [🧹 snapd-daily-cleaner](#russian) |
| [🧠 Why](#en-why) | [🧠 Зачем](#ru-why) |
| [⚙️ How it works](#en-how) | [⚙️ Как работает](#ru-how) |
| [💬 Telegram](#en-telegram) | [💬 Telegram](#ru-telegram) |
| [📁 Files](#en-files) | [📁 Файлы](#ru-files) |
| [🚀 Install](#en-install) | [🚀 Установка](#ru-install) |
| [🧰 Commands](#en-commands) | [🧰 Команды](#ru-commands) |
| [✅ Tests](#en-tests) | [✅ Тесты](#ru-tests) |
| [↩️ Undo](#en-undo) | [↩️ Откат](#ru-undo) |
| [🔒 Safety](#en-safety) | [🔒 Безопасность](#ru-safety) |
| [📄 License](#en-license) | [📄 Лицензия](#ru-license) |

<a id="english"></a>

# 🧹 snapd-daily-cleaner

A root systemd service that removes old (`disabled`) snap revisions every 3 days. They pile up after every update:
100–300 MB per app, gigabytes on a desktop with Firefox, Telegram, Discord and a dozen more snaps.
Works on Ubuntu and any Linux with systemd and snapd (on MX Linux only when it boots with systemd: snapd needs it).

<p align="center"><img src="docs/terminal-run.svg" alt="Terminal: snapd-daily-cleaner check lists 5 old revisions, run removes them and sends the Telegram report" width="100%"><br><sub>check, then run (animated; output is in Russian, like the real one)</sub></p>

<a id="en-why"></a>
## 🧠 Why

After an update snapd keeps the previous revision so you can roll back (`snap revert`). How many to keep is set by
`refresh.retain`: 2 by default (the current one and one old one), and it can't go below 2. So every update leaves an
old `.snap` image in `/var/lib/snapd/snaps`.

<p align="center"><img src="docs/disk-before-after.png" alt="/var/lib/snapd/snaps before and after one cleanup: 2.8 GB of revisions become 1.5 GB, the disabled revision of each snap is removed, the current one stays" width="100%"><br><sub>Illustration with example data</sub></p>

<a id="en-how"></a>
## ⚙️ How it works

<p align="center"><img src="docs/how-it-works.png" alt="How it works: timer every 6 hours, delayed messages sent first, 72-hour check, snapd busy check, snap list, snap remove one revision at a time, log and stamp, report through the optional gateway or straight to Telegram, tg-queue when there is no connection" width="100%"></p>

- **Timer** `snapd-daily-cleaner.timer`: 15 minutes after boot and then every 6 hours (plus up to 5 random minutes).
  The service cleans only if 72 hours have passed since the last **good** run (minus 10 minutes for timer jitter).
  Frequent reboots don't add runs, and without reboots it still cleans every 3 days. The period is `PERIOD_H` at
  the top of the script (or the `SNAPD_CLEANER_PERIOD_H` variable).
- **Only revisions marked `disabled`** (also `disabled,classic`) are removed, with
  `snap remove <name> --revision=<N>`. The current revision, its data and the shared `~/snap/<name>/common`
  (browser profiles and sessions, messengers) are never touched.
- **snapd is busy** (a `snap refresh` is running) or does not answer `snap changes` → the run is put off without an
  error, the next timer run tries again.
- **A revision fails for another reason**, or `snap list` fails → `!!!` in the log, the service exits with code 1
  (a failed service in your monitoring), and it tries again in 6 hours.
- **No snap** → the service does not start (`ConditionPathIsDirectory=/var/lib/snapd/snaps`).
- **No load:** `Nice=19`, `CPUSchedulingPolicy=idle`, `IOSchedulingClass=idle`. One run at a time (`flock`).
- **Log** `/var/log/snapd-daily-cleaner.log`: what was removed and how much space it freed. Quiet runs (period not
  reached) write nothing. The last ~500 lines are kept. The time of the last good run is
  `/var/lib/snapd-daily-cleaner/last-ok`.

<a id="en-telegram"></a>
## 💬 Telegram

**Alert gateway (1.4.0, optional).** If `/usr/local/sbin/tv-send` and a non-empty `/etc/telegram-visord.env` exist,
messages go through that client (`tv-send -s "snapd-daily-cleaner X.Y.Z" -l info|warn`, HTML text on stdin): the gateway
queues them and adds the footer. If `tv-send` fails, the message goes straight to Telegram as described below.

**Bot and chat (optional).** They are in `/etc/container-notify.env` (root, mode `600`), the same file as
[container-notify](https://github.com/play4cake/container-notify) uses:

```bash
TG_BOT_TOKEN=<bot token>
TG_CHAT_ID=<chat id>
HOST_LABEL=<machine name for the signature>
```

For a group with topics add one more line with the topic id:

```bash
TG_THREAD_ID=<topic id>
```

- After a run that removed something you get one short silent message. If a revision failed, it comes with sound, once
  for the same failure and not every 6 hours.
- "Nothing to remove" and "snapd busy" send nothing.
- If Telegram does not answer, there are 3 tries, and the run still counts as good.
- Without the file the result goes only to the log.

**No connection to Telegram** (a desktop without VPN where the API is blocked, a network outage):

- The message waits in `/var/lib/snapd-daily-cleaner/tg-queue/` (mode 700, up to 20 messages, the oldest drop out). It
  is sent on the next timer run (every 6 hours, even when no cleanup is due) marked "⏳ delayed".
- Without a connection the queue gets one try and stops. Queued messages go out 1 second apart.
- A message that Telegram rejects as such (400, 413) is not queued.
- On 401, 403 or 404 (a revoked or mistyped token, the bot removed from the chat) the message stays queued until the
  bot is fixed.
- A 400 also stays queued if its Bot API description says that the chat or topic is wrong or the bot lacks rights
  ("chat not found", "message thread not found", "upgraded to a supergroup", "not enough rights"). That is a bot
  setting, not the message.
- The description goes to the log with only safe characters, and anything that looks like a token is masked.
- `sudo snapd-daily-cleaner status` shows the queue (the folder is root-only).

**What is in the message.** The messages are in Russian:

- the header: how much space was freed (on failure: how many of how many were removed);
- free space before → after on the partition that holds `/var/lib/snapd/snaps`;
- the folder, the name, size and revision of every removed file (up to 6, then "…and N more");
- what failed and why, what was deferred;
- when the next cleanup or retry is due.

```
🧹 snap · освобождено 1,9 ГБ
💾 /  41,2 → 43,1 ГБ свободно · занято 68 %
🗑 из /var/lib/snapd/snaps/:
 • discord_327.snap — 278 МБ (ревизия 327)
 • firefox_7423.snap — 410 МБ (ревизия 7423)
 • gnome-46-2404_90.snap — 520 МБ (ревизия 90)
 • telegram-desktop_7202.snap — 135 МБ (ревизия 7202)
 • thunderbird_801.snap — 340 МБ (ревизия 801)
 • vlc_3777.snap — 280 МБ (ревизия 3777)
⏭ следующая чистка — не раньше чем через 72 ч (31.12 04:55)

snapd-daily-cleaner 1.6.0 · my-pc
```

The last line is the footer, in Telegram it is in italics.

<p align="center"><img src="docs/messages-cleanup.png" alt="Example Telegram messages: a regular cleanup of 5 revisions, and a delayed report of 9 revisions with the line «…and 3 more»" width="600"><br><sub>A regular cleanup and a delayed one (messages are in Russian)</sub></p>

<p align="center"><img src="docs/messages-problems.png" alt="Example Telegram messages: a loud one when a revision failed to go, with the reason from snap, and a silent one with a revision put off while snapd was updating" width="600"><br><sub>A failed revision (with sound, once) and a deferred one</sub></p>

<a id="en-files"></a>
## 📁 Files

| In the repo | On the machine |
|---|---|
| `snapd-daily-cleaner`: the script (`auto`, `run`, `check`, `status`) | `/usr/local/sbin/snapd-daily-cleaner` |
| `snapd-daily-cleaner.service`: root, `Type=oneshot`, low priority, sandboxed | `/etc/systemd/system/` |
| `snapd-daily-cleaner.timer`: `OnBootSec=15min`, `OnUnitActiveSec=6h` | `/etc/systemd/system/` |
| `install.sh`: install, remove, status | runs from `/root/snapd-daily-cleaner` |
| `deploy.sh`: copies the files to machines over ssh and runs `install.sh` there | – |
| `tests/run-tests.sh`: 125 checks on fake `snap` and `curl` | – |
| `docs/`: README pictures (SVG sources and PNG); `tools/render-images.sh` renders the PNG with headless Chrome | – |

<a id="en-install"></a>
## 🚀 Install

On your own machine:

```bash
git clone https://github.com/play4cake/snapd-daily-cleaner && cd snapd-daily-cleaner
sudo ./install.sh install
```

It installs the script, the service and the timer and shows what will be removed. To clean now, without waiting for the
timer:

```bash
sudo ./install.sh run
```

On several machines at once (root login by key):

```bash
./deploy.sh root@pc1 root@pc2 install
./deploy.sh root@pc1 root@pc2 status
```

<a id="en-commands"></a>
## 🧰 Commands

```bash
sudo snapd-daily-cleaner check
sudo snapd-daily-cleaner run
sudo snapd-daily-cleaner status
sudo ./install.sh log
```

- `check`: what will be removed and how much space it frees, changes nothing.
- `run`: clean now.
- `status`: timer, last run, end of the log.
- `log`: the last 60 lines of the log.

Stop and remove the service. The log and the last-run time stay:

```bash
sudo ./install.sh uninstall
```

<p align="center"><img src="docs/terminal-status.png" alt="Terminal: systemctl list-timers, snapd-daily-cleaner status with the end of the log, and a quiet timer run in the systemd journal" width="100%"><br><sub>Timer, status and a quiet run (output is in Russian)</sub></p>

<a id="en-tests"></a>
## ✅ Tests

The real snapd and Telegram are not touched: `snap` and `curl` are replaced with stubs (`SNAPD_CLEANER_SNAP`,
`SNAPD_CLEANER_CURL`), the bot file is a test one, the log and state are in a temporary folder. CI runs them and
ShellCheck on every change.

```bash
sudo SNAPD_CLEANER_TEST_TMP=/var/tmp bash tests/run-tests.sh
```

What they check:

- **Cleanup:** counting and `check` without removal; removal of `disabled` and `disabled,classic` with the current
  revision left alone; the period; no snap.
- **Failures:** "busy" and "change in progress" are put off with code 0; a failed removal gives code 1 and no timestamp;
  a failed `snap list` or `snap changes`.
- **Log and lock:** log trimming, a log that is a symbolic link, one run at a time.
- **Telegram message:** its silent and loud forms, no second alert for the same failure, the token off the curl command
  line, HTML in the machine name.
- **Bot file:** world-writable, owned by someone else, with `$(…)` or a bad token.
- **Queue without a connection:** the message is queued with mode 700 and no token in the file, there is one try, the next
  run sends it marked "delayed".
- **Queue and Telegram answers:** 400 is not queued, 429 is queued, 401 keeps a loud message queued and sends it loud once
  fixed. 400 with "chat not found", "thread not found", "upgraded to a supergroup" or "not enough rights" is queued.
- **Queue contents:** at most 20 messages with the oldest dropped; foreign files, `.tmp` and symlinks are left alone;
  without the bot file the queue waits; `status` shows it.
- **Text from the reply in the log:** a token is masked, markup and `$(` don't get there.
- **Syntax:** `bash -n` and `systemd-analyze verify`.

<a id="en-undo"></a>
## ↩️ Undo

`sudo ./install.sh uninstall`: the timer is stopped, the script and units are removed. Removed revisions don't come
back, but `snap revert` still works with the old revision snapd keeps after the next update. The log and
`/var/lib/snapd-daily-cleaner` (timestamp, Telegram queue) stay; remove them by hand if not needed.

<a id="en-safety"></a>
## 🔒 Safety

- Only snapd removes anything (`snap remove --revision`), and only revisions marked `disabled`.
- The bot file is read as text, never sourced: each key is checked against its format. It must belong to root and
  must not be writable by others, or Telegram is skipped. The token goes to curl on stdin, not on the command line.
- The service is sandboxed by systemd (`NoNewPrivileges`, `ProtectSystem=full`, `PrivateTmp`, `ProtectKernel*` and
  more) and writes only its log and `/var/lib/snapd-daily-cleaner`.
- Details and private vulnerability reporting: [SECURITY.md](SECURITY.md).
- **Please read a script before you run it.** They are short.

<a id="en-license"></a>
## 📄 License

[MIT](LICENSE).

<a id="russian"></a>

# 🧹 snapd-daily-cleaner

Служба systemd от root раз в 3 дня удаляет старые (отключённые, `disabled`) ревизии snap. Они копятся после каждого
обновления: по 100–300 МБ на приложение, а на десктопе с Firefox, Telegram, Discord и десятком других snap это гигабайты.
Работает на Ubuntu и любом Linux с systemd и snapd (на MX Linux только при загрузке с systemd: без него snapd не
работает).

<p align="center"><img src="docs/terminal-run.svg" alt="Терминал: snapd-daily-cleaner check показывает 5 старых ревизий, run удаляет их и шлёт отчёт в Telegram" width="100%"><br><sub>Сначала check, потом run (анимация)</sub></p>

<a id="ru-why"></a>
## 🧠 Зачем

snapd после обновления оставляет предыдущую ревизию на случай отката (`snap revert`). Сколько ревизий хранить, задаёт
`refresh.retain`: по умолчанию 2 (текущая и одна старая), меньше 2 настройкой не сделать. Поэтому после каждого
обновления остаётся старый образ `.snap` в `/var/lib/snapd/snaps`.

<p align="center"><img src="docs/disk-before-after.png" alt="/var/lib/snapd/snaps до и после одной чистки: 2,8 ГБ ревизий становятся 1,5 ГБ, отключённая ревизия каждого snap удалена, текущая осталась" width="100%"><br><sub>Иллюстрация с примерными данными (подписи на английском)</sub></p>

<a id="ru-how"></a>
## ⚙️ Как работает

<p align="center"><img src="docs/how-it-works.png" alt="Как работает: таймер каждые 6 ч, сначала задержанные сообщения, проверка 72 ч, проверка «snapd занят», snap list, snap remove по одной ревизии, журнал и отметка, отчёт через шлюз (если есть) или напрямую в Telegram, очередь tg-queue без связи" width="100%"><br><sub>Схема (подписи на английском)</sub></p>

- **Таймер** `snapd-daily-cleaner.timer`: через 15 минут после включения и дальше каждые 6 часов (+ до 5 минут
  случайно). Чистит служба, только если с прошлой **удачной** чистки прошло 72 ч (минус 10 минут на разброс
  таймера). Частые перезагрузки не дают лишних запусков, а без перезагрузок раз в 3 дня чистка всё равно будет. Срок
  задаёт `PERIOD_H` в начале скрипта (или переменная `SNAPD_CLEANER_PERIOD_H`).
- **Удаляются только ревизии с пометкой `disabled`** (в т.ч. `disabled,classic`): `snap remove <имя> --revision=<N>`.
  Текущая ревизия, её данные и общие данные `~/snap/<имя>/common` (профили и сессии браузеров, мессенджеры) не
  трогаются.
- **snapd занят** (идёт `snap refresh`) или не отвечает на `snap changes` → чистка откладывается без ошибки,
  следующий запуск таймера попробует снова.
- **Ревизия не удалилась по другой причине** или `snap list` не ответил → в журнале `!!!`, служба завершается с
  кодом 1 (видно как упавшая служба в мониторинге), повтор через 6 ч.
- **snap не установлен** → служба не запускается (`ConditionPathIsDirectory=/var/lib/snapd/snaps`).
- **Без помех:** `Nice=19`, `CPUSchedulingPolicy=idle`, `IOSchedulingClass=idle`. Один запуск за раз (`flock`).
- **Журнал** `/var/log/snapd-daily-cleaner.log`: что удалено и сколько места освободилось. Тихие запуски (срок не
  подошёл) строк не пишут. Остаются последние ~500 строк. Отметка последней удачной чистки лежит в
  `/var/lib/snapd-daily-cleaner/last-ok`.

<a id="ru-telegram"></a>
## 💬 Telegram

**Шлюз алертов (1.4.0, по желанию).** Если есть `/usr/local/sbin/tv-send` и непустой `/etc/telegram-visord.env`, сообщение
уходит через этот клиент (`tv-send -s "snapd-daily-cleaner X.Y.Z" -l info|warn`, HTML на stdin): шлюз держит очередь
и ставит подпись. Если `tv-send` отказал, сообщение уходит напрямую в Telegram, как описано ниже.

**Бот и чат (по желанию).** Они лежат в `/etc/container-notify.env` (владелец root, права `600`), это тот же файл, что у
[container-notify](https://github.com/play4cake/container-notify):

```bash
TG_BOT_TOKEN=<токен бота>
TG_CHAT_ID=<id чата>
HOST_LABEL=<имя машины в подписи>
```

Для группы с темами добавьте ещё одну строку с id темы:

```bash
TG_THREAD_ID=<id темы>
```

- После чистки, которая что-то удалила, приходит одно короткое сообщение без звука. Если ревизия не удалилась, оно
  приходит со звуком, один раз на один и тот же сбой, а не каждые 6 ч.
- «Нечего удалять» и «snapd занят» ничего не присылают.
- Если Telegram не ответил, будет 3 попытки, и чистка всё равно считается удачной.
- Без этого файла итог пишется только в журнал.

**Нет связи с Telegram** (десктоп без VPN, где API заблокирован, сбой сети):

- Сообщение ждёт в `/var/lib/snapd-daily-cleaner/tg-queue/` (права 700, до 20 сообщений, самые старые выпадают). Оно
  уходит при следующем запуске таймера (каждые 6 ч, даже если чистка ещё не нужна) с пометкой «⏳ задержано».
- Без связи очередь делает одну попытку и останавливается. Между задержанными сообщениями пауза 1 с.
- Сообщение, которое Telegram отверг (400, 413), в очередь не ставится.
- При 401, 403 или 404 (токен отозван или с опечаткой, бот убран из чата) сообщение ждёт в очереди, пока бота не
  починят.
- Так же ждёт 400, если пояснение Bot API говорит о неверном чате или теме либо о правах бота («chat not found»,
  «message thread not found», «upgraded to a supergroup», «not enough rights»). Это настройка бота, а не сообщение.
- Пояснение пишется в журнал, в нём остаются только безопасные символы, а похожее на токен замазано.
- `sudo snapd-daily-cleaner status` показывает очередь (папка доступна только root).

**Что в сообщении.** Сообщения приходят на русском:

- заголовок: сколько освобождено (при сбое: сколько удалено из скольких);
- свободное место на разделе с `/var/lib/snapd/snaps` до → после;
- папка, имя, размер и ревизия каждого удалённого файла (до 6, дальше «…и ещё N»);
- что не удалилось и почему, что отложено;
- когда следующая чистка или повтор.

```
🧹 snap · освобождено 1,9 ГБ
💾 /  41,2 → 43,1 ГБ свободно · занято 68 %
🗑 из /var/lib/snapd/snaps/:
 • discord_327.snap — 278 МБ (ревизия 327)
 • firefox_7423.snap — 410 МБ (ревизия 7423)
 • gnome-46-2404_90.snap — 520 МБ (ревизия 90)
 • telegram-desktop_7202.snap — 135 МБ (ревизия 7202)
 • thunderbird_801.snap — 340 МБ (ревизия 801)
 • vlc_3777.snap — 280 МБ (ревизия 3777)
⏭ следующая чистка — не раньше чем через 72 ч (31.12 04:55)

snapd-daily-cleaner 1.6.0 · my-pc
```

Последняя строка это подпись, в Telegram она курсивом.

<p align="center"><img src="docs/messages-cleanup.png" alt="Примеры сообщений в Telegram: обычная чистка 5 ревизий и задержанный отчёт о 9 ревизиях со строкой «…и ещё 3»" width="600"><br><sub>Обычная чистка и задержанное сообщение</sub></p>

<p align="center"><img src="docs/messages-problems.png" alt="Примеры сообщений в Telegram: громкое — ревизия не удалилась, с причиной от snap; тихое — ревизия отложена, пока snapd её обновлял" width="600"><br><sub>Ревизия не удалилась (со звуком, один раз) и ревизия отложена</sub></p>

<a id="ru-files"></a>
## 📁 Файлы

| В репо | На машине |
|---|---|
| `snapd-daily-cleaner`: сам скрипт (`auto`, `run`, `check`, `status`) | `/usr/local/sbin/snapd-daily-cleaner` |
| `snapd-daily-cleaner.service`: от root, `Type=oneshot`, низкий приоритет, песочница systemd | `/etc/systemd/system/` |
| `snapd-daily-cleaner.timer`: `OnBootSec=15min`, `OnUnitActiveSec=6h` | `/etc/systemd/system/` |
| `install.sh`: установка, удаление, статус | запускается из `/root/snapd-daily-cleaner` |
| `deploy.sh`: копирует файлы на машины по ssh и запускает там `install.sh` | – |
| `tests/run-tests.sh`: 125 проверок на заглушках `snap` и `curl` | – |
| `docs/`: картинки README (исходники SVG и PNG); `tools/render-images.sh` рисует PNG через headless Chrome | – |

<a id="ru-install"></a>
## 🚀 Установка

На своей машине:

```bash
git clone https://github.com/play4cake/snapd-daily-cleaner && cd snapd-daily-cleaner
sudo ./install.sh install
```

Команда ставит скрипт, службу и таймер и показывает, что будет удалено. Почистить сейчас, не дожидаясь таймера:

```bash
sudo ./install.sh run
```

На нескольких машинах сразу (вход root по ключу):

```bash
./deploy.sh root@pc1 root@pc2 install
./deploy.sh root@pc1 root@pc2 status
```

<a id="ru-commands"></a>
## 🧰 Команды

```bash
sudo snapd-daily-cleaner check
sudo snapd-daily-cleaner run
sudo snapd-daily-cleaner status
sudo ./install.sh log
```

- `check`: что будет удалено и сколько места освободится, ничего не меняет.
- `run`: почистить сейчас.
- `status`: таймер, последняя чистка, конец журнала.
- `log`: последние 60 строк журнала.

Выключить и удалить службу. Журнал и отметка последней чистки остаются:

```bash
sudo ./install.sh uninstall
```

<p align="center"><img src="docs/terminal-status.png" alt="Терминал: systemctl list-timers, snapd-daily-cleaner status с концом журнала и тихий запуск таймера в журнале systemd" width="100%"><br><sub>Таймер, status и тихий запуск</sub></p>

<a id="ru-tests"></a>
## ✅ Тесты

Настоящий snapd и Telegram не трогаются: `snap` и `curl` подменяются заглушками (`SNAPD_CLEANER_SNAP`,
`SNAPD_CLEANER_CURL`), файл бота тестовый, журнал и отметка лежат во временной папке. CI запускает их и ShellCheck на
каждое изменение.

```bash
sudo SNAPD_CLEANER_TEST_TMP=/var/tmp bash tests/run-tests.sh
```

Что проверяется:

- **Чистка:** подсчёт и `check` без удаления; удаление `disabled` и `disabled,classic`, текущая ревизия цела; срок; нет
  snap.
- **Сбои:** «занят» и «change in progress» откладываются с кодом 0; ошибка удаления даёт код 1 без отметки; `snap list`
  или `snap changes` не ответили.
- **Журнал и блокировка:** обрезка журнала, журнал в виде символической ссылки, один запуск за раз.
- **Сообщение в Telegram:** тихое и громкое, без второго алерта на тот же сбой, токен не в командной строке curl, HTML в
  имени машины.
- **Файл бота:** доступный на запись всем, чужой, с `$(…)` или с неверным токеном.
- **Очередь без связи:** сообщение ложится в очередь с правами 700 и без токена в файле, попытка одна, следующий запуск
  отправляет его с пометкой «задержано».
- **Очередь и ответы Telegram:** 400 в очередь не ставится, 429 ставится, при 401 громкое сообщение ждёт и после починки
  уходит громким. 400 с «chat not found», «thread not found», «upgraded to a supergroup» или «not enough rights» ставится
  в очередь.
- **Что лежит в очереди:** не больше 20 сообщений, самые старые выпадают; чужие файлы, `.tmp` и ссылки не трогаются; без
  файла бота очередь ждёт; `status` её показывает.
- **Текст ответа в журнале:** токен замазан, разметка и `$(` туда не попадают.
- **Синтаксис:** `bash -n` и `systemd-analyze verify`.

<a id="ru-undo"></a>
## ↩️ Откат

`sudo ./install.sh uninstall`: таймер выключен, скрипт и юниты удалены. Удалённые ревизии не вернуть, но для отката
приложения `snap revert` работает на ту старую ревизию, которую snapd создаст при следующем обновлении. Журнал и
`/var/lib/snapd-daily-cleaner` (отметка, очередь Telegram) остаются, удалите их руками, если не нужны.

<a id="ru-safety"></a>
## 🔒 Безопасность

- Удаляет только сам snapd (`snap remove --revision`), и только ревизии с пометкой `disabled`.
- Файл бота читается как текст, не через `source`: каждый ключ проверяется по формату. Файл должен принадлежать root
  и не быть доступным на запись другим, иначе Telegram пропускается. Токен идёт в curl через stdin, не в командной
  строке.
- Служба в песочнице systemd (`NoNewPrivileges`, `ProtectSystem=full`, `PrivateTmp`, `ProtectKernel*` и др.) и пишет
  только свой журнал и `/var/lib/snapd-daily-cleaner`.
- Подробности и закрытое сообщение об уязвимости: [SECURITY.md](SECURITY.md).
- **Прочитайте скрипт перед запуском.** Они короткие.

<a id="ru-license"></a>
## 📄 Лицензия

[MIT](LICENSE).
