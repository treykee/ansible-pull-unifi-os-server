# ansible-pull: UniFi OS Server

Everything a machine needs to install and then keep
[treykee.unifi_os_server](https://github.com/treykee/ansible-role-unifi-os-server)
converged by pulling this repository, rather than by being pushed to from a
control node.

In pull mode there is no control node. Each host clones this repository on a
schedule and runs the playbook against itself, which suits a UniFi OS Server
box well: it is usually a single appliance-like machine, often behind NAT,
that nobody wants to keep an inventory entry and SSH key for.

## Quick start

On the host that should run UniFi OS Server:

```bash
curl -fsSL https://raw.githubusercontent.com/treykee/ansible-pull-unifi-os-server/main/bootstrap.sh | sudo bash
```

That installs `git` and `ansible-core`, clones this repository to
`/var/lib/ansible-pull/unifi-os-server`, and performs the first pull. The first
pull installs the systemd timer that performs every pull after it, so
`bootstrap.sh` is a one-time step.

Piping a URL into a root shell deserves a look first. From a checkout:

```bash
git clone https://github.com/treykee/ansible-pull-unifi-os-server.git
sudo ./ansible-pull-unifi-os-server/bootstrap.sh
```

Verify afterwards:

```bash
systemctl list-timers ansible-pull-unifi-os-server.timer
journalctl -u ansible-pull-unifi-os-server.service -n 50
sudo uosserver status
```

## Before you use this as-is

Two values in this repository are placeholders that only you can fill in:

- `requirements.yml` points at the role's git URL.
- `uos_pull_repo_url` in `group_vars/all.yml` points at **this** repository,
  and is what the templated systemd unit pulls from. If you fork or rename,
  change it, or every scheduled run will keep pulling the original.

Both currently assume `github.com/treykee`.

## What a pull does

`ansible-pull` checks this repository out and then looks for `<fqdn>.yml`, then
`<hostname>.yml`, and finally `local.yml`. Three plays run, in this order:

1. **Dependencies.** `ansible-pull` has no galaxy support of its own — it
   checks out a repository and runs a playbook, nothing more — so `local.yml`
   installs `requirements.yml` itself, into `roles/` and `collections/` beside
   the playbook.
2. **Schedule.** The systemd service and timer are templated from
   `templates/`, making the checkout self-scheduling. This runs *before* the
   role so that a host whose role run is failing still keeps pulling, and can
   therefore be repaired by a later commit here.
3. **The role.** Included dynamically with `include_role`, because the role is
   installed by play 1 of the same run and so does not exist when the playbook
   is parsed.

## Configuration

`group_vars/all.yml` holds both the pull settings and the role variables.

| Variable | Default | Purpose |
| --- | --- | --- |
| `uos_pull_repo_url` | this repository | What the timer pulls from |
| `uos_pull_branch` | `main` | Branch, tag or commit to check out |
| `uos_pull_checkout_dir` | `/var/lib/ansible-pull/unifi-os-server` | Where the checkout lives |
| `uos_pull_manage_schedule` | `true` | Whether this repo owns its own timer |
| `uos_pull_on_calendar` | `*-*-* 03:00:00` | systemd `OnCalendar` expression |
| `uos_pull_randomized_delay_sec` | `3600` | Jitter, so a fleet does not sync up |
| `uos_pull_timeout_sec` | `3600` | Per-run limit; `0` means none |
| `uos_pull_only_if_changed` | `false` | Run only when the checkout changed |
| `uos_pull_host_vars_file` | `/etc/ansible-pull/unifi-os-server.yml` | Root-only file for host values and secrets |
| `uos_pull_reverse_proxy_enabled` | `false` | Serve the console on 443 via nginx + ZeroSSL |
| `uos_pull_console_hostname` | `""` | Name on the certificate; set in the host file |

Role variables are documented in the
[role's README](https://github.com/treykee/ansible-role-unifi-os-server); the
ones worth deciding deliberately for an unattended host are listed with
comments in `group_vars/all.yml`.

For one machine in a fleet, add `host_vars/<hostname>.yml`, or give it its own
`<hostname>.yml` playbook beside `local.yml` — `ansible-pull` prefers that over
`local.yml` automatically.

### Two decisions worth making on purpose

**Pin the role.** `requirements.yml` tracks the role's `main` branch. On
anything you care about, change `version:` to a tag so an unreviewed upstream
commit cannot be installed by tonight's timer.

**Pin the release, or don't.** `unifi_os_server_version: latest` re-resolves
against the Ubiquiti firmware API on every run, so a new UniFi OS Server build
is installed the next time the timer fires. That is either the point of running
a pull or a surprise upgrade of a device on your network, depending on the
machine. Set an exact version to make upgrades a commit here instead.

### Replacing a legacy UniFi Network Server

Pulled onto a machine still running the old Java/MongoDB controller, the first
run archives it, masks it and installs UniFi OS Server in its place; you then
restore its `.unf` in the new console. It will not start without a recent
backup on the host. The runbook is in
[docs/operating.md](docs/operating.md#migrating-a-legacy-unifi-network-server-raspberry-pi).

### Console on 443 with a real certificate

Optionally, nginx serves the console on port 443 with a ZeroSSL certificate
obtained through Cloudflare DNS, renewed by the nightly pull. It is off by
default and configured entirely in the host's private settings file, so no
hostname or credential is ever committed here. See
[docs/operating.md](docs/operating.md#serving-the-console-on-443-with-a-zerossl-certificate).

## Working on this repository

Open the repo in the devcontainer; `postCreateCommand` installs the Python
toolchain, fetches `requirements.yml` into the checkout the same way a managed
host does, and runs a Podman preflight. Then:

```console
make setup     # the same, by hand
make lint      # yamllint + ansible-lint
make syntax    # install requirements.yml, then parse local.yml
make check     # dry-run pull against this machine
make deps      # just fetch the role and collections
make clean     # remove them again
```

`roles/` and `collections/` are fetched artifacts and are gitignored; a pull
reinstalls them every run.

### SSH in the devcontainer

Clones go out over SSH. `postCreateCommand` runs
`.devcontainer/ssh-from-host.sh`, which mirrors the host's `~/.ssh` — mounted
read-only at `/mnt/host-ssh`, so a container can never write back to it. The
config is copied verbatim apart from `IdentityAgent`, repointed at the forwarded
agent, and `known_hosts` is copied and extended with GitHub's host keys, each
one checked against GitHub's published fingerprints before it is trusted. Git is
then set to rewrite `https://github.com/` to `git@github.com:`, so the https
`src:` in `requirements.yml` — the URL a managed host pulls with — is fetched
over SSH here without that file having to differ between the two.

No private key is copied or mounted. Keys stay in an SSH agent on the host —
typically the one built into your preferred secrets manager — and only
signatures ever cross into the container. A macOS agent socket cannot be
bind-mounted either: a podman machine cannot connect to a unix socket shared in
over virtiofs. The agent arrives through the Dev Containers extension's SSH
agent forwarding, which forwards whichever agent the host's `SSH_AUTH_SOCK`
names. On macOS that variable defaults to an empty launchd agent, so point it
at your agent's socket before VS Code starts:

```console
launchctl setenv SSH_AUTH_SOCK "/path/to/your/agent.sock"
```

Your secrets manager documents its agent's socket path. Unlock it before the
first clone: many agents list public keys while locked but sign only once
unlocked, and may raise an approval prompt on the host. `postCreateCommand`
prints the forwarded keys, so a container that came up without an agent says so
instead of failing later at a clone.

## Requirements

The role's own requirements apply — x86-64 or arm64, systemd, glibc 2.31+,
podman 4.9.3+, 2 GB RAM, 10 GB free — and are asserted before installation.
Debian 13 and Ubuntu 24.04 satisfy the podman floor from their own
repositories; Ubuntu 22.04 and Debian 12 do not.

`bootstrap.sh` needs `apt-get`, `dnf` or `yum`, and installs only `git` and
`ansible-core`. The role installs everything else.

## License

MIT
