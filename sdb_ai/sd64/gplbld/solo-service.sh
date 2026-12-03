#!/bin/bash
# solo-service.sh - run SD Core Solo for Linux as the user's own systemd service.
#
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/solo-service.sh install HOME_DIR [--api off|local|open] [--ssh off|local|open]
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/solo-service.sh ssh HOME_DIR off|local|open [--print]
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/solo-service.sh api HOME_DIR off|local|open [--print]
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/solo-service.sh daemon HOME_DIR [--print]
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/solo-service.sh remove
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/solo-service.sh status
#
# "api" (11 Nov 2026, S.117: the owner's "Yes, that shape" for Solo's Remote servers page) changes the API listener AFTER the install, as "ssh" does for ssh: it
# writes or removes ONLY the two API units and leaves the daemon and ssh alone.  Until then the API's mode could be changed only by running install again.  The
# unit texts are the install's own (api_socket_text, api_template_text: one copy, used by both), --print shows them and touches nothing, and a pair that names
# another tree is refused, as for ssh.  Its last line on success is "SOLO API LISTENER <mode>".  "status" also prints "api mode" and "ssh mode" (off, local or
# open), read from the installed socket unit's ListenStream line: what is installed, not what was asked for.
#
# "daemon" (25 Oct 2026, the daemon's restart carried from SD Core's sd-lnxd.service) writes ONLY the two daemon units, sd-solo.service and sd-solo-lnxd.service, and
# reloads systemd; it starts, stops and enables nothing.  An upgrade runs it, because the upgrade keeps the units it finds and an install from before this release would
# otherwise go on running "sd-solo -start", which forks a daemon that nothing watches.  --print shows the two units and touches nothing.  It refuses a pair that names
# another tree, as "ssh" and "ai" do.
#
# "ssh" (LSOLO 29) writes or removes ONLY the two ssh units and leaves the daemon and the
# API alone; "install --ssh" does the same as part of an install.  --print shows the two
# units and touches nothing (no systemctl, no file): that is what the free test reads.
# No sudo for the units: they are USER units, in ${XDG_CONFIG_HOME:-~/.config}/systemd/user,
# started by the user's own systemd manager, running as the user (LSOLO 7; owner's
# ruling Q1, 29 Sep 2026: systemd --user plus loginctl enable-linger).
#
# THREE FILES, named for the product and written with the tree's ABSOLUTE path
# (a user unit cannot expand an arbitrary directory):
#   sd-solo.service        the daemon: Type=oneshot + RemainAfterExit, as the parent's
#                          sd.service (its 13 Sep 26 note: "sd -start" forks a daemon
#                          that forks again, and Type=forking makes systemd guess the
#                          main PID and declare the service dead).  Since 25 Oct 2026 it
#                          runs "sd-solo -start -nodaemon" and wants sd-solo-lnxd.service
#   sd-solo-lnxd.service   sdlnxd, the clean-up of lost sessions, in the foreground under
#                          Restart=on-failure (NOT always: "sd-solo -stop" ends it with
#                          SIGTERM and it exits 0); no [Install], sd-solo.service wants it
#   sd-solo-api.socket     only with --api local|open: the API's listener, port 4249;
#                          127.0.0.1 for "local", 0.0.0.0 for "open"
#
# THE PORT IS 4249, FIXED (owner, 2 Oct 2026: "make ports 4247 and 4249 -- do not
# allow adjustable ports"; was 4243, and --api-port moved it).  Both SD Core Solos use
# 4249 and the full products 4247; OpenQM and ScarletDME use 4243, upstream SD 4245.
# TEST HOOK, NOT A FEATURE: SDSOLO_TEST_API_PORT moves it, so the witnesses can run a
# staged tree beside a live Solo.  Announced on every use; a real install never sets
# it (the same rule as installsdsolo.sh's SDSOLO_REPO_URL).
#   sd-solo-api@.service   one "sd -n -q" per connection (Accept=true)
#
# THE ssh PORT IS 4251, FIXED (owner, 2 Oct 2026: a separate port for sd-solo, routing by
# port).  Two more units, only with --ssh local|open, the same shape as the API's:
#   sd-solo-ssh.socket     the listener, 127.0.0.1:4251 for "local", 0.0.0.0:4251 for "open"
#   sd-solo-ssh@.service   one "sshd -i -e -f <tree>/sshd/sshd_config" per connection
# The tree's own sshd directory (config, host key, key file) is made by solo-ssh.sh setup,
# which must have run first.  TEST HOOK, NOT A FEATURE: SDSOLO_TEST_SSH_PORT moves the port
# (announced on every use), as SDSOLO_TEST_API_PORT does for the API.
#
# LINGER.  Without it the user manager - and SD with it - stops when the user's last
# session ends, which defeats "remote access while signed out" (ruling 2).  It is a
# persistent setting of the user's account, so it is OPT-IN: with --enable-linger
# this runs "loginctl enable-linger" (which may need authority the user lacks);
# without it, or if that is refused, it PRINTS the one sudo command to run and says
# linger=no.  It never runs sudo itself and never disables linger (something else
# may rely on it).  The installer (LSOLO 9) tells the user and passes the flag.
#
# The last line of a successful install is
#   SOLO SERVICE READY daemon=<state> api=<off|local|open> ssh=<off|local|open> linger=<yes|no>
# and a caller must anchor on THAT, not on an exit code.
#
# Exit 0 done, 1 a step failed, 2 refused to start.

