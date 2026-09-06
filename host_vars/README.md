# host_vars

Per-machine overrides for a fleet that shares this repository. A file here is
named for the inventory hostname, which for a pull is `localhost`:

```yaml
# host_vars/localhost.yml
unifi_os_server_version: "5.1.37"
unifi_os_server_console_users:
  - trey
```

That is deliberately awkward for a fleet, because every host is `localhost` to
itself. When machines genuinely need to differ, give each one its own playbook
instead: `ansible-pull` looks for `<fqdn>.yml`, then `<short-hostname>.yml`,
before falling back to `local.yml`, so a file named `uos-01.yml` beside
`local.yml` is picked up automatically on the host called `uos-01`.
