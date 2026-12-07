# rhel_baseline (example cookbook)

A small reference cookbook showing modern Chef Infra patterns on the RHEL 8/9 family.
**Copy the patterns, not necessarily the cookbook.**

| Recipe | What it shows |
|---|---|
| `default` | Platform guard with `platform_family?` + integer major version; multi-package install in one dnf transaction |
| `time` | chrony instead of ntpd; template + delayed restart |
| `firewall` | firewalld rules made idempotent with `--query-*` guards; a single delayed reload |
| `ssh` | Drop-in config that works on both RHEL 8 (no Include by default) and RHEL 9 (first-value-wins with `50-redhat.conf`); `sshd -t` validation before restart |

## Attributes

See [`attributes/default.rb`](attributes/default.rb). All `node.default`, so override
them freely.

## Testing

```bash
cookstyle
chef exec rspec                                  # ChefSpec unit tests
kitchen test                                     # Vagrant VMs (AlmaLinux 8 + 9)
KITCHEN_YAML=kitchen.dokken.yml kitchen test     # containers (firewall disabled)
```

> These files are a template. They haven't been run against your specific Chef
> version or Test Kitchen drivers, so expect to adjust box/image names and the
> Chef `product_version` to match your environment.