set -uo pipefail

refuse() { echo "REFUSED: $*" >&2; exit 2; }
fail()   { echo "FAILED at: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || refuse "do not run this as root; these are user units and Solo never runs as root"

UNITDIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
DAEMON="sd-solo.service"
LNXD="sd-solo-lnxd.service"
SOCKET="sd-solo-api.socket"
TEMPLATE="sd-solo-api@.service"
SSH_SOCKET="sd-solo-ssh.socket"
SSH_TEMPLATE="sd-solo-ssh@.service"

# ---- the API units.  The texts are functions so that install and "api" write the same two files (11 Nov 2026).
api_port() {
  local p=4249
  if [ -n "${SDSOLO_TEST_API_PORT:-}" ]; then
    p="$SDSOLO_TEST_API_PORT"
    case "$p" in ''|*[!0-9]*) refuse "SDSOLO_TEST_API_PORT must be a number (got '$p')" ;; esac
    [ "$p" -ge 1024 ] && [ "$p" -le 65535 ] || refuse "SDSOLO_TEST_API_PORT must be 1024-65535"
    printf '\033[0;33m*** SDSOLO_TEST_API_PORT IS SET: the API port is %s, NOT 4249 (a test hook) ***\033[0m\n' "$p" >&2
  fi
  echo "$p"
}
api_socket_text() {   # api_socket_text MODE PORT
  local listen
  if [ "$1" = "open" ]; then listen="0.0.0.0:$2"; else listen="127.0.0.1:$2"; fi
  cat <<UNIT
[Unit]
Description=SD Core Solo for Linux (API listener, $1)

[Socket]
ListenStream=$listen
Accept=true

[Install]
WantedBy=sockets.target
UNIT
}
api_template_text() {   # api_template_text TREE
  cat <<UNIT
[Unit]
Description=SD Core Solo for Linux (one API connection)
Requires=$DAEMON
After=$DAEMON

[Service]
UMask=0077
ExecStart=$1/bin/sd-solo -n -q
StandardInput=socket
UNIT
}
# api_apply TREE MODE: off removes the two units; local or open writes them and starts the socket.  The unit names are one pair per user, not per tree
# (see ssh_apply), so a pair that names another tree is refused.  A connection already accepted is its own service instance and is not ended by this.
api_apply() {
  local tree="$1" mode="$2" port other s
  if [ -f "$UNITDIR/$TEMPLATE" ] && ! grep -qF -e "ExecStart=$tree/bin/sd-solo " "$UNITDIR/$TEMPLATE"; then
    other="$(sed -n -e 's#^ExecStart=\(.*\)/bin/sd-solo .*#\1#p' "$UNITDIR/$TEMPLATE" | head -1)"
    refuse "the API units installed for this user belong to another Solo tree (${other:-unknown}); doing this for $tree would replace or remove them"
  fi
  systemctl --user disable --now "$SOCKET" >/dev/null 2>&1 || true
  rm -f "$UNITDIR/$SOCKET" "$UNITDIR/$TEMPLATE"
  if [ "$mode" = "off" ]; then
    systemctl --user daemon-reload || fail "daemon-reload"
    return 0
  fi
  port="$(api_port)" || exit $?
  mkdir -p "$UNITDIR" || fail "mkdir $UNITDIR"
  api_socket_text "$mode" "$port" > "$UNITDIR/$SOCKET" || fail "writing $UNITDIR/$SOCKET"
  api_template_text "$tree" > "$UNITDIR/$TEMPLATE" || fail "writing $UNITDIR/$TEMPLATE"
  systemctl --user daemon-reload || fail "daemon-reload"
  systemctl --user enable --now "$SOCKET" 2>&1 | tail -2
  s="$(systemctl --user is-active "$SOCKET" 2>&1)"
  [ "$s" = "active" ] || { systemctl --user status "$SOCKET" --no-pager 2>&1 | tail -12; fail "$SOCKET is '$s', not active"; }
}
# unit_mode FILE: off when the socket unit is not installed, else local or open by its ListenStream line, else unknown.  What is installed, not what was asked.
unit_mode() {
  [ -f "$1" ] || { echo off; return 0; }
  case "$(sed -n 's/^ListenStream=//p' "$1" | head -1)" in
    127.0.0.1:*) echo local ;;
    0.0.0.0:*)   echo open ;;
    *)           echo unknown ;;
  esac
}

