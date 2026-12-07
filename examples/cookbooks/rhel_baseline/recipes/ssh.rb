#
# Cookbook:: rhel_baseline
# Recipe:: ssh
#
# sshd uses the FIRST value it reads for most keywords.
#
#  - RHEL 9: sshd_config starts with `Include /etc/ssh/sshd_config.d/*.conf`
#    and ships 50-redhat.conf. Our 40-chef.conf sorts before it, so it wins.
#  - RHEL 8: there is no Include line by default, so we add one at the top.
#
# The config is validated with `sshd -t` before sshd is restarted, so a bad
# template can't lock you out.
#
directory '/etc/ssh/sshd_config.d' do
  owner 'root'
  group 'root'
  mode  '0755'
end

execute 'sshd_config: include drop-in directory' do
  command  "sed -i '1i Include /etc/ssh/sshd_config.d/*.conf' /etc/ssh/sshd_config"
  not_if   "grep -q '^Include /etc/ssh/sshd_config.d/' /etc/ssh/sshd_config"
  notifies :run, 'execute[validate sshd config]', :immediately
end

template '/etc/ssh/sshd_config.d/40-chef.conf' do
  source 'sshd_chef.conf.erb'
  owner  'root'
  group  'root'
  mode   '0600'
  variables(
    permit_root_login:       node['rhel_baseline']['ssh']['permit_root_login'],
    password_authentication: node['rhel_baseline']['ssh']['password_authentication']
  )
  notifies :run, 'execute[validate sshd config]', :immediately
end

execute 'validate sshd config' do
  command  '/usr/sbin/sshd -t'
  action   :nothing
  notifies :restart, 'service[sshd]', :delayed
end

service 'sshd' do
  action [:enable, :start]
end
