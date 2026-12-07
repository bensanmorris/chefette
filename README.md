# Chefette: getting back into Chef on RHEL 8 (and 9)

A quick starter guide for someone who used Chef a long time ago and now has to
**find and fix broken Chef cookbooks on RHEL 8 and RHEL 9**.

It assumes you already know Linux and RHEL well, and that you have a rough memory of
Chef (recipes, resources, `knife`, a Chef Server). It's written to get you fixing
things quickly, not to teach Chef from scratch.

> **Scope:** written for RHEL 8 first. Where RHEL 9 behaves differently it's flagged
> **[RHEL 9]**. AlmaLinux and Rocky Linux behave the same for almost everything here.

---

## Start here

| # | Doc | Read it when… |
|---|-----|---------------|
| 1 | [What changed since you last used Chef](docs/01-whats-changed.md) | First. 10 minutes. Covers the renames and new tools. |
| 2 | [Setting up a workstation on RHEL 8](docs/02-workstation-setup.md) | Before you touch any code. |
| 3 | [Debugging a failed Chef run](docs/03-debugging-failed-runs.md) | You have a node that's failing *right now*. |
| 4 | [RHEL 8 / RHEL 9 gotchas that break cookbooks](docs/04-rhel8-rhel9-gotchas.md) | You've found the failing resource and want to know *why* it broke on EL8/EL9. |
| 5 | [Modernizing old cookbooks](docs/05-modernizing-cookbooks.md) | The cookbook was written for Chef 11–14 and is full of deprecated code. |
| 6 | [Testing: Cookstyle, ChefSpec, Test Kitchen, InSpec](docs/06-testing.md) | You want to prove your fix works before it reaches production. |
| - | [Cheat sheet](docs/cheatsheet.md) | Keep it open in a tab. |

There are also some files you can use directly:

- [`examples/cookbooks/rhel_baseline`](examples/cookbooks/rhel_baseline): a small, modern
  cookbook written the way current Chef expects (Policyfile, unified mode, Test Kitchen,
  InSpec, ChefSpec). It handles RHEL 8 vs 9 differences for chrony, firewalld and sshd.
  Copy its patterns.
- [`examples/before-after`](examples/before-after): a typical "worked on CentOS 6/7,
  breaks on RHEL 8" recipe next to its fixed version, with comments.
- [`scripts/chef-triage.sh`](scripts/chef-triage.sh): a **read-only** script that collects
  the facts you need from a broken node (Chef version, last error, schedule, repos,
  SELinux, crypto policy, Chef Server reachability) in one go.

---

## The 5-minute version

If you only read one section, read this one.

1. **Find out what you're dealing with on the node.**
   ```bash
   sudo ./scripts/chef-triage.sh | less        # or by hand:
   chef-client --version                       # Chef Infra Client version
   sudo cat /var/chef/cache/chef-stacktrace.out  # the last failure
   ```
2. **Re-run with more detail, without changing anything.**
   ```bash
   sudo chef-client --why-run -l info          # "what would you change?"
   sudo chef-client -l debug 2>&1 | tee /tmp/chef-debug.log
   ```
3. **Read the error from the bottom up.** Chef prints `Resource Declaration`
   (cookbook file and line) and `Compiled Resource`. That tells you the exact
   recipe line that failed.
4. **Check whether it's an EL8/EL9 change rather than a cookbook bug.** The usual causes
   are a package that was renamed or removed, `ntpd` (now `chronyd`), `iptables`
   (now firewalld/nftables), unversioned `python` (gone), `authconfig` (now `authselect`),
   network-scripts, SHA-1 under the RHEL 9 crypto policy, and string comparisons on
   `platform_version`. See [doc 4](docs/04-rhel8-rhel9-gotchas.md).
5. **Lint before you edit.** In the cookbook directory, run `cookstyle`. If you're on a
   branch, `cookstyle -a` auto-corrects most deprecated syntax.
6. **Test the fix on a throwaway EL8/EL9 machine** with `kitchen converge` /
   `kitchen verify`, then bump the cookbook version in `metadata.rb` and upload it
   through whatever pipeline your organization uses.

---

## Vocabulary refresher (2026 edition)

| You remember | It's now called / replaced by |
|---|---|
| Chef / Chef Client | **Chef Infra Client** (`chef-client` command is unchanged) |
| Chef Server | **Chef Infra Server** |
| ChefDK | **Chef Workstation** (or the free rebuild **Cinc Workstation**) |
| Foodcritic | **Cookstyle** (a RuboCop-based linter with auto-correct) |
| Berkshelf + roles + environments | **Policyfiles** are preferred. Berkshelf still works, and plenty of shops still use it. |
| Serverspec | **InSpec** (Chef InSpec) |
| `node.set[...]` | Removed. Use `node.default` / `node.normal` / `node.override` |
| Free to use | Since Chef 15 you must **accept a licence** (`CHEF_LICENSE=accept`) and Progress's commercial terms apply. **Cinc** is the free, community-built alternative. |

---

## Upload this to GitHub

```bash
cd chefette
git init -b main
git add .
git commit -m "Chef on RHEL 8/9 starter guide"
gh repo create chefette --private --source=. --push   # or create it in the web UI and `git remote add`
```

## Caveats

- Chef's packaging, licensing and download URLs have changed several times since
  Progress took over. Commands that download software are marked **verify** in these
  docs. Check them against the current official docs (<https://docs.chef.io>) before
  you rely on them.
- Before you change anything on a production node, read your organization's existing
  `client.rb`, run list and pipeline. Some shops wrap Chef in custom tooling.

## License

[MIT](LICENSE)
