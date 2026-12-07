# 1. What changed since you last used Chef

If your last Chef was 11 or 12 (roughly 2013–2016), this is what's different.

## The product family

| Thing | What it is now |
|---|---|
| **Chef Infra Client** | The agent on the node. Same `chef-client` binary. It's an omnibus package with its own embedded Ruby under `/opt/chef/embedded`. Current major lines are 18.x (and 19.x where adopted). |
| **Chef Infra Server** | The central server with the API, cookbooks, node objects and search. Your org may run it on-prem or use Chef 360 / Automate. |
| **Chef Workstation** | The developer bundle: `knife`, `chef`, `cookstyle`, `kitchen`, `inspec`, `chef-shell`, plus an embedded Ruby. It replaced ChefDK. |
| **Chef InSpec** | Compliance and integration tests. It replaced Serverspec in the Chef world. |
| **Cinc** | A community rebuild of the Chef binaries without Progress branding or licence. The commands are `cinc-client`, `cinc-workstation` and so on. If your org uses Cinc, substitute the names. |

## Licence acceptance (Chef 15+)

Since Chef Infra Client 15, every Chef binary asks you to accept a licence the first
time it runs. In automation it looks like a hang or an error:

```
+---------------------------------------------+
            Chef License Acceptance
...
```

Fix it with any of these:

```bash
export CHEF_LICENSE=accept            # environment variable
chef-client --chef-license accept     # CLI flag
# or in /etc/chef/client.rb:
chef_license 'accept'
```

Use `accept-no-persist` in CI if you don't want marker files written.

Newer releases (Chef 18.x+, 19) also bring Progress's licence-key model for commercial
downloads and some runtimes. **Find out from whoever owns your Chef contract how
licensing works at your site before you upgrade anything.**

## Language and DSL changes that will bite you in old cookbooks

These are covered in detail in [05-modernizing-cookbooks.md](05-modernizing-cookbooks.md).
The headlines:

- **`node.set` / `node.set_unless` are gone.** Use `node.normal`, or better,
  `node.default`/`node.override`.
- **Writing to `node['x'] = y` directly** raises an `ImmutableAttributeModification`
  error. Attributes read through `node[...]` are frozen.
- **Custom resources replaced LWRPs + providers.** Everything goes in one file in
  `resources/` with `property` and `action` blocks. `use_inline_resources` and
  `def whyrun_supported?` are noise now.
- **`unified_mode` is the default in Chef 18.** Inside custom resource actions,
  resources run in one pass, so compile-time vs converge-time ordering behaves
  differently from what old code expected.
- **`resource_name` no longer implies `provides` (Chef 16+).** Custom resources
  declared only with `resource_name :foo` can't be found. Add `provides :foo`.
- **Lots of community cookbooks became built-in resources.** For example:
  `yum_repository`, `apt_repository`, `sysctl`, `timezone`, `hostname`, `swap_file`,
  `chef_client_*` (cron/systemd timer/config), `rhsm_*` (subscription-manager),
  `selinux_*` (Chef 18), `systemd_unit`, `user_ulimit`, `alternatives`, `kernel_module`.
  An old cookbook may still depend on, say, the `yum` or `selinux` community cookbook,
  whose resource names now collide with or shadow the built-in ones.
- **Ruby versions moved a lot.** Chef 12 shipped Ruby 2.x and Chef 18 ships Ruby 3.1+.
  Ruby code that does anything clever (keyword args, `File.exists?`, `URI.escape`,
  frozen string literals) can break during compile.

## Workflow changes

### Policyfiles vs. roles/environments/Berkshelf

The old way, which may still be how your org works:

```
roles/webserver.json         -> run_list
environments/prod.json       -> cookbook version pins
Berksfile                    -> dependency resolution
knife cookbook upload / berks upload
```

The Policyfile way:

```ruby
# Policyfile.rb
name 'webserver'
default_source :supermarket
run_list 'base::default', 'nginx_wrapper::default'
cookbook 'base', path: '../base'
```

```bash
chef install          # resolves deps -> Policyfile.lock.json (commit it!)
chef push prod        # uploads the locked set to the "prod" policy group
```

A node is assigned a `policy_name` + `policy_group` instead of a run list + environment.

**Don't migrate your org to Policyfiles just to fix a broken recipe.** Find out which
model your org uses and follow it:

```bash
knife node show NODE -a policy_name -a policy_group -a chef_environment -a run_list
```

If `policy_name` is set, the node uses Policyfiles. Otherwise it uses roles/environments.

### Linting and testing

- **Foodcritic is dead. Use Cookstyle.** `cookstyle -a` auto-fixes a large share of
  deprecations.
- **Test Kitchen** is still the integration test harness. The `kitchen-dokken` driver
  uses containers and is fast. `kitchen-vagrant` and the cloud drivers give you full VMs.
- **ChefSpec** is still the unit test tool. It's fast, and good at "did my recipe
  declare the right resources".

## Things that are the same

- Resources, `notifies`/`subscribes`, guards (`not_if`/`only_if`), templates (ERB),
  attributes precedence, `knife` for talking to the server, `ohai` for node facts.
- `/etc/chef/client.rb`, `/etc/chef/client.pem`, `/var/chef/cache`.
- The two-phase run: **compile** (evaluate Ruby, build the resource collection) then
  **converge** (execute resources in order). Many "impossible" bugs come down to
  confusing these two phases.
