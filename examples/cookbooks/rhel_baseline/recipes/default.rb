#
# Cookbook:: rhel_baseline
# Recipe:: default
#
# Entry point. Fails loudly on unsupported platforms instead of half-applying.
#
unless platform_family?('rhel') && node['platform_version'].to_i >= 8
  raise "rhel_baseline supports the RHEL 8+ family only, not #{node['platform']} #{node['platform_version']}"
end

# A single named resource with a list of packages = one dnf transaction.
package 'rhel_baseline base packages' do
  package_name node['rhel_baseline']['packages']
end

include_recipe 'rhel_baseline::time'
include_recipe 'rhel_baseline::firewall' if node['rhel_baseline']['firewall']['manage']
include_recipe 'rhel_baseline::ssh'