# ---- the ssh units (LSOLO 29).  Defined before the systemd checks because "ssh ... --print"
# needs no systemd at all.
ssh_port() {
  local p=4251
  if [ -n "${SDSOLO_TEST_SSH_PORT:-}" ]; then
    p="$SDSOLO_TEST_SSH_PORT"
    case "$p" in ''|*[!0-9]*) refuse "SDSOLO_TEST_SSH_PORT must be a number (got '$p')" ;; esac
    [ "$p" -ge 1024 ] && [ "$p" -le 65535 ] || refuse "SDSOLO_TEST_SSH_PORT must be 1024-65535"
    printf '\033[0;33m*** SDSOLO_TEST_SSH_PORT IS SET: the ssh port is %s, NOT 4251 (a test hook) ***\033[0m\n' "$p" >&2
  fi
  echo "$p"
}
ssh_sshd_path() {
  local s; s="$(command -v sshd 2>/dev/null || true)"
  [ -n "$s" ] || { [ -x /usr/sbin/sshd ] && s=/usr/sbin/sshd; }
  [ -n "$s" ] || return 1
  echo "$s"
}
ssh_socket_text() {   # ssh_socket_text MODE PORT
  local listen
  if [ "$1" = "open" ]; then listen="0.0.0.0:$2"; else listen="127.0.0.1:$2"; fi
  cat <<UNIT
[Unit]
Description=SD Core Solo for Linux (ssh listener, $1)

[Socket]
ListenStream=$listen
Accept=true

[Install]
WantedBy=sockets.target
UNIT
}
ssh_python_path() { command -v python3 2>/dev/null || echo /usr/bin/python3; }
# The unit starts the GUARD (solo-sshguard.py: three wrong passwords from one address within ten
# minutes lock that address for ten minutes, owner 2 Oct 2026), which runs "sshd -i -e -f
# <tree>/sshd/sshd_config" itself with the same connection.
ssh_template_text() {   # ssh_template_text TREE SSHD PYTHON
  cat <<UNIT
[Unit]
Description=SD Core Solo for Linux (one ssh connection)
Requires=$DAEMON
After=$DAEMON
CollectMode=inactive-or-failed

[Service]
UMask=0077
ExecStart=$3 $1/tools/solo-sshguard.py $1 $2
StandardInput=socket
StandardError=journal
SuccessExitStatus=5 255
UNIT
}
# ssh_apply TREE MODE: off removes the two units; local or open writes them and starts the socket.
ssh_apply() {
  local tree="$1" mode="$2" port sshd other
  # THE UNIT NAMES ARE ONE PAIR PER USER, NOT PER TREE.  Writing or removing them for a scratch tree
  # takes the real Solo's ssh away (found 2 Oct 2026: a test of this script against a scratch tree,
  # run on the owner's own user manager, removed his live listener and nothing said so).  So refuse to
  # replace or remove a pair that names another tree.
  # (Both unit formats name the tree: the earlier "sshd -i -f <tree>/sshd/sshd_config" and the guard's.)
  if [ -f "$UNITDIR/$SSH_TEMPLATE" ] && ! grep -qF -e " -f $tree/sshd/sshd_config" -e " $tree/tools/solo-sshguard.py " "$UNITDIR/$SSH_TEMPLATE"; then
    other="$(sed -n -e 's#^ExecStart=.* -f \(.*\)/sshd/sshd_config.*#\1#p' -e 's#^ExecStart=[^ ]* \(.*\)/tools/solo-sshguard.py .*#\1#p' "$UNITDIR/$SSH_TEMPLATE" | head -1)"
    refuse "the ssh units installed for this user belong to another Solo tree (${other:-unknown}); doing this for $tree would replace or remove them.  Remove them from that tree (solo-service.sh ssh ${other:-<tree>} off) first, if that is what you mean"
  fi
  systemctl --user disable --now "$SSH_SOCKET" >/dev/null 2>&1 || true
  rm -f "$UNITDIR/$SSH_SOCKET" "$UNITDIR/$SSH_TEMPLATE"
  if [ "$mode" = "off" ]; then
    systemctl --user daemon-reload || fail "daemon-reload"
    return 0
  fi
  [ -f "$tree/sshd/sshd_config" ] || fail "$tree/sshd/sshd_config is missing: run solo-ssh.sh setup $tree first"
  sshd="$(ssh_sshd_path)" || fail "sshd is not installed (the openssh-server package)"
  port="$(ssh_port)" || exit $?
  mkdir -p "$UNITDIR" || fail "mkdir $UNITDIR"
  ssh_socket_text "$mode" "$port" > "$UNITDIR/$SSH_SOCKET"
  [ -f "$tree/tools/solo-sshguard.py" ] || fail "$tree/tools/solo-sshguard.py is missing (the ssh guard); an upgrade installs it"
  ssh_template_text "$tree" "$sshd" "$(ssh_python_path)" > "$UNITDIR/$SSH_TEMPLATE"
  systemctl --user daemon-reload || fail "daemon-reload"
  systemctl --user enable --now "$SSH_SOCKET" 2>&1 | tail -2
  local s; s="$(systemctl --user is-active "$SSH_SOCKET" 2>&1)"
  [ "$s" = "active" ] || { systemctl --user status "$SSH_SOCKET" --no-pager 2>&1 | tail -12; fail "$SSH_SOCKET is '$s', not active"; }
}
# ---- the AI helper's units (LSOLO 66, Solo carry 15 of S.69 step 2).  A Unix socket in the user's runtime directory, mode 0600, and one short-lived
# "sd-ai" process per connection, AS THE USER (Solo has no other OS user: owner's answer of 23 Oct 2026, "same-user helper").  The socket has no network
# address and the helper does nothing until the administrator has turned the gate on, chosen a provider and given a model and a key, so the units are
# always written; "ai TREE --print" shows them and writes nothing.  No filesystem sandboxing (ProtectHome, ProtectSystem): a user manager cannot always
# make the namespaces it needs, and a unit that fails to start would take the whole feature away; what a user manager always allows is kept.
AI_SOCKET="sd-solo-ai.socket"
AI_TEMPLATE="sd-solo-ai@.service"
ai_socket_text() {
  cat <<UNIT
[Unit]
Description=SD Core Solo for Linux (the AI helper's socket)

[Socket]
ListenStream=%t/sd-solo-ai.sock
SocketMode=0600
Accept=true
MaxConnections=16

[Install]
WantedBy=sockets.target
UNIT
}
ai_template_text() {   # ai_template_text TREE PYTHON
  cat <<UNIT
[Unit]
Description=SD Core Solo for Linux (the AI helper, one request)

[Service]
StandardInput=socket
StandardOutput=socket
StandardError=journal
ExecStart=$2 $1/tools/sd-ai --state $1/ai --providers $1/tools/ai-providers
RuntimeMaxSec=330
UMask=0077
NoNewPrivileges=yes
RestrictAddressFamilies=AF_UNIX AF_INET AF_INET6
LockPersonality=yes
MemoryDenyWriteExecute=yes
UNIT
}
# ai_apply TREE: writes the two units and starts the socket.  One pair per user, as for ssh: refuse to replace a pair that names another tree.
ai_apply() {
  local tree="$1" other
  if [ -f "$UNITDIR/$AI_TEMPLATE" ] && ! grep -qF -e " $tree/tools/sd-ai " "$UNITDIR/$AI_TEMPLATE"; then
    other="$(sed -n 's#^ExecStart=[^ ]* \(.*\)/tools/sd-ai .*#\1#p' "$UNITDIR/$AI_TEMPLATE" | head -1)"
    refuse "the AI helper's units installed for this user belong to another Solo tree (${other:-unknown}); doing this for $tree would replace them"
  fi
  [ -f "$tree/tools/sd-ai" ] || fail "$tree/tools/sd-ai is missing (the AI helper); an upgrade installs it"
  systemctl --user disable --now "$AI_SOCKET" >/dev/null 2>&1 || true
  mkdir -p "$UNITDIR" || fail "mkdir $UNITDIR"
  ai_socket_text > "$UNITDIR/$AI_SOCKET"
  ai_template_text "$tree" "$(ssh_python_path)" > "$UNITDIR/$AI_TEMPLATE"
  systemctl --user daemon-reload || fail "daemon-reload"
  systemctl --user enable --now "$AI_SOCKET" 2>&1 | tail -2
  local s; s="$(systemctl --user is-active "$AI_SOCKET" 2>&1)"
  [ "$s" = "active" ] || { systemctl --user status "$AI_SOCKET" --no-pager 2>&1 | tail -12; fail "$AI_SOCKET is '$s', not active"; }
}
# ---- the daemon's two units (25 Oct 2026, carried from SD Core's sd.service and sd-lnxd.service).  Until now "sd-solo -start" forked sdlnxd inside the oneshot
# sd-solo.service, so the daemon sat in that unit's cgroup with nothing watching it: if it died, sessions that were lost were never cleared down until SD was
# restarted.  Now sd-solo.service runs "sd-solo -start -nodaemon" (no fork of the daemon) and wants sd-solo-lnxd.service, which runs the daemon in the foreground and
# starts it again two seconds after it fails.  Restart=on-failure and NOT always: "sd-solo -stop" ends the daemon with SIGTERM, which it answers by exiting 0, and a
# unit that restarted it would bring it back after every stop.  Systemd allows five starts of the unit in 60 seconds and refuses the sixth: EVERY start counts (a restart after a crash and an administrator's own "systemctl --user restart" alike), so the unit may be "failed" after a crash that follows several restarts of your own (reset-failed, then start).
# The daemon unit follows sd-solo.service: it starts after it (the segment sd-solo -start makes must exist) and stops with it (BindsTo=).  A second daemon is not
# possible: sdlnxd ends if the segment names a live one.  UMask=0077 as for every Solo unit.  The unit text is in these two functions so that "daemon --print" and the
# free test read what is written.
daemon_text() {   # daemon_text TREE
  cat <<UNIT
[Unit]
Description=SD Core Solo for Linux (daemon)
Documentation=file://$1/sd.conf
Wants=$LNXD

[Service]
Type=oneshot
RemainAfterExit=yes
UMask=0077
ExecStart=$1/bin/sd-solo -start -nodaemon
ExecStop=$1/bin/sd-solo -stop

[Install]
WantedBy=default.target
UNIT
}
lnxd_text() {   # lnxd_text TREE
  cat <<UNIT
[Unit]
Description=SD Core Solo for Linux (clean-up of lost sessions, sdlnxd)
After=$DAEMON
BindsTo=$DAEMON
StartLimitIntervalSec=60
StartLimitBurst=5

[Service]
Type=simple
ExecStart=$1/bin/sdlnxd
Restart=on-failure
RestartSec=2
UMask=0077
UNIT
}
daemon_write() {   # daemon_write TREE: the two files, nothing else
  mkdir -p "$UNITDIR" || fail "mkdir $UNITDIR"
  daemon_text "$1" > "$UNITDIR/$DAEMON" || fail "writing $UNITDIR/$DAEMON"
  lnxd_text "$1" > "$UNITDIR/$LNXD" || fail "writing $UNITDIR/$LNXD"
}
# daemon_apply TREE: the "daemon" subcommand.  One set of units per user, as for ssh and the AI helper: refuse to replace a daemon unit that names another tree
# (an earlier release's unit names bin/sd-solo or, before the rename, bin/sd).
daemon_apply() {
  local tree="$1" other
  if [ -f "$UNITDIR/$DAEMON" ] && ! grep -qF -e "=$tree/bin/sd-solo " -e "=$tree/bin/sd " "$UNITDIR/$DAEMON"; then   # the old name (bin/sd) is an earlier release's, before the rename
    other="$(sed -n 's#^ExecStart=\(.*\)/bin/sd[-a-z]* .*#\1#p' "$UNITDIR/$DAEMON" | head -1)"   # the old and the new name, to say whose tree it is
    refuse "the daemon unit installed for this user belongs to another Solo tree (${other:-unknown}); doing this for $tree would replace it"
  fi
  daemon_write "$tree"
  systemctl --user daemon-reload || fail "daemon-reload"
}
ssh_check_tree() {   # ssh_check_tree TREE
  case "$1" in /*) ;; *) refuse "HOME_DIR must be an absolute path (got '$1')" ;; esac
  [ -x "$1/bin/sd-solo" ]  || refuse "$1/bin/sd-solo is not there"
  [ -f "$1/.sdcoresolo" ] || refuse "$1 has no .sdcoresolo marker - not a Solo tree"
  case "$1" in *" "*|*"%"*|*'$'*) refuse "HOME_DIR contains a space, % or \$, which a unit file cannot carry safely: $1" ;; esac
}

# "ssh TREE MODE --print": the two units on stdout, nothing written, no systemctl.
if [ "${1:-}" = "ssh" ] && [ "$#" -eq 4 ] && [ "$4" = "--print" ]; then
  ssh_check_tree "$2"
  case "$3" in
    local|open) ;;
    off) echo "(ssh off: neither unit exists)"; exit 0 ;;
    *) refuse "the ssh mode must be off, local or open (got '$3')" ;;
  esac
  port="$(ssh_port)" || exit $?
  sshd="$(ssh_sshd_path)" || sshd="/usr/sbin/sshd"
  echo "# $SSH_SOCKET"; ssh_socket_text "$3" "$port"
  echo
  echo "# $SSH_TEMPLATE"; ssh_template_text "$2" "$sshd" "$(ssh_python_path)"
  exit 0
fi

# "api TREE MODE --print": the two API units on stdout, nothing written, no systemctl.
if [ "${1:-}" = "api" ] && [ "$#" -eq 4 ] && [ "$4" = "--print" ]; then
  ssh_check_tree "$2"
  case "$3" in
    local|open) ;;
    off) echo "(api off: neither unit exists)"; exit 0 ;;
    *) refuse "the api mode must be off, local or open (got '$3')" ;;
  esac
  port="$(api_port)" || exit $?
  echo "# $SOCKET"; api_socket_text "$3" "$port"
  echo
  echo "# $TEMPLATE"; api_template_text "$2"
  exit 0
fi

# "ai TREE --print": the AI helper's two units on stdout, nothing written, no systemctl (what the free test reads).
if [ "${1:-}" = "ai" ] && [ "$#" -eq 3 ] && [ "$3" = "--print" ]; then
  ssh_check_tree "$2"
  echo "# $AI_SOCKET"; ai_socket_text
  echo
  echo "# $AI_TEMPLATE"; ai_template_text "$2" "$(ssh_python_path)"
  exit 0
fi

# "daemon TREE --print": the daemon's two units on stdout, nothing written, no systemctl (what the free test reads).
if [ "${1:-}" = "daemon" ] && [ "$#" -eq 3 ] && [ "$3" = "--print" ]; then
  ssh_check_tree "$2"
  echo "# $DAEMON"; daemon_text "$2"
  echo
  echo "# $LNXD"; lnxd_text "$2"
  exit 0
fi

command -v systemctl >/dev/null || refuse "systemctl is not available"
systemctl --user is-system-running >/dev/null 2>&1 || {
  st="$(systemctl --user is-system-running 2>&1)"
  case "$st" in running|degraded) ;; *) refuse "the user systemd manager is not running (said: $st)" ;; esac
}

cmd="${1:-}"
case "$cmd" in
  install|remove|status|ssh|api|ai|daemon) shift ;;
  *) refuse "usage: bash $0 install HOME_DIR [--api off|local|open] [--ssh off|local|open] | ssh HOME_DIR off|local|open [--print] | ai HOME_DIR [--print] | daemon HOME_DIR [--print] | remove | status" ;;
esac

linger_state() { loginctl show-user "$USER" -p Linger --value 2>/dev/null || echo unknown; }

# LSOLO 32 (4 Oct 2026): "open" behind a running firewall reaches nobody until the port is allowed - measured on the Fedora VM, where it timed out at
# firewalld.  No sudo here (see the header), so the one command is printed, as for linger.  "Running" is asked of systemd, not of "firewall-cmd --state",
# which polkit refuses an ordinary user (Fedora 44).
# 03 Dec 26  S.333 (owner, 3 Dec 2026: "Every zone, as Windows"; SD Core 0adf0461) and the network audit's D7: one function for both doors (it was two
#            copies).  With firewalld the line names EVERY ACTIVE zone, runtime and saved, as SD Core's remote.ssh on / remote.api on and Solo's installer
#            add it; the ufw hint looks for /usr/sbin/ufw too, as the installer does since 22 Nov (an ordinary user's PATH on Debian has no /usr/sbin, so
#            the hint was never printed there).  Still no sudo: Solo's verbs run none, so the line is printed for an administrator to type.
#            test-install-solofwzones.sh runs it.
# FW-HINT-BEGIN
fw_hint() {   # fw_hint PORT - the line to type so that other computers reach PORT, when a firewall may stop them
  local p="$1"
  if command -v firewall-cmd >/dev/null 2>&1 && systemctl is-active --quiet firewalld 2>/dev/null; then
    echo "firewalld is running: allow TCP $p in every active zone or nothing outside this computer reaches it:"
    echo "    for z in \$(sudo firewall-cmd --get-active-zones | grep -v '^[[:space:]]' | awk '{print \$1}'); do sudo firewall-cmd --zone=\"\$z\" --add-port=$p/tcp && sudo firewall-cmd --permanent --zone=\"\$z\" --add-port=$p/tcp; done"
  elif command -v ufw >/dev/null 2>&1 || [ -x /usr/sbin/ufw ]; then
    echo "if ufw is active, allow TCP $p or nothing outside this computer reaches it:"
    echo "    sudo ufw allow $p/tcp"
  fi
}
# FW-HINT-END

# 3 Dec 26 dm  S.336 (owner, 3 Dec 2026: "assume the user has [sudo] capability ... follow core where possible"; "A helper, like Core's"): when the
#              install was answered with remote access it put root's helper /usr/local/sbin/sd-solo-fw (gplbld/solo-fw.sh) and a sudoers rule that lets this
#              user run exactly "open|close|show api|ssh".  Then open lets the port through the firewall (every active firewalld zone, or ufw) as SD Core's
#              remote.api on does, and local / off take it out again, as SD Core's local / off do.  The helper writes nothing of the user's: what it ADDED
#              or REMOVED is recorded here, as the user, in <home>/fw-zones (the record the installer and deletesdsolo.sh keep).  With no helper (an install
#              without remote access) open prints the line to type, as before.  sudo -n: never a password prompt from inside SD.
# FW-DOOR-BEGIN
FW_HELPER="${SD_SOLO_FW:-/usr/local/sbin/sd-solo-fw}"
fw_door() {   # fw_door open|close api|ssh HOME_DIR -> 0 the helper ran and said DONE; 1 no helper (or sudo refused it); 2 the helper failed
  local act="$1" door="$2" rec="$3/fw-zones" out line p w
  [ -x "$FW_HELPER" ] || return 1
  out="$(sudo -n "$FW_HELPER" "$act" "$door" 2>/dev/null)" || true
  [ -n "$out" ] || return 1
  if [ ! -f "$rec" ] && printf '%s\n' "$out" | grep -q '^ADDED '; then
    printf '%s\n' '# The firewall rules SD Core Solo added (installsdsolo.sh, remote.api, remote.ssh): "PORT/PROTO ZONE" a firewalld zone, "PORT/PROTO (ufw)" ufw.  deletesdsolo.sh removes exactly these.' > "$rec" && chmod 600 "$rec"
  fi
  while IFS= read -r line; do
    case "$line" in
      "ADDED "*|"REMOVED "*|"HAS "*) echo "firewall       : ${line,,}" ;;
      NONE) echo "firewall       : none installed (ufw or firewalld): nothing to let through" ;;
    esac
    set -- $line
    p="${2:-}"; w="${3:-}"
    case "$line" in
      "ADDED "*) { [ -f "$rec" ] && [ ! -L "$rec" ] && ! grep -qxF -- "$p $w" "$rec"; } && printf '%s %s\n' "$p" "$w" >> "$rec" ;;
      "REMOVED "*) if [ -f "$rec" ] && [ ! -L "$rec" ]; then grep -vxF -- "$p $w" "$rec" > "$rec.new" && mv -f "$rec.new" "$rec"; chmod 600 "$rec"; fi ;;
    esac
  done <<< "$out"
  printf '%s\n' "$out" | tail -1 | grep -q '^SD-SOLO-FW DONE$' && return 0
  echo "firewall       : the helper could not change it ($(printf '%s\n' "$out" | tail -1))"
  return 2
}
# FW-DOOR-END

if [ "$cmd" = "ssh" ]; then
  [ "$#" -eq 2 ] || refuse "usage: bash $0 ssh HOME_DIR off|local|open [--print]"
  ssh_check_tree "$1"
  case "$2" in off|local|open) ;; *) refuse "the ssh mode must be off, local or open (got '$2')" ;; esac
  ssh_apply "$1" "$2"
  if [ "$2" = "open" ]; then fw_door open ssh "$1"; [ $? -eq 1 ] && fw_hint "$(ssh_port)"
  else fw_door close ssh "$1" || true; fi
  echo "SOLO SSH LISTENER $2"
  exit 0
fi

if [ "$cmd" = "api" ]; then
  [ "$#" -eq 2 ] || refuse "usage: bash $0 api HOME_DIR off|local|open [--print]"
  ssh_check_tree "$1"
  case "$2" in off|local|open) ;; *) refuse "the api mode must be off, local or open (got '$2')" ;; esac
  api_apply "$1" "$2"
  # "open" behind a running firewall reaches nobody until the port is allowed: through the helper when the install put it (S.336), else the line is printed
  if [ "$2" = "open" ]; then fw_door open api "$1"; [ $? -eq 1 ] && fw_hint "$(api_port)"
  else fw_door close api "$1" || true; fi
  echo "SOLO API LISTENER $2"
  exit 0
fi

if [ "$cmd" = "ai" ]; then
  [ "$#" -eq 1 ] || refuse "usage: bash $0 ai HOME_DIR [--print]"
  ssh_check_tree "$1"
  ai_apply "$1"
  echo "SOLO AI HELPER SOCKET READY"
  exit 0
fi

if [ "$cmd" = "daemon" ]; then
  [ "$#" -eq 1 ] || refuse "usage: bash $0 daemon HOME_DIR [--print]"
  ssh_check_tree "$1"
  daemon_apply "$1"
  echo "SOLO DAEMON UNITS WRITTEN"
  exit 0
fi

if [ "$cmd" = "status" ]; then
  echo "unit directory : $UNITDIR"
  for u in "$DAEMON" "$LNXD" "$SOCKET" "$TEMPLATE" "$SSH_SOCKET" "$SSH_TEMPLATE" "$AI_SOCKET" "$AI_TEMPLATE"; do
    [ -f "$UNITDIR/$u" ] && echo "  present      : $u" || echo "  absent       : $u"
  done
  echo "daemon         : $(systemctl --user is-active "$DAEMON" 2>&1)   (enabled: $(systemctl --user is-enabled "$DAEMON" 2>&1))"
  echo "sdlnxd         : $(systemctl --user is-active "$LNXD" 2>&1)"
  echo "api socket     : $(systemctl --user is-active "$SOCKET" 2>&1)"
  echo "ssh socket     : $(systemctl --user is-active "$SSH_SOCKET" 2>&1)"
  echo "api mode       : $(unit_mode "$UNITDIR/$SOCKET")"
  echo "ssh mode       : $(unit_mode "$UNITDIR/$SSH_SOCKET")"
  echo "ai socket     : $(systemctl --user is-active "$AI_SOCKET" 2>&1)"
  echo "linger         : $(linger_state)"
  exit 0
fi

if [ "$cmd" = "remove" ]; then
  echo "removing the SD Core Solo for Linux user units"
  systemctl --user disable --now "$SSH_SOCKET" >/dev/null 2>&1 || true
  systemctl --user disable --now "$AI_SOCKET" >/dev/null 2>&1 || true
  systemctl --user disable --now "$SOCKET" >/dev/null 2>&1 || true
  # the clean-up daemon's unit first, so that it is not restarted while SD is being taken down; it has no [Install] section, so there is nothing to disable
  systemctl --user stop "$LNXD" >/dev/null 2>&1 || true
  systemctl --user disable --now "$DAEMON" >/dev/null 2>&1 || true
  for u in "$SSH_SOCKET" "$SSH_TEMPLATE" "$AI_SOCKET" "$AI_TEMPLATE" "$SOCKET" "$TEMPLATE" "$LNXD" "$DAEMON"; do rm -f "$UNITDIR/$u"; done
  systemctl --user daemon-reload || fail "daemon-reload"
  for u in "$DAEMON" "$SOCKET" "$SSH_SOCKET" "$AI_SOCKET"; do
    [ -f "$UNITDIR/$u" ] && fail "$UNITDIR/$u is still there"
  done
  [ -f "$UNITDIR/$LNXD" ] && fail "$UNITDIR/$LNXD is still there"
  echo "linger is left as it was ($(linger_state)); this script never disables it."
  echo "SOLO SERVICE REMOVED"
  exit 0
fi

# ---- install
[ "$#" -ge 1 ] || refuse "usage: bash $0 install HOME_DIR [--api off|local|open] [--ssh off|local|open]"
H="$1"; shift
ssh_check_tree "$H"

api="off"; ssh="off"; port="4249"; want_linger="no"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --enable-linger) want_linger="yes"; shift ;;
    --api)      [ "$#" -ge 2 ] || refuse "--api needs off, local or open"; api="$2"; shift 2 ;;
    --ssh)      [ "$#" -ge 2 ] || refuse "--ssh needs off, local or open"; ssh="$2"; shift 2 ;;
    *) refuse "unknown argument: $1" ;;
  esac
done
case "$api" in off|local|open) ;; *) refuse "--api must be off, local or open (got '$api')" ;; esac
case "$ssh" in off|local|open) ;; *) refuse "--ssh must be off, local or open (got '$ssh')" ;; esac
if [ -n "${SDSOLO_TEST_API_PORT:-}" ]; then
  port="$SDSOLO_TEST_API_PORT"
  case "$port" in ''|*[!0-9]*) refuse "SDSOLO_TEST_API_PORT must be a number (got '$port')" ;; esac
  [ "$port" -ge 1024 ] && [ "$port" -le 65535 ] || refuse "SDSOLO_TEST_API_PORT must be 1024-65535"
  printf '\033[0;33m*** SDSOLO_TEST_API_PORT IS SET: the API port is %s, NOT 4249 (a test hook) ***\033[0m\n' "$port" >&2
fi

echo "solo-service inputs:"
echo "  tree       : $H"
echo "  unit dir   : $UNITDIR"
echo "  api        : $api (port $port)"
echo "  ssh        : $ssh$([ "$ssh" = off ] || echo " (port $(ssh_port))")"
echo "  running as : $(id -un) (uid $(id -u))"

mkdir -p "$UNITDIR" || fail "mkdir $UNITDIR"

# A daemon this tree's own binary started earlier (solo-stage.sh leaves one running)
# would make the unit's "sd -start" fail ("already up"), so stop THAT one first.
"$H/bin/sd-solo" -stop >/dev/null 2>&1 || true

daemon_write "$H"

# Re-running install to CHANGE the API (off, local, open, another port) must not leave the
# old listener behind: stop and disable the socket unit before its file is rewritten or
# removed (measured 30 Sep 26: after "--api off" systemd still reported the removed unit
# "active", and a changed address was not applied until the unit was restarted).
systemctl --user disable --now "$SOCKET" >/dev/null 2>&1 || true
rm -f "$UNITDIR/$SOCKET" "$UNITDIR/$TEMPLATE"
if [ "$api" != "off" ]; then
  api_socket_text "$api" "$port" > "$UNITDIR/$SOCKET" || fail "writing $UNITDIR/$SOCKET"
  api_template_text "$H" > "$UNITDIR/$TEMPLATE" || fail "writing $UNITDIR/$TEMPLATE"
fi

systemctl --user daemon-reload || fail "daemon-reload"
systemctl --user enable --now "$DAEMON" 2>&1 | tail -2
sleep 1
d_state="$(systemctl --user is-active "$DAEMON" 2>&1)"
[ "$d_state" = "active" ] || { systemctl --user status "$DAEMON" --no-pager 2>&1 | tail -12; fail "$DAEMON is '$d_state', not active"; }
# sd-solo.service wants the clean-up daemon's unit and that unit starts after it, so give it a few seconds to be up
l_state="$(systemctl --user is-active "$LNXD" 2>&1)"
for _ in 1 2 3 4 5; do
  [ "$l_state" = "active" ] && break
  sleep 1
  l_state="$(systemctl --user is-active "$LNXD" 2>&1)"
done
[ "$l_state" = "active" ] || { systemctl --user status "$LNXD" --no-pager 2>&1 | tail -12; fail "$LNXD is '$l_state', not active"; }
echo "  sdlnxd     : $LNXD $l_state (started again if it dies)"

if [ "$api" != "off" ]; then
  systemctl --user enable --now "$SOCKET" 2>&1 | tail -2
  s_state="$(systemctl --user is-active "$SOCKET" 2>&1)"
  [ "$s_state" = "active" ] || { systemctl --user status "$SOCKET" --no-pager 2>&1 | tail -12; fail "$SOCKET is '$s_state', not active"; }
fi

# The ssh units; ssh_apply also removes a pair left by an earlier install when this one says off.
ssh_apply "$H" "$ssh"

# The AI helper's socket (LSOLO 66): always written, inert until the administrator has set the AI up (set.ai).
ai_apply "$H"
echo "  ai helper  : socket $(systemctl --user is-active "$AI_SOCKET" 2>&1) (off until set.ai gate on)"

lg="$(linger_state)"
if [ "$lg" != "yes" ] && [ "$want_linger" = "yes" ]; then
  echo "linger is '$lg': running loginctl enable-linger (no sudo; --enable-linger was given)"
  loginctl enable-linger "$USER" 2>&1 | tail -2 || true
  lg="$(linger_state)"
fi
if [ "$lg" != "yes" ]; then
  echo
  echo "LINGER IS NOT ENABLED.  SD runs while you are signed in, and stops when your last"
  echo "session ends - remote access while you are signed out will NOT work.  As an"
  echo "administrator, once:"
  echo
  echo "    sudo loginctl enable-linger $USER"
  echo
fi

echo "SOLO SERVICE READY daemon=$d_state api=$api ssh=$ssh linger=$lg"
