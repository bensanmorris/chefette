#
# Cookbook:: rhel_baseline
# Recipe:: firewall
#
# firewalld (nftables backend) is the RHEL 8+ default. Each rule is guarded
# by a --query so the recipe is idempotent, and firewalld reloads once at the end.
#
service 'firewalld' do
  action [:enable, :start]
end

node['rhel_baseline']['firewall']['services'].each do |svc|
  execute "firewalld: allow service #{svc}" do
    command  "firewall-cmd --permanent --add-service=#{svc}"
    not_if   "firewall-cmd --permanent --query-service=#{svc}"
    notifies :run, 'execute[firewalld reload]', :delayed
  end
end

node['rhel_baseline']['firewall']['ports'].each do |port|
  execute "firewalld: allow port #{port}" do
    command  "firewall-cmd --permanent --add-port=#{port}"
    not_if   "firewall-cmd --permanent --query-port=#{port}"
    notifies :run, 'execute[firewalld reload]', :delayed
  end
end

execute 'firewalld reload' do
  command 'firewall-cmd --reload'
  action  :nothing
end
