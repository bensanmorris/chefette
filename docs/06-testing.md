# 6. Testing: Cookstyle, ChefSpec, Test Kitchen, InSpec

Four tools, fastest first. You don't need all four for every fix, but a converge on a
real EL8 machine before shipping is non-negotiable.

| Tool | Speed | Answers |
|---|---|---|
| **Cookstyle** | seconds | Is this valid, non-deprecated Chef/Ruby? |
| **ChefSpec** | seconds | Does the recipe *declare* the resources I expect for platform X? |
| **Test Kitchen** | minutes | Does it actually *converge* on a fresh EL8/EL9 box? Twice? |
| **InSpec** | seconds (after converge) | Is the box in the state I want? |

The [`rhel_baseline`](../examples/cookbooks/rhel_baseline) example cookbook has all four
wired up.

## Cookstyle

```bash
cookstyle
cookstyle -a
```

Add a `.rubocop.yml` to disable a cop if you have a good reason, and leave a comment
explaining it.

## ChefSpec (unit tests)

ChefSpec compiles your recipe against fake Ohai data (Fauxhai) for a chosen platform,
without converging anything.

```ruby
# spec/unit/recipes/default_spec.rb
require 'spec_helper'

describe 'rhel_baseline::default' do
  platform 'redhat', '8'

  before do
    stub_command(/firewall-cmd/).and_return(false)   # string guards must be stubbed
    stub_command(/grep/).and_return(false)
  end

  it { is_expected.to install_package('rhel_baseline base packages') }
  it { is_expected.to enable_service('chronyd') }
end
```

```bash
chef exec rspec            # or: cinc exec rspec
```

Use it for branching logic ("on 9 we write a drop-in, on 8 we also add the Include
line"). Don't use it to re-type every resource in the recipe.

## Test Kitchen (integration)

`kitchen.yml` describes the **driver** (where the machine comes from), the
**provisioner** (how Chef runs), **platforms** and **suites**.

```bash
kitchen list
kitchen create almalinux-8       # boot it
kitchen converge almalinux-8     # run chef (repeat after each edit)
kitchen login almalinux-8        # poke around
kitchen verify almalinux-8       # run InSpec tests
kitchen destroy
kitchen test                     # all of the above, all platforms, then destroy
```

Useful provisioner settings (in the example's `kitchen.yml`):

```yaml
provisioner:
  name: chef_infra
  product_name: chef          # or "cinc"
  product_version: 18         # match your fleet
  chef_license: accept-no-persist
  multiple_converge: 2        # converge twice...
  enforce_idempotency: true   # ...and fail if the 2nd run changed anything
  deprecations_as_errors: true
```

**`enforce_idempotency` is the most useful thing here.** A cookbook that changes
resources on every run is broken, even if it never errors.

### Driver notes for RHEL hosts

- **kitchen-dokken** needs a Docker daemon (Docker CE on RHEL, or a remote Docker host).
  Podman's Docker-compatible socket (`systemctl --user enable --now podman.socket`,
  `DOCKER_HOST=unix:///run/user/$UID/podman/podman.sock`) works for some people and
  not others. Containers don't give you a real firewalld/SELinux/kernel.
- **kitchen-vagrant** with the `vagrant-libvirt` plugin gives you real VMs on a RHEL
  host. Box availability for libvirt varies. Check that your chosen box ships a libvirt
  build, or build an internal one.
- The example ships both: `kitchen.yml` (Vagrant) and `kitchen.dokken.yml`
  (`KITCHEN_YAML=kitchen.dokken.yml kitchen test`).

> **verify:** Test Kitchen installs Chef on the test box by downloading it. With
> Progress's licence-key changes, you may need to set a licence key or switch
> `product_name` to `cinc`. Check the current `kitchen-omnibus-chef` / provisioner docs.

## InSpec (verification)

```ruby
# test/integration/default/default_test.rb
describe service('chronyd') do
  it { should be_enabled }
  it { should be_running }
end

describe command('sshd -T') do
  its('stdout') { should match(/^permitrootlogin no$/) }
end
```

Prefer testing **effective behavior** (`sshd -T`, `firewall-cmd --list-all`, `curl
localhost`) over file contents. That's what catches the RHEL 9 "drop-in wins over your
edit" class of bug.

InSpec can also run against a live node over SSH, read-only. That's handy for checking
what's broken in prod without running Chef:

```bash
inspec exec test/integration/default -t ssh://admin@node01 --sudo
```
