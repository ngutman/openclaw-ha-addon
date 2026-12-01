# Changelog

## 0.2.19
- Security: prevent `github_token` plaintext leak in logs and `.git/config` using ephemeral `GIT_ASKPASS` and URL redaction. (#25)
- SSH: persist SSH host keys under `${STATE_DIR}/ssh_host_keys` across restarts and replace deprecated `ChallengeResponseAuthentication` with `KbdInteractiveAuthentication`. (#25)
- Runtime: pass `--baseline` to `openclaw setup` when supported for headless first-boot bootstrap, fix remote branch switching via `git checkout -B`, and fix `/root/workspace` migration ordering. (#25)
- Runtime: set `OPENCLAW_NO_RESPAWN=1` to prevent container restart loops on exit. (#23)
- Distribution: drop `armv7` from supported architectures (#22) and update `repository.json` branding/URL for OpenClaw (#25).

## 0.2.18
- Runtime: add `install_mode` with default `package` to skip git clone/build at startup.
- Runtime: keep source clone/build as opt-in via `install_mode=source`.
- Distribution: configure add-on to pull per-arch GHCR images via `image`.
- Docker: preinstall OpenClaw npm package in the image.

## 0.2.17
- Runtime: remove SIGUSR1 relay and custom restart loop.
- Logs: drop add-on log formatting options and rely on gateway stdout.
- Config: only bootstrap gateway.auth.token when missing.
- Build: rebuild only when the OpenClaw repo changes.

## 0.2.16
- Fix: use openclaw CLI after upstream rename. (#11, #12)
- Config: default repo_url now points to OpenClaw.
- Docs: refresh naming and CLI commands for OpenClaw.
- Fix: require OpenClaw repo revisions; exit early on legacy clawdbot/moltbot.
- Storage: move legacy paths into OpenClaw naming via migrate.sh.
- Breaking: add-on now supports OpenClaw setups only.

## 0.2.15
- Fix: install dev dependencies so gateway builds include tsc. (#9)

## 0.2.14
- Add pretty log formatting options for the add-on Log tab. (Removed in 0.2.17)

## 0.2.13
- Add icon.png and logo.png (cyber-lobster mascot).
- Add DOCS.md with detailed documentation.
- Simplify README.md as add-on store intro.
- Follow Home Assistant add-on presentation best practices.

## 0.2.12
- Docker: install Bun runtime.

## 0.2.11
- Docker: install GitHub CLI.
- Storage: persist root home directories under /config/clawdbot.
- Docker: refresh base image/toolchain and update gogcli. Thanks @niemyjski! (PR #2)

## 0.2.10
- Fix: remove unsupported pnpm install flag in add-on image.

## 0.2.9
- Install: auto-confirm module purge only when needed.

## 0.2.8
- Install: always reinstall dependencies without confirmation.

## 0.2.7
- Docker: install clawdhub and Home Assistant CLI.

## 0.2.6
- Auto-restart gateway on unclean exits (e.g., shutdown timeout).

## 0.2.5
- BREAKING: Renamed `repo_ref` to `branch`. Set to track a specific branch; omit to use repo's default.
- Config: `github_token` now uses password field (masked in UI).

## 0.2.4
- Docs: repo-based install steps and add-on info links.
- Docker: set WORKDIR to /opt/clawdbot.
- Logs: stream gateway log file into add-on stdout.
- Docker: add ripgrep for faster log searches.

## 0.2.3
- Docs: repo-based install steps and add-on info links.
- Docker: set WORKDIR to /opt/clawdbot.
- Logs: stream gateway log file into add-on stdout.

## 0.2.2
- Add HA add-on repository layout and improved SIGUSR1 handling. (Removed in 0.2.17)
- Support pinning upstream refs and clean checkouts.

## 0.2.1
- Ensure gateway.mode=local on first boot.

## 0.2.0
- Initial Home Assistant add-on.
