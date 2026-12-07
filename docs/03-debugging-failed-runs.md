# 3. Debugging a failed Chef run

A repeatable process. Run [`scripts/chef-triage.sh`](../scripts/chef-triage.sh) first
on the node (it's read-only) to collect most of this in one go.

## Step 0: is it failing, or not running at all?

"Broken Chef" falls into one of two cases:

**A. Chef runs but fails.** The node reports in, then errors. Go to step 1.

**B. Chef isn't running.** Check:

```bash
knife status | sort -k1 -n            # from workstation: who hasn't checked in?
# on the node:
systemctl list-timers | grep -i chef  # systemd timer (modern)
systemctl status chef-client          # systemd service (daemon mode)
crontab -l; ls /etc/cron.d/ | grep -i chef   # cron (very common in old setups)
journalctl -u chef-client --since "2 days ago"
ls -l /var/chef/cache/*.pid /var/chef/cache/chef-client-running.pid 2>/dev/null  # stale lock?
```

Common causes of case B on RHEL 8 and 9:

- **The init script/daemon setup was for EL6.** `/etc/init.d/chef-client` is no longer
  honored the same way. Use the built-in `chef_client_systemd_timer` resource
  (Chef 16+) or the `chef-client` cookbook's systemd recipe.
- **The client key was deleted or rotated** (`/etc/chef/client.pem`), or someone ran
  `knife node delete`/`knife client delete`. You'll see `401 Unauthorized`.
- **SSL** to the Chef Server fails (see below).
- **The Chef Infra Client is too old for the OS.** Chef < 15 on RHEL 8 and Chef < 17
  on RHEL 9 are asking for trouble.

## Step 1: get the error

```bash
sudo cat /var/chef/cache/chef-stacktrace.out          # Ruby backtrace of last failure
sudo tail -200 /var/log/chef/client.log 2>/dev/null   # if log_location is set in client.rb
sudo journalctl -u chef-client -n 300                 # if running from systemd
```

Or reproduce it interactively, which is usually best:

```bash
sudo chef-client -l info                     # normal run, more output
sudo chef-client -l debug 2>&1 | tee /tmp/chef-debug.log
```

## Step 2: read the error properly

A Chef failure looks like this. **The useful parts are labelled:**

```
================================================================================
Error executing action `install` on resource 'yum_package[ntp]'   <-- (1) WHAT failed
================================================================================

Chef::Exceptions::Package
-------------------------
No candidate version available for ntp                             <-- (2) WHY

Resource Declaration:
---------------------
# In /var/chef/cache/cookbooks/base/recipes/time.rb                <-- (3) WHERE

 12: package 'ntp' do
 13:   action :install
 14: end

Compiled Resource:
------------------
...                                                                <-- (4) all properties after attribute evaluation

System Info:
------------
chef_version=18.x  platform=redhat  platform_version=8.10 ...     <-- (5) context
```

The example above is the classic: `ntp` doesn't exist on RHEL 8 (it's `chrony`).

If the error happens **before** any resource runs (`Recipe Compile Error`,
`NoMethodError`, `undefined method ... for nil:NilClass`), the problem is plain Ruby in
a recipe or attributes file, often a missing attribute or a deprecated API. The trace
points at the file and line.

## Step 3: classify it

| Symptom | Likely cause | Where to look |
|---|---|---|
| `No candidate version available for X` | Package renamed/removed on EL8/9, or repo not enabled | [doc 4: packages](04-rhel8-rhel9-gotchas.md#packages-and-repos) |
| `Expected process to exit with [0], but received '1'` on an `execute` | A shell command that changed or doesn't exist (`python`, `iptables`, `authconfig`, `service`…) | Run the command by hand on the node |
| `undefined method 'set' for #<Chef::Node>` | `node.set` removed | [doc 5](05-modernizing-cookbooks.md) |
| `Chef::Exceptions::ImmutableAttributeModification` | Writing via `node['x'] = ...` | [doc 5](05-modernizing-cookbooks.md) |
| `Cannot find a resource for X on redhat version 8` | Custom resource lacks `provides`, or a cookbook dependency isn't loaded | `metadata.rb` `depends`; the resource file |
| `Cookbook X depends on cookbook Y version constraint..` / `412 Precondition Failed` | Dependency resolution or version pin conflict | Environment pins, `Berksfile.lock` / `Policyfile.lock.json` |
| `SSL Validation failure` / `certificate verify failed` | Chef Server cert, trusted_certs, RHEL 9 SHA-1 policy | `knife ssl check`, `/etc/chef/trusted_certs` |
| `401 Unauthorized` | Client key mismatch | Re-bootstrap node or re-register client |
| Service starts then fails | Config file template uses old syntax or old paths | `journalctl -u SERVICE` on the node |
| SELinux denials, service can't read files | File in non-default path, wrong context | `ausearch -m AVC -ts recent`, [doc 4: SELinux](04-rhel8-rhel9-gotchas.md#selinux) |
| Works on 8, fails on 9 | Crypto policy, removed packages, network-scripts, `PermitRootLogin` default | [doc 4: RHEL 9](04-rhel8-rhel9-gotchas.md#rhel-9-deltas) |

## Step 4: narrow it down safely

```bash
# What WOULD change, without changing it (not 100% accurate: guards that depend
# on earlier resources' side-effects can mislead):
sudo chef-client --why-run

# Run just one recipe instead of the full run list (doesn't save the run list):
sudo chef-client -o 'recipe[base::time]'

# Interactive Ruby with the node loaded: inspect attributes, try resources:
sudo chef-shell -z          # local mode
chef (18.x)> node['platform_version']
chef (18.x)> node['base']['ntp_servers']
chef (18.x)> attributes_mode   # explore attributes interactively

# Where did an attribute's value come from (which precedence level / file)?
# Chef 12+ keeps a precedence trail:
sudo chef-shell -z
chef > node.debug_value('base', 'ntp_servers')

# Node facts that recipes branch on:
ohai platform platform_family platform_version
```

From the workstation:

```bash
knife node show NODE -l -F json | less       # full node object incl. last run's automatic attrs
knife node show NODE -a run_list -a chef_environment -a policy_name -a policy_group
knife search node 'platform_version:8* AND chef_environment:prod' -a ohai_time
```

## Step 5: fix, test, ship

1. Fix on a branch. Run `cookstyle` and `chefspec` (if the cookbook has specs).
2. `kitchen converge` on an EL8 (and EL9) image, then `kitchen verify`. Run converge
   twice: a well-behaved cookbook changes **0 resources** on the second run.
3. **Bump the version in `metadata.rb`.** The Chef Server refuses to overwrite a
   frozen version, and nodes cache by version.
4. Ship through your normal pipeline (`knife cookbook upload`, `berks upload`, or
   `chef install && chef push GROUP`).
5. Trigger a run on one canary node (`sudo chef-client`) before the rest of the fleet
   picks it up.

## Useful client.rb settings while debugging

`/etc/chef/client.rb` (note what you change, and revert it afterwards):

```ruby
log_level        :info
log_location     '/var/log/chef/client.log'
# Keep a copy of every file Chef replaces:
file_backup_path '/var/chef/backup'
file_cache_path  '/var/chef/cache'
```
