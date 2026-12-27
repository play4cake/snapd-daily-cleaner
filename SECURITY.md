# Security policy

## What this project touches

- **The service runs as root**, because only root may remove snap revisions. It does not remove anything itself:
  it asks snapd (`snap remove <name> --revision=<N>`), and only for revisions that `snap list --all` marks
  `disabled`. The current revision, its data and `~/snap/<name>/common` are never touched.
- **The systemd unit** adds `NoNewPrivileges`, `PrivateTmp`, `ProtectSystem=full`, `ProtectKernelTunables`,
  `ProtectKernelModules`, `ProtectKernelLogs`, `ProtectControlGroups`, `RestrictSUIDSGID`, `LockPersonality`,
  `RestrictRealtime` and idle CPU and I/O priority. `ProtectHome` is not set: `snap` run by root works with
  `/root/snap`.
- **It writes** only `/var/log/snapd-daily-cleaner.log` and `/var/lib/snapd-daily-cleaner/` (time of the last good
  run, names that failed last time, a lock file, and `tg-queue/`: up to 20 unsent Telegram messages in a mode 700
  folder; they hold the report text and the machine name, never the token, which a test checks). It refuses a log
  that is a symbolic link, trims the log through a `mktemp` file and runs with `umask 022`. Only one run at a time
  (`flock`).
- **The Telegram file** `/etc/container-notify.env` is optional. It is **read as text, never sourced or run**: only
  `TG_BOT_TOKEN`, `TG_CHAT_ID`, `HOST_LABEL` and `TG_THREAD_ID` are taken from it, and each is checked against the
  expected format. The file must belong to root and must not be writable by group or others (keep it at `600`),
  otherwise Telegram is skipped.
- **The bot token** goes to curl on stdin (`-K -`), so it is not on the command line and not in `ps`. curl errors
  are not written to the log. The machine name in the message is HTML-escaped.
- **Network:** only `https://api.telegram.org`, and only if the Telegram file exists. Nothing is downloaded.
- **`deploy.sh`** logs in over ssh as root by key (`BatchMode`), copies four files to `/root/snapd-daily-cleaner`
  and runs `install.sh` there.
- **The tests** replace `snap` and `curl` with stubs in a temporary folder and never read the real Telegram file.
  They stop at once if the temporary folder can't be made.

## Reporting a vulnerability

Please use GitHub's private reporting: **Security → Report a vulnerability** on this repository.
Do not open a public issue for security problems. You can expect a first answer within a week.

## Supported versions

Only the latest release.
