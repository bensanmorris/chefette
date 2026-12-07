# Policyfile: https://docs.chef.io/policyfile/
#
#   chef install        # writes Policyfile.lock.json (commit it)
#   chef push <group>   # upload to the Chef Infra Server policy group
#
name 'rhel_baseline'

default_source :supermarket

run_list 'rhel_baseline::default'

cookbook 'rhel_baseline', path: '.'
