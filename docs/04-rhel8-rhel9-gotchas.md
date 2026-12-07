# 4. RHEL 8 / RHEL 9 gotchas that break cookbooks

Most "broken Chef scripts" on EL8/EL9 aren't Chef bugs. The cookbook assumes CentOS
6/7 behavior. This is the checklist, roughly in order of how often each one causes
breakage.

- [Platform detection](#platform-detection)
- [Packages and repos](#packages-and-repos)
- [Python](#python)
- [Time: ntpd → chrony](#time-ntpd--chrony)
- [Firewall: iptables → firewalld/nftables](#firewall-iptables--firewalldnftables)
- [Networking: network-scripts → NetworkManager](#networking-network-scripts--networkmanager)
- [Auth: authconfig → authselect](#auth-authconfig--authselect)
- [Services: SysV → systemd](#services-sysv--systemd)
- [SELinux](#selinux)
- [Containers: docker → podman](#containers-docker--podman)
- [Subscription / RHSM](#subscription--rhsm)
- [RHEL 9 deltas](#rhel-9-deltas)
  - [Crypto policies](#crypto-policies-rhel-9)
  - [SSH](#ssh-rhel-9)

---

## Platform detection

Old code often looks like this:

```ruby
if node['platform'] == 'centos'                          # false on RHEL/Rocky/Alma
if node['platform_version'] >= '7'                       # STRING comparison: '10' < '7'
if node['platform_version'].to_f == 7.0                  # 7.9 is not 7.0
case node['platform']; when 'redhat', 'centos' ...       # misses rocky/almalinux/oracle
```

Do this instead:

```ruby
if platform_family?('rhel')                               # RHEL, CentOS, Rocky, Alma, Oracle…
if node['platform_version'].to_i >= 8                     # integer major version
case node['platform_version'].to_i
when 8 then ...
when 9 then ...
end
```

`platform_family` is `rhel` for all the EL clones. `fedora` and `amazon` are separate
families.

## Packages and repos

`yum` on RHEL 8 is a symlink to `dnf`. In Chef, `package` automatically uses the
**`dnf_package`** provider on EL8+. `yum_package` still works but is routed to dnf.

| Breakage | Fix |
|---|---|
| `No candidate version available` for a package that exists on EL7 | It was renamed or dropped. Search with `dnf provides '*/binary'` or `dnf search`. See the table below. |
| Package lives in **CodeReady Builder** (`-devel` packages often do) | Enable the repo: `subscription-manager repos --enable codeready-builder-for-rhel-8-x86_64-rpms` (Rocky/Alma: `dnf config-manager --set-enabled powertools` on 8, `crb` on 9). |
| Wrong version from an **AppStream module** (nodejs, php, postgresql, ruby…) | Enable the stream first. There's no first-class `dnf_module` resource, so use a guarded `execute` (see below). |
| `yum-utils` missing / `yum-config-manager` gone | It's `dnf-plugins-core` / `dnf config-manager`. On EL8 the `yum-utils` name still works as an alias. |
| Old `yum` / `yum-epel` community cookbook breaks | Remove the dependency. Use the built-in `yum_repository` resource and install EPEL as below. |
| `yum_package` with `flush_cache` / `allow_downgrade` behaves differently | dnf semantics differ slightly. Test it, and prefer `package` with explicit versions. |
| `epel-release` URL hard-coded to `/7/` | Use `.../epel-release-latest-#{node['platform_version'].to_i}.noarch.rpm` |

Module streams:

```ruby
execute 'enable nodejs:20 module stream' do
  command 'dnf -y module enable nodejs:20'
  not_if "dnf -q module list --enabled nodejs 2>/dev/null | grep -q '^nodejs *20'"
end
package 'nodejs'
```

> **[RHEL 9]** ships the default version of each language/database as a normal
> package with no module to enable. Alternate versions are added as module streams
> during the release's life. A recipe that enables a stream that only existed on 8
> fails on 9. Check `dnf module list` on a real 9 box.

EPEL, the modern way:

```ruby
major = node['platform_version'].to_i
package 'epel-release' do
  source "https://dl.fedoraproject.org/pub/epel/epel-release-latest-#{major}.noarch.rpm"
  not_if 'rpm -q epel-release'
end
```

(Or mirror EPEL internally and declare it with `yum_repository`. Most companies do.)

### Commonly renamed/removed packages (EL7 → EL8)

| EL7 | EL8 / EL9 |
|---|---|
| `ntp`, `ntpdate` | `chrony` |
| `python`, `python-pip`, `python-devel` | `python3`, `python3-pip`, `python3-devel` (or `python39` etc. on 8) |
| `iptables-services` | still exists on 8 but deprecated; use `firewalld` |
| `network-scripts` (implicit) | separate `network-scripts` pkg on 8 (deprecated); **removed on 9** |
| `docker` | `podman`, `buildah`, `skopeo` (or Docker CE from Docker's repo) |
| `mysql`/`mysql-server` from base | `mariadb-server` or `mysql-server` (AppStream module) |
| `yum-utils` | `dnf-plugins-core` (alias still works on 8) |
| `authconfig` | `authselect` |
| `redhat-lsb-core` (`lsb_release`) | on 8, `redhat-lsb-core` (CRB); **gone on 9**. Read `/etc/os-release` |
| `sendmail` default | `postfix` |
| `policycoreutils-python` (for `semanage`) | `policycoreutils-python-utils` |
| `libselinux-python` | `python3-libselinux` |

## Python

**There is no `/usr/bin/python` on RHEL 8 or 9 by default.** Any `execute 'python ...'`,
`#!/usr/bin/python` script deployed by `cookbook_file`, or `pip install` fails.

```ruby
package 'python3'
execute 'python3 -m pip install --upgrade somepackage' ...
# If you truly need `python` to exist (prefer fixing the scripts):
execute 'alternatives --set python /usr/bin/python3' do
  not_if 'test "$(readlink -f /usr/bin/python)" = "$(readlink -f /usr/bin/python3)"'
end
```

The system `/usr/libexec/platform-python` (EL8) is for OS tools like dnf. **Don't build
on it.**

## Time: ntpd → chrony

`ntpd` is gone. Replace `package 'ntp'` + `service 'ntpd'` + `/etc/ntp.conf` with
`chrony`, `service 'chronyd'` and `/etc/chrony.conf`. Example in
[`rhel_baseline::time`](../examples/cookbooks/rhel_baseline/recipes/time.rb). Also remove
any `ntpdate` cron jobs.

## Firewall: iptables → firewalld/nftables

EL8 defaults to **firewalld** with the **nftables** backend. `iptables` still exists
but is `iptables-nft`, a compatibility layer. Typical breakages:

- `/etc/sysconfig/iptables` templates + `service 'iptables'`. That service needs
  `iptables-services` and conflicts with firewalld.
- `execute 'iptables -A ...'` rules that get wiped when firewalld reloads.
- The community `iptables` cookbook.

Pick **one** model, and prefer firewalld:

```ruby
service 'firewalld' do
  action [:enable, :start]
end

execute 'firewalld: allow https' do
  command 'firewall-cmd --permanent --add-service=https'
  not_if  'firewall-cmd --permanent --query-service=https'
  notifies :run, 'execute[firewalld reload]', :delayed
end

execute 'firewalld reload' do
  command 'firewall-cmd --reload'
  action :nothing
end
```

The community **`firewall`** cookbook also supports firewalld, if your org already uses
it. Full example: [`rhel_baseline::firewall`](../examples/cookbooks/rhel_baseline/recipes/firewall.rb).

## Networking: network-scripts → NetworkManager

- EL8: `/etc/sysconfig/network-scripts/ifcfg-*` still works **through NetworkManager**,
  but `service network restart` needs the deprecated `network-scripts` package.
  Templates that write ifcfg files then `notifies :restart, 'service[network]'` break.
  Use `nmcli connection reload && nmcli connection up IFACE` instead.
- **[RHEL 9]** `network-scripts` is removed. New connections use keyfiles in
  `/etc/NetworkManager/system-connections/`. ifcfg files are read but deprecated.
  Consider driving `nmcli` from guarded `execute` resources, or use the community
  NetworkManager tooling your org prefers.
- `/etc/resolv.conf` templates get overwritten by NetworkManager. Set DNS via nmcli
  (`ipv4.dns`) or `dns=none` in NetworkManager.conf.

## Auth: authconfig → authselect

`authconfig --enableldap ...` no longer exists. EL8 uses `authselect` profiles
(`sssd`, `winbind`, `minimal`):

```ruby
execute 'authselect sssd with mkhomedir' do
  command 'authselect select sssd with-mkhomedir --force'
  not_if  'authselect current | grep -q "Profile ID: sssd" && authselect current | grep -q with-mkhomedir'
end
```

Templates that overwrite `/etc/pam.d/system-auth` directly fight authselect, which owns
those files. Stop managing them by hand.

## Services: SysV → systemd

- `service` works fine on systemd. But `init_command`, `start_command`, `supports
  status: true` hacks, and `provider Chef::Provider::Service::Init::Redhat` should be
  removed.
- Cookbooks that deploy `/etc/init.d/foo` scripts should deploy a unit with
  `systemd_unit` instead:

```ruby
systemd_unit 'myapp.service' do
  content <<~UNIT
    [Unit]
    Description=My App
    After=network-online.target

    [Service]
    User=myapp
    ExecStart=/opt/myapp/bin/myapp
    Restart=on-failure

    [Install]
    WantedBy=multi-user.target
  UNIT
  action [:create, :enable, :start]
end
```

- `/etc/sysconfig/<service>` environment files still work if the unit file has
  `EnvironmentFile=`. Check that the unit actually reads the file you're templating.
- `chkconfig`/`service` CLIs in `execute` blocks: replace with `systemctl`, or better,
  the `service` resource.

## SELinux

Enforcing is the default, and RHEL 8/9 are less forgiving. Symptoms: Chef converges
fine, but the service fails or gets `Permission denied` on files Chef placed.

```bash
getenforce
sudo ausearch -m AVC -ts recent | audit2why
ls -Z /path/to/file
```

Fixes in Chef:

- **Chef 18+** has built-in `selinux_state`, `selinux_boolean`, `selinux_fcontext`,
  `selinux_port`, `selinux_module` and others. On older clients use the `selinux`
  community cookbook, but watch for name collisions when you upgrade.
- For files in non-standard paths, add an fcontext and restorecon:

```ruby
selinux_fcontext '/srv/www(/.*)?' do
  secontext 'httpd_sys_content_t'
end
```

- **Don't** "fix" things with `setenforce 0` in a recipe. Find out whether that's
  already been done: `grep -rn 'setenforce\|SELINUX=disabled' cookbooks/`.

## Containers: docker → podman

Red Hat doesn't ship Docker. A `package 'docker'` resource either fails or installs
`podman-docker` (a CLI shim). The `docker` community cookbook expects Docker CE from
Docker's own repo. Decide which you're supporting before changing anything.

## Subscription / RHSM

Real RHEL nodes need to be registered to get packages. Chef has built-in resources:

```ruby
rhsm_register 'register' do
  activation_key  node['rhsm']['activation_key']   # pull from a vault/secret, not plain attrs
  organization    node['rhsm']['org']
  auto_attach     false
end
rhsm_repo 'codeready-builder-for-rhel-8-x86_64-rpms'
```

`No candidate version` on *real RHEL only* (but fine on Rocky/Alma in Test Kitchen)
usually means the node isn't registered or the repo isn't enabled: `subscription-manager
status`, `subscription-manager repos --list-enabled`.

---

## RHEL 9 deltas

Everything above applies. On top of it:

### Crypto policies (RHEL 9)

The `DEFAULT` system-wide crypto policy **rejects SHA-1 signatures**. This breaks:

- **Chef Server/Automate certs** (or internal CA chains) signed with SHA-1, giving
  `certificate verify failed`.
- **Old RPM GPG keys / repo metadata** signed with SHA-1, giving `Signature not
  supported. Hash algorithm SHA1 not available` on install.
- **SSH** to old devices using `ssh-rsa` (SHA-1) host key signatures.

The real fix is to reissue certs and keys with SHA-256+. As a **temporary** workaround,
on a host where you've accepted the risk:

```bash
update-crypto-policies --show
sudo update-crypto-policies --set DEFAULT:SHA1     # then reboot / restart services
```

### SSH (RHEL 9)

- `PermitRootLogin` defaults to `prohibit-password`. Scripts that push passwords as
  root stop working.
- `/etc/ssh/sshd_config` has `Include /etc/ssh/sshd_config.d/*.conf` **at the top**,
  and ships `50-redhat.conf`. For sshd, **the first value read wins**. A cookbook that
  appends to the bottom of `sshd_config` gets silently ignored. Use a drop-in with a
  lower number (e.g. `40-chef.conf`). On RHEL 8 there's no Include line by default.
  See [`rhel_baseline::ssh`](../examples/cookbooks/rhel_baseline/recipes/ssh.rb), which
  handles both.
- `scp` uses the SFTP protocol by default, so ancient scp-only targets can fail.

### Other RHEL 9 removals worth knowing

- `network-scripts` (see above), `redhat-lsb-core`, `python2` entirely,
  `iptables-legacy` (only `iptables-nft`).
- Python is 3.9 by default.
- `/etc/sysconfig/` files for some services have moved into systemd drop-ins.
- Chef Infra Client: use **17.10+ / 18.x** on RHEL 9. Older clients may misdetect the
  platform or lack provider support.
