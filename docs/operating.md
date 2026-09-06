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
