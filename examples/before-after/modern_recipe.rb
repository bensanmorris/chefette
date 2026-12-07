#
# AFTER: the same intent as legacy_recipe.rb, written for Chef Infra Client 17/18
# on the RHEL 8/9 family. Numbers refer to the problems in legacy_recipe.rb.
#
# Attributes that this recipe expects (put them in attributes/default.rb):
#   default['base']['ntp_servers'] = %w(0.pool.ntp.org 1.pool.ntp.org)
#   default['base']['open_services'] = %w(ssh https)
#

# (1)(2) Match the whole EL family, compare major version as an integer.
return unless platform_family?('rhel') && node['platform_version'].to_i >= 8

el_major = node['platform_version'].to_i

# (3) No node.set: values come from attributes/default.rb (node.default).

# (4)(5)(6) Correct package names for EL8+. One dnf transaction.
package 'base packages' do
  package_name %w(chrony python3 python3-pip policycoreutils-python-utils firewalld)
end

# (7) EPEL for the running major version.
package 'epel-release' do
  source "https://dl.fedoraproject.org/pub/epel/epel-release-latest-#{el_major}.noarch.rpm"
  not_if 'rpm -q epel-release'
end

# (4) chrony replaces ntpd.
template '/etc/chrony.conf' do
  source 'chrony.conf.erb'
  variables(servers: node['base']['ntp_servers'])
  notifies :restart, 'service[chronyd]', :delayed
end

service 'chronyd' do # (8) no `supports` needed with systemd
  action [:enable, :start]
end

# (9) firewalld, idempotently, with a single reload at the end.
service 'firewalld' do
  action [:enable, :start]
end

node['base']['open_services'].each do |svc|
  execute "firewalld allow #{svc}" do
    command "firewall-cmd --permanent --add-service=#{svc}"
    not_if  "firewall-cmd --permanent --query-service=#{svc}"
    notifies :run, 'execute[firewalld reload]', :delayed
  end
end

execute 'firewalld reload' do
  command 'firewall-cmd --reload'
  action :nothing
end

# (10) sshd drop-in that sorts BEFORE RHEL 9's 50-redhat.conf, validated before restart.
#      On RHEL 8 there is no Include line by default, so add one at the top.
directory '/etc/ssh/sshd_config.d' do
  mode '0755'
end

execute 'sshd_config: add Include for drop-ins (EL8)' do
  command "sed -i '1i Include /etc/ssh/sshd_config.d/*.conf' /etc/ssh/sshd_config"
  not_if  "grep -q '^Include /etc/ssh/sshd_config.d/' /etc/ssh/sshd_config"
  notifies :run, 'execute[validate sshd config]', :immediately
end

file '/etc/ssh/sshd_config.d/40-chef.conf' do
  content "# Managed by Chef\nPermitRootLogin no\n"
  mode    '0600'
  notifies :run, 'execute[validate sshd config]', :immediately
end

execute 'validate sshd config' do
  command 'sshd -t'
  action  :nothing
  notifies :restart, 'service[sshd]', :delayed
end

service 'sshd' do
  action [:enable, :start]
end

# (11) authselect replaces authconfig.
package 'base auth packages' do
  package_name %w(sssd oddjob-mkhomedir authselect)
end

execute 'authselect sssd with-mkhomedir' do
  command 'authselect select sssd with-mkhomedir --force'
  not_if  'authselect current | grep -q "Profile ID: sssd" && authselect current | grep -q with-mkhomedir'
end

# (12) Don't restart "network". Reload NetworkManager profiles if you templated any:
execute 'nmcli connection reload' do
  action :nothing # notify this from whatever template writes connection files
end
