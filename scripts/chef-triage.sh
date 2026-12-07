#!/usr/bin/env bash
#
# chef-triage.sh: collect the facts needed to debug Chef on a RHEL 8/9 node.
#
# READ-ONLY: this script does not run chef-client and changes nothing.
# Run as root (sudo) so it can read /etc/chef and /var/chef.
#
#   sudo ./chef-triage.sh | tee /tmp/chef-triage-$(hostname -s).txt
#
# Review the output before you paste it anywhere: client.rb can contain
# internal URLs. This script never prints keys.

set -u

section() { printf '\n==== %s ====\n' "$*"; }
run()     { printf '$ %s\n' "$*"; "$@" 2>&1 | sed 's/^/  /'; }
have()    { command -v "$1" >/dev/null 2>&1; }

if [[ $EUID -ne 0 ]]; then
  echo "WARNING: not running as root; some sections will be incomplete." >&2
fi

CHEF_CLIENT=""
for c in chef-client cinc-client; do
  if have "$c"; then CHEF_CLIENT="$c"; break; fi
done
CONF_DIR=/etc/chef
[[ -d /etc/cinc && ! -d /etc/chef ]] && CONF_DIR=/etc/cinc
CACHE_DIR=/var/chef/cache
[[ -d /var/cinc/cache && ! -d /var/chef/cache ]] && CACHE_DIR=/var/cinc/cache

section "Host"
run hostname -f
run cat /etc/redhat-release
run uname -r
run uptime

section "Chef Infra Client"
if [[ -n $CHEF_CLIENT ]]; then
  run "$CHEF_CLIENT" --version
  run rpm -qa 'chef*' 'cinc*'
else
  echo "  No chef-client/cinc-client found in PATH (checked /opt/chef?)"
  ls -d /opt/chef* /opt/cinc* 2>/dev/null | sed 's/^/  /'
fi

section "client.rb (${CONF_DIR}/client.rb)"
if [[ -r $CONF_DIR/client.rb ]]; then
  # Strip comments/blank lines; hide anything that looks like a secret.
  grep -Ev '^\s*(#|$)' "$CONF_DIR/client.rb" \
    | sed -E 's/((secret|password|token|key)[^=]*[ =]+).*/\1<redacted>/I' \
    | sed 's/^/  /'
else
  echo "  not readable"
fi
run ls -l "$CONF_DIR"
run ls -l "$CONF_DIR/trusted_certs"

section "First-boot / run list hints"
for f in "$CONF_DIR/first-boot.json" "$CONF_DIR/dna.json"; do
  [[ -r $f ]] && run cat "$f"
done

section "How Chef is scheduled"
run systemctl list-timers --all --no-pager
systemctl list-unit-files --no-pager 2>/dev/null | grep -Ei 'chef|cinc' | sed 's/^/  /'
for u in chef-client.service chef-client.timer cinc-client.service cinc-client.timer; do
  systemctl cat "$u" >/dev/null 2>&1 && run systemctl status "$u" --no-pager -l
done
echo "  -- cron --"
grep -rlsEi 'chef-client|cinc-client' /etc/cron* /var/spool/cron 2>/dev/null | while read -r f; do
  echo "  $f:"; grep -Ei 'chef-client|cinc-client' "$f" | sed 's/^/    /'
done
echo "  -- running now? --"
if pgrep -x 'chef-client|cinc-client' >/dev/null; then pgrep -ax 'chef-client|cinc-client' | sed 's/^/  /'; else echo "  (not running)"; fi
ls -l "$CACHE_DIR"/*.pid 2>/dev/null | sed 's/^/  /'

section "Last failure (${CACHE_DIR}/chef-stacktrace.out)"
if [[ -r $CACHE_DIR/chef-stacktrace.out ]]; then
  run ls -l "$CACHE_DIR/chef-stacktrace.out"
  head -60 "$CACHE_DIR/chef-stacktrace.out" | sed 's/^/  /'
else
  echo "  none found"
fi

section "Recent log"
LOG=$(grep -Eo "log_location\s+['\"][^'\"]+" "$CONF_DIR/client.rb" 2>/dev/null | sed -E "s/.*['\"]//")
for f in ${LOG:-} /var/log/chef/client.log /var/log/cinc/client.log; do
  if [[ -r $f ]]; then echo "  -- $f (last 60 lines) --"; tail -60 "$f" | sed 's/^/  /'; break; fi
done
run journalctl -u chef-client -u cinc-client -n 60 --no-pager

section "Cookbook cache"
run ls "$CACHE_DIR/cookbooks"
for md in "$CACHE_DIR"/cookbooks/*/metadata.json; do
  [[ -r $md ]] || continue
  name=$(basename "$(dirname "$md")")
  ver=$(grep -Eo '"version"\s*:\s*"[^"]+"' "$md" | head -1 | sed -E 's/.*"([^"]+)"$/\1/')
  printf '  %-40s %s\n' "$name" "$ver"
done

section "Chef Server reachability"
URL=$(grep -Eo "chef_server_url\s+['\"][^'\"]+" "$CONF_DIR/client.rb" 2>/dev/null | sed -E "s/.*['\"]//")
if [[ -n ${URL:-} ]]; then
  echo "  chef_server_url: $URL"
  HOSTPORT=$(echo "$URL" | sed -E 's#^https?://([^/]+).*#\1#')
  [[ $HOSTPORT == *:* ]] || HOSTPORT="$HOSTPORT:443"
  if have openssl; then
    echo | timeout 10 openssl s_client -connect "$HOSTPORT" -servername "${HOSTPORT%%:*}" 2>&1 \
      | grep -E 'subject=|issuer=|Verify return code|Signature (type|digest)|Peer signature' | sed 's/^/  /'
    echo | timeout 10 openssl s_client -connect "$HOSTPORT" 2>/dev/null \
      | openssl x509 -noout -dates -text 2>/dev/null | grep -E 'Not (Before|After)|Signature Algorithm' | sort -u | sed 's/^/  /'
  fi
  have curl && run curl -sS -o /dev/null -w 'HTTP %{http_code} in %{time_total}s\n' --max-time 10 -k "$URL/../../_status"
else
  echo "  no chef_server_url (local mode / chef-zero / solo?)"
fi

section "Crypto policy (RHEL 9 rejects SHA-1 by default)"
have update-crypto-policies && run update-crypto-policies --show

section "Ohai platform facts"
OHAI=""
for o in /opt/chef/bin/ohai /opt/cinc/bin/ohai ohai; do have "$o" && { OHAI=$o; break; }; done
if [[ -n $OHAI ]]; then
  run "$OHAI" -l fatal platform platform_family platform_version
else
  run cat /etc/os-release
fi

section "Package management"
run dnf -q repolist --enabled
have subscription-manager && run subscription-manager status
run dnf -q module list --enabled
run rpm -q python3 platform-python

section "SELinux"
run getenforce
have ausearch && { echo "  -- recent AVC denials (today) --"; ausearch -m AVC -ts today 2>/dev/null | tail -20 | sed 's/^/  /'; }

section "Common EL8/EL9 breakage signals"
for b in python ntpd iptables authconfig docker lsb_release; do
  if have "$b"; then echo "  $b: present ($(command -v "$b"))"; else echo "  $b: MISSING"; fi
done
run systemctl is-active firewalld
run systemctl is-active NetworkManager
rpm -q network-scripts >/dev/null 2>&1 && echo "  network-scripts: installed (deprecated)" || echo "  network-scripts: not installed"

section "Disk space (cache/log full = weird failures)"
run df -h / /var /tmp

echo
echo "Done. Nothing was changed on this host."
