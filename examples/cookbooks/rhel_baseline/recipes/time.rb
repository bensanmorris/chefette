#
# Cookbook:: rhel_baseline
# Recipe:: time
#
# chrony replaces ntpd on RHEL 8+.
#
template '/etc/chrony.conf' do
  source 'chrony.conf.erb'
  owner  'root'
  group  'root'
  mode   '0644'
  variables(servers: node['rhel_baseline']['ntp_servers'])
  notifies :restart, 'service[chronyd]', :delayed
end

service 'chronyd' do
  action [:enable, :start]
end
