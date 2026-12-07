require 'spec_helper'

describe 'rhel_baseline::default' do
  before do
    # ChefSpec refuses to run string (shell) guards: stub them.
    stub_command(/firewall-cmd/).and_return(false)
    stub_command(/grep -q '\^Include/).and_return(false)
  end

  %w(8 9).each do |major|
    context "on RHEL #{major}" do
      platform 'redhat', major

      it 'converges successfully' do
        expect { chef_run }.to_not raise_error
      end

      it { is_expected.to install_package('rhel_baseline base packages') }
      it { is_expected.to enable_service('chronyd') }
      it { is_expected.to create_template('/etc/chrony.conf') }
      it { is_expected.to create_template('/etc/ssh/sshd_config.d/40-chef.conf') }
      it { is_expected.to run_execute('firewalld: allow service ssh') }

      it 'validates sshd config before restarting sshd' do
        tpl = chef_run.template('/etc/ssh/sshd_config.d/40-chef.conf')
        expect(tpl).to notify('execute[validate sshd config]').to(:run).immediately
      end
    end
  end

  context 'when firewall management is disabled' do
    platform 'redhat', '8'
    default_attributes['rhel_baseline']['firewall']['manage'] = false

    it { is_expected.to_not start_service('firewalld') }
  end

  context 'on an unsupported platform' do
    platform 'ubuntu', '22.04'

    it 'refuses to run' do
      expect { chef_run }.to raise_error(RuntimeError, /RHEL 8\+ family only/)
    end
  end
end
