# InSpec tests for rhel_baseline. These test EFFECTIVE behavior where possible
# (e.g. `sshd -T`), not just file contents.

control 'rhel-baseline-packages' do
  title 'Baseline packages are installed'
  %w(chrony openssh-server policycoreutils-python-utils).each do |pkg|
    describe package(pkg) do
      it { should be_installed }
    end
  end

  describe package('ntp') do
    it { should_not be_installed }
  end
end

control 'rhel-baseline-time' do
  title 'chrony is configured and running'
  describe service('chronyd') do
    it { should be_enabled }
    it { should be_running }
  end

  describe file('/etc/chrony.conf') do
    its('content') { should match(/^server \S+ iburst$/) }
  end
end

control 'rhel-baseline-ssh' do
  title 'Effective sshd configuration'
  describe file('/etc/ssh/sshd_config') do
    its('content') { should match(%r{^Include /etc/ssh/sshd_config\.d/}) }
  end

  # sshd -T prints the effective config with lowercase keys
  describe command('/usr/sbin/sshd -T') do
    its('exit_status') { should eq 0 }
    its('stdout') { should match(/^permitrootlogin no$/) }
    its('stdout') { should match(/^passwordauthentication no$/) }
  end
end

control 'rhel-baseline-firewall' do
  title 'firewalld is running and allows ssh'
  only_if('firewalld not managed in this environment') do
    command('systemctl is-active firewalld').exit_status == 0
  end

  describe service('firewalld') do
    it { should be_enabled }
    it { should be_running }
  end

  describe command('firewall-cmd --query-service=ssh') do
    its('exit_status') { should eq 0 }
  end
end
