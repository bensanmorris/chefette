# 2. Setting up a workstation on RHEL 8

The goal is a machine where you can lint, test and upload cookbooks. It can be your
laptop, a jump host, or a RHEL 8 VM.

## Install Chef Workstation (or Cinc Workstation)

> **verify:** download URLs and licence-key requirements change. Check
> <https://docs.chef.io/workstation/install_workstation/> or
> <https://cinc.sh/start/workstation/> for the current method.

**Option A: Chef Workstation RPM (Progress, licensed).**
Download the EL8 RPM from the Chef downloads page and install it:

```bash
sudo dnf install ./chef-workstation-*.el8.x86_64.rpm
chef -v
```

**Option B: Cinc Workstation (free community build).**

```bash
curl -L https://omnitruck.cinc.sh/install.sh | sudo bash -s -- -P cinc-workstation
cinc -v
```

The commands become `cinc`, `cinc-client`, `cinc-auditor` (InSpec). `knife`, `kitchen`
and `cookstyle` keep their names.

**Use the same major version as the nodes.** Check what the fleet runs
(`chef-client --version` on a node) and match its major version. A Workstation that's
much newer than the clients can make Cookstyle suggest changes that old clients can't run.

### Use the embedded Ruby, not system Ruby

```bash
echo 'eval "$(chef shell-init bash)"' >> ~/.bashrc     # or: cinc shell-init bash
source ~/.bashrc
which ruby     # should be /opt/chef-workstation/embedded/bin/ruby
```

## Talk to your Chef Server (`knife`)

Get from your Chef admin:

- the Chef Server URL, e.g. `https://chef.example.com/organizations/myorg`
- your user name and **your user key** (`USER.pem`), or ask them to create one

Create `~/.chef/credentials`:

```toml
[default]
client_name     = "jdoe"
client_key      = "/home/jdoe/.chef/jdoe.pem"
chef_server_url = "https://chef.example.com/organizations/myorg"
```

```bash
chmod 600 ~/.chef/jdoe.pem
knife ssl fetch     # trust the server's self-signed cert (check its fingerprint!)
knife ssl check
knife node list | head
knife status        # last check-in time per node: spot stale/broken nodes
```

`knife ssl fetch` puts certs into `~/.chef/trusted_certs/`. On RHEL 9, an old Chef
Server cert signed with SHA-1 can fail here. See
[04-rhel8-rhel9-gotchas.md](04-rhel8-rhel9-gotchas.md#crypto-policies-rhel-9).

## Get the cookbooks

Your cookbooks are hopefully in Git. If not, pull what the server has:

```bash
knife cookbook list
knife cookbook download COOKBOOK VERSION -d ./from-server
# Policyfile shops:
chef show-policy                  # list policies and the cookbook revisions per group
```

**If Git and the Chef Server disagree, the server is the truth for what's running.**
Diff what the server has against Git before you start editing.

## A test target

You need disposable RHEL 8 (and 9) machines.

| Option | Pros | Cons |
|---|---|---|
| `kitchen-dokken` (Docker containers) | Fast. Good for most recipe logic. | Needs Docker (Podman's Docker-compatible socket is hit-and-miss). No real kernel, so firewalld, SELinux and sysctl don't behave like a real host. |
| `kitchen-vagrant` with libvirt/VirtualBox | Real VM, so SELinux, firewalld and systemd all work. | Slower. Needs a box (`bento/almalinux-8`, `bento/rockylinux-8`, or an internal RHEL box). |
| A cloud driver (`kitchen-ec2`, `kitchen-azurerm`, `kitchen-vsphere`…) | Closest to prod. Can use official RHEL images. | Costs money, needs credentials. |
| A spare VM + `chef-client -z` (local mode) | Zero setup | Manual, so easy to forget to reset the VM. |

AlmaLinux or Rocky are fine stand-ins for RHEL in tests. Test on real RHEL only for
things involving `subscription-manager`, RHSM repos or Red Hat-only packages.

## Editor

VS Code with the **Chef Infra** extension gives you snippets and Cookstyle in the editor.
Any editor with RuboCop support works.
