#
# BEFORE: a typical "base" recipe written for CentOS 6/7 and Chef 11/12.
# Every numbered comment marks something that breaks (or silently misbehaves)
# on RHEL 8/9 with a modern Chef Infra Client. See modern_recipe.rb for the fix.
#
# DO NOT USE THIS FILE. It is deliberately broken.
#

# (1) Only matches CentOS; RHEL/Rocky/Alma fall through.
# (2) String comparison: '10' >= '7' is false.
if node['platform'] == 'centos' && node['platform_version'] >= '7'

  # (3) node.set was removed in Chef 14 -> NoMethodError at compile time.
  node.set['base']['ntp_server'] = 'pool.ntp.org'

  # (4) ntp/ntpdate do not exist on EL8+  -> "No candidate version available".
  # (5) python (2) does not exist on EL8+.
  # (6) policycoreutils-python was renamed policycoreutils-python-utils.
  %w(ntp ntpdate python python-pip policycoreutils-python iptables-services).each do |pkg|
    yum_package pkg do
      action :install
    end
  end

  # (7) Hard-coded EL7 EPEL URL.
  execute 'install epel' do
    command 'rpm -Uvh https://dl.fedoraproject.org/pub/epel/epel-release-latest-7.noarch.rpm'
    not_if 'rpm -q epel-release'
  end

  template '/etc/ntp.conf' do
    source 'ntp.conf.erb'
    notifies :restart, 'service[ntpd]'
  end

  service 'ntpd' do
    supports status: true, restart: true   # (8) obsolete, harmless noise
    action [:enable, :start]
  end

  # (9) iptables service conflicts with firewalld (the EL8 default),
  #     and raw rules are lost when firewalld reloads.
  execute 'open https' do
    command 'iptables -I INPUT -p tcp --dport 443 -j ACCEPT && service iptables save'
    not_if 'iptables -L -n | grep -q "dpt:443"'
  end

  # (10) Appending to the END of sshd_config: on RHEL 9 the Include of
  #      sshd_config.d/*.conf at the top is read first and "first value wins",
  #      so this is silently ignored. Also not idempotent-safe with ruby edits.
  ruby_block 'disable root ssh' do
    block do
      fe = Chef::Util::FileEdit.new('/etc/ssh/sshd_config')
      fe.insert_line_if_no_match(/^PermitRootLogin no/, 'PermitRootLogin no')
      fe.write_file
    end
    notifies :restart, 'service[sshd]'
  end

  service 'sshd'

  # (11) authconfig is gone on EL8 (authselect replaces it).
  execute 'enable sssd auth' do
    command 'authconfig --enablesssd --enablesssdauth --enablemkhomedir --update'
  end

  # (12) network-scripts service: deprecated on 8, removed on 9.
  service 'network' do
    action :restart
    only_if { node['base']['restart_network'] }
  end
end
