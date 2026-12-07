# Everything here is node.default, the lowest precedence, so roles,
# environments, policyfiles and wrapper cookbooks can override it.

default['rhel_baseline']['packages'] = %w(
  chrony
  firewalld
  openssh-server
  policycoreutils-python-utils
  tar
  vim-enhanced
)

default['rhel_baseline']['ntp_servers'] = %w(
  0.rhel.pool.ntp.org
  1.rhel.pool.ntp.org
  2.rhel.pool.ntp.org
)

# Set to false where firewalld can't run (e.g. kitchen-dokken containers).
default['rhel_baseline']['firewall']['manage']   = true
default['rhel_baseline']['firewall']['services'] = %w(ssh)
default['rhel_baseline']['firewall']['ports']    = [] # e.g. %w(8443/tcp)

default['rhel_baseline']['ssh']['permit_root_login']       = 'no'
default['rhel_baseline']['ssh']['password_authentication'] = 'no'
