# Operating a pull-managed host

## Where things live

| Path | What it is |
| --- | --- |
| `/var/lib/ansible-pull/unifi-os-server` | The checkout every run uses |
| `/etc/systemd/system/ansible-pull-unifi-os-server.service` | The run itself |
| `/etc/systemd/system/ansible-pull-unifi-os-server.timer` | The schedule |

Both units are templated by the playbook. Editing them by hand works until the
next pull overwrites them — change `group_vars/all.yml` and commit instead, or
set `uos_pull_manage_schedule: false` to take ownership of the schedule
yourself.

## Watching a run

```bash
systemctl list-timers ansible-pull-unifi-os-server.timer
systemctl status ansible-pull-unifi-os-server.service
journalctl -u ansible-pull-unifi-os-server.service -n 100
journalctl -u ansible-pull-unifi-os-server.service -f
```

## Running one now

```bash
sudo systemctl start ansible-pull-unifi-os-server.service
```

Or directly, which is easier to read while debugging:

```bash
sudo ansible-pull \
  --url https://github.com/treykee/ansible-pull-unifi-os-server.git \
  --directory /var/lib/ansible-pull/unifi-os-server \
  --inventory /var/lib/ansible-pull/unifi-os-server/inventory/hosts.yml \
  local.yml
```

Add `--check --diff` to see what a run would change without changing it.

## Running part of one

The plays are tagged, so a run can be narrowed:

```bash
# Just re-apply the schedule
sudo ansible-pull ... --tags schedule local.yml

# Just the role, leaving the timer alone
sudo ansible-pull ... --tags unifi local.yml
```

## Pausing

```bash
sudo systemctl disable --now ansible-pull-unifi-os-server.timer
```

The host stays as it is; nothing further is pulled. Re-enable with
`systemctl enable --now`, or by running `bootstrap.sh` again.

## Stopping altogether

```bash
sudo systemctl disable --now ansible-pull-unifi-os-server.timer
sudo rm /etc/systemd/system/ansible-pull-unifi-os-server.{service,timer}
sudo systemctl daemon-reload
sudo rm -rf /var/lib/ansible-pull/unifi-os-server
```

This leaves UniFi OS Server installed and running — it only stops managing it.
To remove the application as well, the installer provides `sudo uosserver-purge`,
which deletes UniFi OS Server and all of its data.

## When a run fails

The schedule is applied before the role, so a host with a failing role run
keeps pulling. Fix the cause here, commit, and the next timer firing picks it
up — you do not need access to the machine.

Two failures are worth recognising:

- **`Depsolve`/`conflicts with` from the package manager, or a failed
  assertion about podman.** The host does not meet the role's documented
  minimums. Check the role's README; Ubuntu 22.04 and Debian 12 ship a podman
  older than the 4.9.3 floor.
- **The service is killed at exactly `uos_pull_timeout_sec`.** A slow link and
  an ~800 MB installer. Raise it, or set it to `0` for no limit.

## Migrating a legacy UniFi Network Server (Raspberry Pi)

The role replaces a self-hosted UniFi Network Server on the same machine when
`unifi_os_server_migrate_legacy_network` is true (it is, in `group_vars`). The
automated part is safe to re-run; the restore at the end is manual because it
happens in the new console's setup.

### Before you start

1. **The Pi must be able to run UniFi OS Server at all.** It needs a 64-bit OS
   and podman 4.9.3 or later. On the Pi:

   ```bash
   uname -m                 # must print aarch64, not armv7l
   . /etc/os-release; echo "$PRETTY_NAME"
   apt-cache policy podman  # candidate must be >= 4.9.3
   free -m; df -h / /var/backups
   ```

   Raspberry Pi OS / Debian 12 (bookworm) ships podman 4.3 and fails the
   role's assertion; you need 64-bit Raspberry Pi OS based on Debian 13
   (trixie). 32-bit Raspberry Pi OS cannot run UniFi OS Server. The role
   asserts all of this before it touches the legacy controller, but it is
   better to know first. A Pi 4 or 5 with 4 GB+ and an SSD or A2/U3 card is
   the realistic floor.

2. **Take an image of the SD card or SSD.** The role never deletes anything,
   but this is the only rollback that also covers the OS.

3. **Update the legacy Network application** to its newest release, so the
   backup is as close as possible to the Network version inside UniFi OS
   Server. Restores only go forward.

4. **Take a fresh backup.** In the legacy console: Settings > System > Backups
   > Download. Pick a retention that includes statistics/history if you want
   them; a settings-only backup carries none. Copy it onto the Pi, e.g.
   `/root/unifi-before-uos.unf`, and set `unifi_os_server_legacy_backup_file`
   in `host_vars/localhost.yml` (or rely on an auto-backup under 24 hours old).

5. **Stop whatever applies the old role.** If `ansible-pull-unifi-network-server`
   runs from cron or a timer on the Pi, remove it. The masked `unifi` unit
   means it can no longer start the old controller, but it will fail noisily.

   ```bash
   sudo crontab -l | grep -i ansible-pull
   systemctl list-timers --all | grep -i ansible
   ```

### Run it

```bash
curl -fsSL https://raw.githubusercontent.com/treykee/ansible-pull-unifi-os-server/main/bootstrap.sh | sudo bash
```

The first pull runs in the foreground. The controller is down from "Stop the
legacy services" until UniFi OS Server is up — expect 10 to 30 minutes on a
Pi, most of it the archive and the container import. Devices keep passing
traffic meanwhile.

If anything from the stop onward fails, the run restarts the legacy services
as they were and exits non-zero. Fix the cause and run again; the archive from
the failed attempt is kept.

### Afterwards

```bash
sudo ls /var/backups/unifi-network-legacy/          # <timestamp>/ and MIGRATED
sudo cat /var/backups/unifi-network-legacy/*/README.txt
sudo uosserver status
```

1. Copy `RESTORE-THIS.unf` from the archive to your computer.
2. Open `https://<pi>:11443/`, sign in or create the owner, and **continue
   without restoring** in the wizard. Let Network install.
3. Network > Settings > Control Plane > Backups > **Restore**, upload the file.
4. Confirm sites, devices and clients are back and devices show online, then
   take a new backup from UniFi OS.
5. Update bookmarks and firewall rules: the console is on 11443, and the guest
   portal moves from 8843 to 8444.

### Rolling back

`README.txt` in the archive lists the exact commands for this host. In short:
stop and disable `uosserver`, unmask `unifi`, enable and start it. On a
pull-managed host, pause the timer or set
`unifi_os_server_migrate_legacy_network: false` first so the next pull does
not fight you.
