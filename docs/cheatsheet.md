# Cheat sheet

## On a node

```bash
chef-client --version
sudo chef-client                              # normal run
sudo chef-client -l debug                     # verbose
sudo chef-client --why-run                    # dry-run (approximate)
sudo chef-client -o 'recipe[cb::recipe]'      # one-off run list override (not saved)
sudo chef-client -z -o 'recipe[cb]'           # local mode (no server), needs cookbooks in ./cookbooks
sudo cat /var/chef/cache/chef-stacktrace.out  # last failure backtrace
sudo chef-shell -z                            # REPL with node loaded
ohai platform platform_family platform_version
cat /etc/chef/client.rb
systemctl list-timers | grep chef; crontab -l
```

## From a workstation

```bash
knife status                                  # last check-in per node
knife node show NODE -l -F json               # full node object
knife node show NODE -a run_list -a chef_environment -a policy_name -a policy_group
knife search node 'platform_family:rhel AND platform_version:8*' -i
knife ssh 'name:web*' 'sudo chef-client' -x USER          # run on many nodes (careful!)
knife cookbook list
knife cookbook show COOKBOOK                  # versions on server
knife cookbook download COOKBOOK VERSION
knife cookbook upload COOKBOOK                # old-style workflow
knife role show ROLE; knife environment show ENV
knife data bag show BAG ITEM [--secret-file F]
knife ssl fetch; knife ssl check
```

## Policyfiles

```bash
chef install                    # resolve -> Policyfile.lock.json
chef update                     # re-resolve deps
chef push GROUP                 # upload lock + cookbooks to policy group
chef show-policy [NAME]
chef diff GROUP1...GROUP2
```

## Cookbook development

```bash
chef generate cookbook mycb     # scaffold (cinc generate ...)
cookstyle [-a]
chef exec rspec
kitchen list | create | converge | login | verify | destroy | test
```

## Recipe snippets

```ruby
# Platform branching
if platform_family?('rhel') && node['platform_version'].to_i >= 9
  # ...
end

# Guards
execute 'thing' do
  command  '/usr/bin/do-thing'
  not_if   'test -f /etc/thing.done'        # string = shell; block = Ruby
  only_if  { ::File.exist?('/usr/bin/do-thing') }
  creates  '/etc/thing.done'                # shorthand guard
end

# Notifications
template '/etc/app.conf' do
  source 'app.conf.erb'
  notifies :restart, 'service[app]', :delayed      # or :immediately
end
service 'app' do
  action [:enable, :start]
end

# Lazy evaluation (value computed at converge time)
file '/etc/motd' do
  content lazy { "Built #{::File.read('/etc/build-id').strip}\n" }
end

# Validate config before installing it
template '/etc/sudoers.d/ops' do
  source 'ops.erb'
  mode   '0440'
  verify 'visudo -cf %{path}'
end

# Encrypted data bag / secrets
creds = data_bag_item('secrets', 'db', Chef::EncryptedDataBagItem.load_secret('/etc/chef/encrypted_data_bag_secret'))
```

## Paths

| Path | What |
|---|---|
| `/etc/chef/client.rb` | client config |
| `/etc/chef/client.pem` | node's API key |
| `/etc/chef/trusted_certs/` | extra CA/server certs |
| `/var/chef/cache/` | cookbooks cache, stacktrace, backups |
| `/var/log/chef/client.log` | log (only if `log_location` set) |
| `/opt/chef/` | omnibus install incl. embedded Ruby |
| `~/.chef/credentials` | workstation knife config |

## RHEL 8/9 one-liners

```bash
dnf provides '*/bin/foo'               # which package ships a binary
dnf module list --enabled
subscription-manager repos --list-enabled
update-crypto-policies --show
ausearch -m AVC -ts recent | audit2why
sshd -T | grep -i permitroot           # effective sshd config
firewall-cmd --list-all
nmcli connection show
authselect current
```
