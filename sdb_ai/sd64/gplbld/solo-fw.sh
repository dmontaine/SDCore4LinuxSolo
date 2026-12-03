#!/bin/bash
#
# solo-fw.sh - SD Core Solo for Linux's firewall helper, installed as root's /usr/local/sbin/sd-solo-fw (S.336, 3 Dec 2026).
#
#   sudo -n /usr/local/sbin/sd-solo-fw open|close|show api|ssh
#
# THE OWNER, 3 Dec 2026: "assume the user has [sudo] capability, warn them at the beginning of the install that it is required for remote access, give
# them the option of installing without remote access, follow core where possible"; asked how remote.api / remote.ssh should open the firewall: "A helper,
# like Core's" (SD Core's sd-elevate remote-api / remote-ssh).  Installed only when the install was answered with remote access, with a sudoers rule
# (/etc/sudoers.d/sd-solo-<user>) that lets THAT user run exactly the six commands above and nothing else (warned to the owner before it was built: a
# standing sudoers rule; the tighter alternative was a sudo prompt in the verb).
#
# WHAT IT TOUCHES: only Solo's two fixed ports, 4249 (the API, "api") and 4251 (Solo's ssh, "ssh"), TCP.  Nothing else can be named: the port comes from
# the word, never from the caller.  With firewalld: open adds the port to EVERY ACTIVE zone (no active zone: the default zone), runtime and saved, as
# SD Core's remote.api on does (owner, 3 Dec 2026: "Every zone, as Windows"); a zone that already admits the port gets nothing.  close removes the exact
# "PORT/tcp" entry from every zone that lists it, runtime and saved, and nothing else (a range or a target of the administrator's is left).  With ufw: open
# adds "allow PORT/tcp" (active or not, so turning ufw on later does not shut the door); close deletes exactly that rule (a narrower rule of the
# administrator's is left).  show prints what the firewall allows for the port.
#
# IT WRITES NOTHING BUT THE FIREWALL'S OWN SETTINGS.  What it did is printed, one line each, for the caller (solo-service.sh, as the user) to record in
# <home>/fw-zones:  ADDED PORT/tcp ZONE | ADDED PORT/tcp (ufw) | REMOVED PORT/tcp ZONE | REMOVED PORT/tcp (ufw) | HAS PORT/tcp ZONE | NONE (no firewall);
# the last line is "SD-SOLO-FW DONE" or "SD-SOLO-FW FAILED <why>".  Exit 0 done, 1 a firewall command failed, 2 refused (not root, a wrong word).
#
# START-HISTORY:
# 3 Dec 26 dm   New (S.336).  The firewall code is the installer's FW-ZONES functions (installsdsolo.sh), run as root and printing instead of recording.
# END-HISTORY
set -u
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
die() { echo "sd-solo-fw: REFUSED - $*" >&2; echo "SD-SOLO-FW FAILED $*"; exit 2; }
[ "$(id -u)" -eq 0 ] || die "must run as root (through sudo)"
[ "$#" -eq 2 ] || die "usage: sd-solo-fw open|close|show api|ssh"
case "$1" in open|close|show) act=$1 ;; *) die "the action must be open, close or show (got '$1')" ;; esac
case "$2" in api) port=4249 ;; ssh) port=4251 ;; *) die "the door must be api or ssh (got '$2')" ;; esac
pp="$port/tcp"

fwd_up() { systemctl is-active --quiet firewalld 2>/dev/null; }
have_ufw() { command -v ufw >/dev/null 2>&1; }
fw_kind() {   # -> ufw | firewalld | none, in SD Core's and the installer's order
  if have_ufw && ufw status 2>/dev/null | grep -q '^Status: active'; then echo ufw
  elif command -v firewall-cmd >/dev/null 2>&1 && fwd_up; then echo firewalld
  elif have_ufw; then echo ufw
  elif command -v firewall-cmd >/dev/null 2>&1 || command -v firewall-offline-cmd >/dev/null 2>&1; then echo firewalld
  else echo none; fi
}
zone_ok() { case "$1" in ''|*[!A-Za-z0-9_.-]*) return 1 ;; esac; return 0; }
fwd_saved() { local z="$1"; shift; if fwd_up; then firewall-cmd --permanent --zone="$z" "$@"; else firewall-offline-cmd --zone="$z" "$@"; fi; }
fwd_zones() {   # the zones open works on: every active one, else the default zone
  local z
  if fwd_up; then
    z="$(firewall-cmd --get-active-zones 2>/dev/null | grep -v '^[[:space:]]' | awk '{ print $1 }' || true)"
    if [ -n "$z" ]; then printf '%s\n' "$z"; return 0; fi
    firewall-cmd --get-default-zone 2>/dev/null || true
  else
    firewall-offline-cmd --get-default-zone 2>/dev/null || true
  fi
}
fwd_all_zones() { if fwd_up; then firewall-cmd --get-zones 2>/dev/null | tr ' ' '\n'; else firewall-offline-cmd --get-zones 2>/dev/null | tr ' ' '\n'; fi; }
fwd_lists() { fwd_saved "$1" --list-ports 2>/dev/null | tr ' ' '\n' | grep -qx -- "$pp"; }
fwd_admits() { [ "$(fwd_saved "$1" --get-target 2>/dev/null || true)" = ACCEPT ] && return 0; fwd_saved "$1" --query-port="$pp" >/dev/null 2>&1; }

bad=0
kind="$(fw_kind)"
case "$kind:$act" in
  none:*)
    echo "NONE" ;;
  ufw:open)
    if ufw show added 2>/dev/null | grep -qxF "ufw allow $pp"; then echo "HAS $pp (ufw)"
    elif ufw allow "$pp" >/dev/null 2>&1; then echo "ADDED $pp (ufw)"
    else bad=1; fi ;;
  ufw:close)
    if ufw show added 2>/dev/null | grep -qxF "ufw allow $pp"; then
      if ufw delete allow "$pp" >/dev/null 2>&1; then echo "REMOVED $pp (ufw)"; else bad=1; fi
    fi ;;
  ufw:show)
    if ufw show added 2>/dev/null | grep -qxF "ufw allow $pp"; then echo "HAS $pp (ufw)"; fi ;;
  firewalld:open)
    for z in $(fwd_zones); do
      zone_ok "$z" || continue
      if fwd_admits "$z"; then echo "HAS $pp $z"; continue; fi
      if fwd_up; then
        { firewall-cmd -q --zone="$z" --add-port="$pp" && firewall-cmd -q --permanent --zone="$z" --add-port="$pp"; } || { bad=1; continue; }
      else
        firewall-offline-cmd --zone="$z" --add-port="$pp" >/dev/null || { bad=1; continue; }
      fi
      echo "ADDED $pp $z"
    done ;;
  firewalld:close)
    for z in $(fwd_all_zones); do
      zone_ok "$z" || continue
      fwd_lists "$z" || continue
      if fwd_up && firewall-cmd --zone="$z" --list-ports 2>/dev/null | tr ' ' '\n' | grep -qx -- "$pp"; then
        firewall-cmd -q --zone="$z" --remove-port="$pp" || bad=1
      fi
      fwd_saved "$z" --remove-port="$pp" >/dev/null 2>&1 && echo "REMOVED $pp $z" || bad=1
    done ;;
  firewalld:show)
    for z in $(fwd_zones); do zone_ok "$z" && fwd_admits "$z" && echo "HAS $pp $z"; done ;;
esac
if [ "$bad" -eq 0 ]; then echo "SD-SOLO-FW DONE"; exit 0; fi
echo "SD-SOLO-FW FAILED a $kind command for $pp was refused"
exit 1
