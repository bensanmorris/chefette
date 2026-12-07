# 5. Modernizing old cookbooks

You'll find cookbooks written for Chef 11–14. Most of the repair work is mechanical.

## Let Cookstyle do the first pass

```bash
cd cookbooks/mycookbook
git checkout -b modernize
cookstyle                      # report only
cookstyle -a                   # auto-correct the safe ones
cookstyle -A                   # also the "unsafe" ones: review the diff carefully!
git diff
```

Cookstyle has `Chef/Deprecations/*` and `Chef/Modernize/*` cops that know about almost
everything in the table below. To see just the cops that will break a modern client:

```bash
cookstyle --only Chef/Deprecations
```

> **Tip:** do the Cookstyle cleanup as **its own commit**, separate from the functional
> fix. Reviewers will thank you, and you can revert one without the other.

## Deprecated → modern, quick reference

| Old | New | Notes |
|---|---|---|
| `node.set['a']['b'] = 1` | `node.normal['a']['b'] = 1` (or `node.default`) | `set` removed in Chef 14. `normal` attrs persist on the server. Usually you want `default`. |
| `node.set_unless[...]` | `node.normal_unless[...]` | |
| `node['a'] = 1` | `node.default['a'] = 1` | Reading via `node[]` returns an immutable merged view. |
| `node['foo'].each { \|k, v\| v.delete(...) }` | `.dup` first or restructure | Merged attributes are frozen. |
| LWRP: `resources/foo.rb` + `providers/foo.rb` | One custom resource file with `property` + `action :x do ... end` | |
| `use_inline_resources` | delete it | Default behavior since Chef 13. |
| `def whyrun_supported?; true; end` | delete it | |
| `attribute :name, kind_of: String` (in resources) | `property :name, String` | |
| `new_resource.updated_by_last_action(true)` | delete it | Automatic with inline resources. |
| `resource_name :foo` only | add `provides :foo` | Chef 16+ needs `provides`. |
| no `unified_mode` | `unified_mode true` in custom resources | Default in 18. Watch for code that relied on compile-then-converge inside actions. |
| `chef_gem 'x'` without `compile_time` | `chef_gem 'x' do compile_time true end` (if needed at compile) | Otherwise `false`. |
| `Chef::Mixin::ShellOut` in recipes | `shell_out!('cmd')` is available directly | |
| `ruby_block` to edit files with `Chef::Util::FileEdit` | `template`, a drop-in file, or the built-in line resources | FileEdit is fragile and not idempotent. |
| `easy_install_package` | `execute 'python3 -m pip install ...'` (guarded) | Removed. |
| `deploy`/`deploy_revision` resource | `git` + your own release logic, or a packaging approach | Removed in Chef 14. |
| `supports manage_home: true` on `user` | `manage_home true` | |
| `node['platform'] == 'centos'` | `platform_family?('rhel')` | See doc 4. |
| `depends 'yum'`, `depends 'yum-epel'`, `depends 'selinux'`, `depends 'sysctl'`, `depends 'hostname'`, `depends 'timezone-ii'` | Built-in resources | Check for name collisions before removing. |
| `metadata.rb` with `recipe`, `supports`, `long_description`, `attribute` fields | `supports 'redhat', '>= 8.0'`, `chef_version '>= 17'` | Remove `long_description IO.read(...)`. It breaks in some upload paths. |
| Foodcritic tags `# ~FC001` | delete | |

## Minimal modern `metadata.rb`

```ruby
name              'mycookbook'
maintainer        'Platform Team'
maintainer_email  'platform@example.com'
license           'All Rights Reserved'
description       'Does the thing'
version           '2.0.0'
chef_version      '>= 17.0'
supports          'redhat', '>= 8.0'
supports          'centos_stream', '>= 8.0'
supports          'rocky', '>= 8.0'
supports          'almalinux', '>= 8.0'
source_url        'https://github.example.com/infra/mycookbook'
issues_url        'https://github.example.com/infra/mycookbook/issues'

depends 'other_cookbook', '~> 3.1'
```

## LWRP → custom resource example

**Before** (`resources/app.rb` + `providers/app.rb`):

```ruby
# resources/app.rb
actions :install, :remove
default_action :install
attribute :name, kind_of: String, name_attribute: true
attribute :version, kind_of: String, required: true

# providers/app.rb
use_inline_resources
def whyrun_supported?; true; end

action :install do
  remote_file "/opt/#{new_resource.name}-#{new_resource.version}.tgz" do
    source "https://artifacts.example.com/#{new_resource.name}/#{new_resource.version}.tgz"
  end
  new_resource.updated_by_last_action(true)
end
```

**After** (single file `resources/app.rb`):

```ruby
provides :mycookbook_app       # resource is used as: mycookbook_app 'name' do ... end
unified_mode true

property :app_name, String, name_property: true
property :version,  String, required: true

default_action :install

action :install do
  remote_file "/opt/#{new_resource.app_name}-#{new_resource.version}.tgz" do
    source "https://artifacts.example.com/#{new_resource.app_name}/#{new_resource.version}.tgz"
    mode '0644'
  end
end

action :remove do
  file "/opt/#{new_resource.app_name}-#{new_resource.version}.tgz" do
    action :delete
  end
end
```

Notes:
- LWRP resource names were automatically `COOKBOOKNAME_FILENAME`. With `provides`,
  you choose the name. **Keep the old name** so callers don't break.
- Avoid a property called `name` unless it's the name property. Using it as a
  normal property can confuse readers.

## Compile time vs converge time (the bug you'll hit)

```ruby
# BROKEN: the File.read runs at COMPILE time, before the remote_file has downloaded anything
remote_file '/tmp/config.json' do
  source 'https://example.com/config.json'
end
config = JSON.parse(File.read('/tmp/config.json'))   # Errno::ENOENT on first run
```

Fixes, best first:

1. Get the data from attributes / data bags / a vault instead of the node's filesystem.
2. Defer evaluation with `lazy`:
   ```ruby
   template '/etc/app.conf' do
     variables(lazy { { cfg: JSON.parse(File.read('/tmp/config.json')) } })
   end
   ```
3. Run the download at compile time (`action :nothing` + `.run_action(:create)`).
   This is a last resort.

## Attribute precedence refresher

From weakest to strongest (roughly):

```
default  <  force_default  <  normal  <  override  <  force_override  <  automatic (ohai)
```

At each level, the sources merge in this order: attribute files, then environment,
then role, then recipe. **`normal` attributes persist on the node object across runs.**
Old cookbooks that used `node.set` left stale `normal` values on nodes, which then
mask your new defaults. Check with:

```bash
knife node show NODE -l -F json | jq '.normal'
```

To clear one, edit the node with `knife node edit NODE` (it opens JSON in `$EDITOR`),
or script it:

```bash
knife exec -E "n = Chef::Node.load('NODE'); n.normal_attrs['base'].delete('ntp_server'); n.save"
```
