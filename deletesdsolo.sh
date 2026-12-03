#!/bin/bash
#
# SD Core Solo for Linux - delete script
#   (c) 2026 Donald Montaine.  Released under the Blue Oak Model License 1.0.0,
#   a copy can be found on the web here: https://blueoakcouncil.org/license/1.0.0
#
#   bash deletesdsolo.sh [--home DIR] [--keep-data | --delete-data] [--yes]
#
# Removes SD Core Solo for Linux for the user who runs it: the systemd user units,
# the running daemon, the ~/.local/bin/sd and sd-solo commands, the ssh key lines an earlier
# release added to your ~/.ssh/authorized_keys, the old sshd_config.d block (sudo, only if it
# exists), Solo's own PAM service /etc/pam.d/sd-solo-ssh-<you> (sudo, only if it exists -
# SELinux machines, LSOLO 31), and the installation directory (which holds Solo's own ssh directory: its host
# key and key file).  Run as YOUR OWN USER, never as root.  If the systemd user units cannot be removed (their files are
# still there), the script STOPS before it removes the installation or your data: a tree that is gone while its units
# are still enabled is worse than a tree that is still there.
#
# YOUR DATA AND CONFIGURATION.  The account's files live in <home>/user_accounts/sduser and
# the configuration is <home>/sd.conf.  --keep-data LEAVES BOTH WHERE THEY ARE, with what SD Core's keep cycle
# keeps (S.234 N9, owner 14 Nov 2026: "N9 same as core"): the passwords ($cred), the audit trail (audit and its
# rotated copies), the API's TLS identity (sd-tls), the ssh server's host key and your keys (sshd), the AI
# settings and keys (ai), the SDNet logins (netlogins), where sessions start (start.default), and, if you made
# them, newvoc.mods and voc_removed.saved.  It removes everything else in <home> (programs, system files,
# and GLOBAL.BP.OUT, which an SD Core server puts back); --delete-data removes <home> whole.  Asked when neither is given; with no terminal to ask on, the
# data is KEPT (nothing is deleted unasked, as in Windows Solo's silent uninstall).  06 Oct 2026 (LSOLO 39,
# owner: "the uninstaller leaves the data in place" and "you and windows should handle removal
# and reinstall the same way"): what is left is data and configuration, not an installation, and
# a stamp, <home>/.sdcore-kept, says which release made it.  A new install into <home> finds it
# and OFFERS to reload it (installsdsolo.sh; --reload-data, --start-clean); a reload keeps the
# passwords and asks for none.  To remove what was kept for good: rm -rf <home>.
#
# Linger is left as it is: it is a persistent setting of your account and other things
# may rely on it.  The firewall rules the installer added for 4249 and 4251 stay with kept data and are removed with deleted
# data (S.283; this line said "not removed" until 3 Dec 2026, audit G6).
# 03 Dec 2026 (S.333, owner: "Every zone, as Windows"; carried from SD Core 0adf0461): the rules come out of exactly the firewalld zones
# <home>/fw-zones records (no record: the default zone, as before), runtime and saved, a stopped firewalld's saved configuration too; a zone
# closed by hand is said and left; ufw's rule is found with "ufw show added", which lists it while ufw is inactive too, and only the rule
# for every address is removed, never one the administrator narrowed.  fw-zones stays with kept data.  SOLO-FIREWALL below.
#
# The last line of a good run is "SOLO DELETE COMPLETE <home>".
# EXIT: 0 done; 1 a step failed; 2 refused to start.

set -uo pipefail

RED='\033[0;31m'; YELLOW='\033[0;33m'; NC='\033[0m'
say()  { printf '%s\n' "$*"; }
warn() { printf '%b%s%b\n' "$YELLOW" "$*" "$NC"; }
refuse() { printf '%bREFUSED: %s%b\n' "$RED" "$*" "$NC" >&2; exit 2; }
# RESTORE-WARN-BEGIN
# 22 Nov 26  S.292 (owner, 21 Nov 2026, Windows chat, relayed T0800: "if the admin says not to delete during a deletion then the system should be put
#            back exactly as it was before the uninstall.  If that is impossible then the admin needs to be warned during the install the exact steps they
#            must take to restore the system exactly as it was." and "If there are warnings they should not be buried in other text.  They need to be
#            explicit, stand out so that they can not be missed."): every restore that did not happen is collected and printed ONCE, as a boxed bold red
#            block with the exact command for each.  This block is the same text in installsdcore.sh and deletesdcore.sh (test-install-restorewarn.sh
#            holds the two equal).  A record is WHAT and COMMAND joined by a tab.  When $SD_RESTORE_WARN_FILE is set each record is also appended there,
#            which is how the install-over carries the uninstaller's records into its own closing block.
restore_warns=()
restore_warn() {   # restore_warn WHAT [COMMAND]: collect one record
    restore_warns+=("$1"$'\t'"${2:-}")
    if [ -n "${SD_RESTORE_WARN_FILE:-}" ]; then printf '%s\t%s\n' "$1" "${2:-}" >> "$SD_RESTORE_WARN_FILE" || true; fi
}
restore_warn_import() {   # restore_warn_import FILE: collect the records another script wrote there
    local line
    [ -f "$1" ] || return 0
    while IFS= read -r line || [ -n "$line" ]; do
        [ -n "$line" ] || continue
        case "$line" in *$'\t'*) restore_warns+=("$line") ;; *) restore_warns+=("$line"$'\t') ;; esac
    done < "$1"
}
# 22 Nov 26  S.299 (owner: "use the same wording and format that windows is using"): the layout and words are SD Core for Windows' (its sd.iss
#            KeptMsg, the owner's approved layout).  WHAT is the item's heading in capitals and COMMAND is ONE line a person types at the colon
#            prompt, which that verb accepts from that person; the records of one heading are one item, its commands in the order collected.
restore_warn_block() {   # restore_warn_block HOW: print every item in bold red, HOW under its heading; print nothing when there are none
    local n=0 rec other title shown seen=$'\n'
    [ "${#restore_warns[@]}" -gt 0 ] || return 0
    printf '\n\033[1;31mWARNING: SOME SETTINGS NEED TO BE FIXED.\n\n'
    for rec in "${restore_warns[@]}"; do
        title="${rec%%$'\t'*}"
        case "$seen" in *$'\n'"$title"$'\n'*) continue ;; esac
        seen+="$title"$'\n'
        n=$((n + 1))
        printf '%s. %s\n%s\nAt the colon prompt type:\n' "$n" "$title" "$1"
        shown=$'\n'
        for other in "${restore_warns[@]}"; do
            [ "${other%%$'\t'*}" = "$title" ] || continue
            case "$shown" in *$'\n'"$other"$'\n'*) continue ;; esac   # collected twice (both scripts of an install-over): typed once
            shown+="$other"$'\n'
            printf '     %s\n' "${other#*$'\t'}"
        done
        printf '\n'
    done
    printf '\033[0m'
}
# RESTORE-WARN-END
fail()   { printf '%bFAILED at: %s%b\n' "$RED" "$*" "$NC" >&2; exit 1; }

# BEGIN keep_prune
# keep_prune DIR: what --keep-data leaves in DIR.  24 Oct 2026 (PAL-36, the owner: "build the keep cycle"): the account folders, sd.conf and, when it is a REAL
# directory, newvoc.mods - the administrator's site-local VOC additions (QM4 gap 501), which are the user's work and not part of the installation, as in SD Core,
# where the remover saves @sdsys/newvoc.mods and the installer puts it back.  A file or a link called newvoc.mods is not kept: it is not what the VOC reads.
# 9 Nov 2026 (Solo carry 22, SD Core's S.87 VOC deletion list): voc_removed.saved too, on the same terms - the copies the VOC update saved of the records it
# removed from the account's VOC, which RESTORE.VOC puts back (SD Core's remover keeps it the same way).
# 14 Nov 2026 (S.234 N9, the owner: "N9 same as core"): what SD Core's keep cycle keeps when the accounts are kept is kept here too, each in Solo's own place:
# the credential register $cred (a reload asks for no password), the audit trail (audit and its rotated audit.<date>-<time> copies), the API's TLS identity
# sd-tls (clients pin it), the ssh server's directory sshd (its host key, which clients pin, and the authorized keys), the AI settings and keys ai, the SDNet
# logins netlogins, and start.default (where sessions start).  A directory is kept only when it is a REAL directory and a file only when it is a regular file:
# a link of any of these names goes with the installation, as a link called newvoc.mods always has.
# 17 Nov 2026 (S.247, scheduled jobs): the job definitions $jobs too, on the same terms.  Their timers are removed with the other units; a reload's
# install gives every kept definition its timer again (solo-stage.sh, set.job restore).
# 20 Nov 2026 (S.278, the owner, Windows chat: Keep should carry what the administrator turned on - "yes"): the account register `accounts` too, on the same
# terms (a real directory), as SD Core's keep cycle keeps its whole register.  Only the administrator's switches are read back from it (solo-stage.sh, REGISTER-CARRY).
# Returns find's status.  (An empty array is expanded with the + form: bash before 4.4 calls "${keep[@]}" unbound under set -u.)
keep_prune() {
  local d="$1" n
  local -a keep=()
  for n in newvoc.mods voc_removed.saved '$cred' '$jobs' accounts sd-tls sshd ai netlogins; do
    if [ -d "$d/$n" ] && [ ! -L "$d/$n" ]; then keep+=(! -name "$n"); fi
  done
  for n in "$d"/audit "$d"/audit.* "$d"/start.default "$d"/doors.saved; do   # 22 Nov 26 (S.282): doors.saved, the API and ssh doors as they were
    if [ -f "$n" ] && [ ! -L "$n" ]; then keep+=(! -name "${n##*/}"); fi
  done
  # 22 Nov 26 (S.287, the outcome audit with Windows: SOLO P5 lost them on both products): the administrator's PDF reader allow-list (viewers), the
  # documents DOCS.INSTALL put in pdf/, and a managed computer's denied commands (solo.policy), on the same terms (a real file or directory).
  for n in solo.policy pdf; do
    if [ -d "$d/$n" ] && [ ! -L "$d/$n" ]; then keep+=(! -name "$n"); fi
  done
  if [ -f "$d/viewers" ] && [ ! -L "$d/viewers" ]; then keep+=(! -name viewers); fi
  # 3 Dec 26 (S.333): fw-zones, the record of the firewall rules the installer added, which stay with kept data (S.283), on the same terms (a regular file).
  if [ -f "$d/fw-zones" ] && [ ! -L "$d/fw-zones" ]; then keep+=(! -name fw-zones); fi
  find "$d" -mindepth 1 -maxdepth 1 ! -name user_accounts ! -name sd.conf ${keep[@]+"${keep[@]}"} -exec rm -rf {} +
}
# END keep_prune

[ "$(id -u)" -ne 0 ] || refuse "run this as your own user, not root"

# ---- options
H=""; data=""; assume_yes=0; from_copy=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --home)        [ "$#" -ge 2 ] || refuse "--home needs a directory"; H="$2"; shift 2 ;;
    --keep-data)   data="keep"; shift ;;
    --delete-data) data="delete"; shift ;;
    --yes)         assume_yes=1; shift ;;
    --from-copy)   from_copy=1; shift ;;
    -h|--help)     sed -n '2,34p' "$0"; exit 0 ;;
    *) refuse "unknown option: $1" ;;
  esac
done

# ---- which tree.  Default: the tree this script sits in (<home>/tools/deletesdsolo.sh),
# else ~/SDCoreSolo.
if [ -z "$H" ]; then
  self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  if [ -f "$self_dir/../.sdcoresolo" ]; then H="$(cd "$self_dir/.." && pwd)"; else H="$HOME/SDCoreSolo"; fi
fi
case "$H" in /*) ;; *) refuse "--home must be an absolute path (got '$H')" ;; esac
[ -f "$H/.sdcoresolo" ] || refuse "$H is not an SD Core Solo for Linux tree (no .sdcoresolo marker); nothing was changed"
# A last defence against a wrong path: never the home directory itself, "/" or a top-level directory.
[ "$H" != "$HOME" ] && [ "$H" != "/" ] && [ "$(printf '%s' "$H" | tr -cd '/' | wc -c)" -ge 2 ] \
  || refuse "$H is not a plausible install directory"

# ---- do not delete the tree we are running from: run from a copy.
if [ "$from_copy" -eq 0 ]; then
  case "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/" in
    "$H"/*)
      tmp="$(mktemp -t deletesdsolo.XXXXXX)" || refuse "cannot make a temporary copy of this script"
      cp "${BASH_SOURCE[0]}" "$tmp" || refuse "cannot copy this script to $tmp"
      extra=()
      [ -z "$data" ] || extra+=("--${data}-data")
      [ "$assume_yes" -eq 0 ] || extra+=(--yes)
      exec bash "$tmp" --home "$H" --from-copy "${extra[@]}"
      ;;
  esac
fi

interactive=0; [ -t 0 ] && [ -r /dev/tty ] && interactive=1

say
say "SD Core Solo for Linux - delete"
say "  tree        : $H"
say "  running as  : $(id -un)"
[ -f "$H/.sdcore-install" ] && sed 's/^/  installed   : /' "$H/.sdcore-install" | head -3
say

AK="$HOME/.ssh/authorized_keys"
FORCED="command=\"$H/bin/sd-solo\",restrict,pty "
FORCED_OLD="command=\"$H/bin/sd\",restrict,pty "   # lines an install before the 2 Oct 26 rename wrote
n_keys=0
[ -f "$AK" ] && n_keys="$(grep -cF -e "$FORCED" -e "$FORCED_OLD" "$AK" 2>/dev/null || true)"
DROPIN="/etc/ssh/sshd_config.d/50-sd-solo-$(id -un).conf"
# LSOLO 31: Solo's own PAM service where SELinux is enabled (solo-ssh.sh pam); removed only when it
# carries Solo's marker line.
PAMFILE="/etc/pam.d/sd-solo-ssh-$(id -un)"
pam_ours=0
[ -f "$PAMFILE" ] && grep -qF '# SD Core for Linux Solo: the PAM service of' "$PAMFILE" 2>/dev/null && pam_ours=1
# 02 Oct 26 - THE COMMAND NAMES (owner, 1 Oct 2026).  "sd-solo" is a link to this tree's
# bin/sd-solo.  "sd" is NOT this product's name any more, but an install before the rename made
# ~/.local/bin/sd (a link to this tree's old bin/sd, or a launcher naming it), and an upgrade
# that did not run leaves it.  Each is removed only when it is this tree's: a launcher is
# recognised by its marker line AND by naming this tree's old binary, so a file of yours,
# another tree's launcher or a link elsewhere is never touched.  The link to the NEW name
# is also recognised when it points at the OLD one.
# (gplbld/test-launcher-units.py cuts the lines between the markers out of this file and runs them.)
# BEGIN link_detect
link="$HOME/.local/bin/sd"
solo_link="$HOME/.local/bin/sd-solo"
link_ours=0; solo_link_ours=0
if [ -L "$link" ]; then
  [ "$(readlink "$link")" = "$H/bin/sd" ] && link_ours=1
elif [ -f "$link" ] && grep -qF 'SD Core for Linux Solo launcher.' "$link" 2>/dev/null && grep -qF "'$H/bin/sd'" "$link" 2>/dev/null; then
  link_ours=1
fi
if [ -L "$solo_link" ]; then
  case "$(readlink "$solo_link")" in "$H/bin/sd-solo"|"$H/bin/sd") solo_link_ours=1 ;; esac
fi
# END link_detect

say "This will remove:"
say "  - the systemd user units (sd-solo.service, the API and ssh sockets) and stop SD"
say "  - the installation directory $H"
[ "$link_ours" -eq 1 ] && say "  - the command $link"
[ "$solo_link_ours" -eq 1 ] && say "  - the link $solo_link"
[ "${n_keys:-0}" -gt 0 ] && say "  - $n_keys ssh key line(s) in $AK that force sd (your other keys are untouched)"
[ -f "$DROPIN" ] && say "  - $DROPIN (needs sudo)"
[ "$pam_ours" -eq 1 ] && say "  - $PAMFILE, Solo's PAM service (needs sudo)"
say

if [ -z "$data" ]; then
  if [ "$interactive" -eq 1 ]; then
    say "Your data is the account's files in $H/user_accounts/sduser; your configuration is $H/sd.conf."
    # 1 Dec 26 (S.316 stage 2): Enter keeps, as Core's "Keep your existing accounts? (Y/n)" and both Windows uninstallers' Keep; an answer
    #            that is neither asks again (it was a refusal, and Enter refused: a behaviour Core does not have).
    while :; do
      read -r -p "Keep them (left where they are, for a new install to reload) or delete them? (Keep/delete) " data < /dev/tty || refuse "no answer; nothing was changed"
      case "$data" in ""|keep|KEEP|Keep|k|K) data="keep"; break ;; delete|DELETE|Delete) data="delete"; break ;; *) say "Please answer keep or delete." ;; esac
    done
  else
    # LSOLO 39 (agreed with Windows Solo, whose silent uninstall does the same): nothing is deleted unasked.
    data="keep"
    say "There is no terminal to ask on and neither --keep-data nor --delete-data was given: keeping your data and configuration (--delete-data removes them)."
  fi
fi
if [ "$assume_yes" -eq 0 ] && [ "$interactive" -eq 1 ]; then
  read -r -p "Continue? [y/N] " a < /dev/tty
  case "$a" in y|Y|yes|YES) ;; *) refuse "cancelled by you; nothing was changed" ;; esac
fi

# BEGIN remove_units
# 25 Oct 26 - THE UNITS ARE REMOVED OR THE TREE IS NOT.  The real-install witness (the VM, a guest-control shell with no user-manager environment) found that
# "solo-service.sh remove" refuses when the shell does not say where the user's systemd manager is (no XDG_RUNTIME_DIR, no D-Bus address: ssh without a session, cron), that its
# output went through "| tail -2", and that this script then went on and deleted the tree - leaving sd-solo.service (enabled and wanted by default.target), the daemon unit and the
# AI units pointing at nothing.  Now: (1) the environment is filled in from /run/user/<uid> when the manager is there; (2) a "remove" that fails is followed by removing the unit
# files and their links by hand (a manager that cannot be reached runs nothing from them); (3) if any is still left the script STOPS before it touches anything else.
user_manager_env() {   # user_manager_env RUNDIR: point systemctl --user at the manager this user already has, when the shell did not say where it is
  local run="$1"
  if [ -z "${XDG_RUNTIME_DIR:-}" ] && [ -d "$run" ]; then export XDG_RUNTIME_DIR="$run"; fi
  if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -S "$XDG_RUNTIME_DIR/bus" ]; then export DBUS_SESSION_BUS_ADDRESS="unix:path=$XDG_RUNTIME_DIR/bus"; fi
  return 0
}
unit_files_left() {   # unit_files_left UNITDIR: the Solo unit files and the links that enable them, one path per line (only names that begin sd-solo)
  local d="$1" f
  for f in "$d"/sd-solo*.service "$d"/sd-solo*.socket "$d"/sd-solo*.timer "$d"/*.wants/sd-solo*.service "$d"/*.wants/sd-solo*.socket "$d"/*.wants/sd-solo*.timer; do
    if [ -e "$f" ] || [ -L "$f" ]; then printf '%s\n' "$f"; fi
  done
}
remove_unit_files() {   # remove_unit_files UNITDIR
  local f
  while IFS= read -r f; do rm -f "$f"; done < <(unit_files_left "$1")
}
# 17 Nov 26 (S.247): the scheduled jobs' units (sd-solo-job-<name>.timer and .service, written by set.job) go FIRST, each timer disabled and stopped
# and a running job stopped, so that no job starts while SD is being taken down; solo-service.sh does not know them.  Their definitions ($jobs) are
# data: --keep-data keeps them and a reload's install gives them their timers again.
remove_job_units() {   # remove_job_units UNITDIR
  local d="$1" f
  for f in "$d"/sd-solo-job-*.timer; do
    if [ -e "$f" ] || [ -L "$f" ]; then systemctl --user disable --now "${f##*/}" >/dev/null 2>&1 || true; fi
  done
  for f in "$d"/sd-solo-job-*.service; do
    if [ -e "$f" ] || [ -L "$f" ]; then systemctl --user stop "${f##*/}" >/dev/null 2>&1 || true; fi
  done
  rm -f "$d"/sd-solo-job-*.timer "$d"/sd-solo-job-*.service "$d"/*.wants/sd-solo-job-*.timer
}
remove_units_step() {   # remove_units_step TREE UNITDIR: 0 when no unit file of Solo's is left, 1 when one is
  local tree="$1" unitdir="$2" out rc
  remove_job_units "$unitdir"
  if [ -f "$tree/tools/solo-service.sh" ]; then
    out="$(bash "$tree/tools/solo-service.sh" remove 2>&1)"; rc=$?
    printf '%s\n' "$out" | tail -2
    if [ "$rc" -ne 0 ]; then
      warn "solo-service.sh could not remove the systemd user units (status $rc): removing their files directly"
      remove_unit_files "$unitdir"
      systemctl --user daemon-reload 2>/dev/null || true
    fi
  else
    # the clean-up daemon's own unit first, so that it is not restarted while SD is being taken down (it has no [Install] section: nothing to disable)
    systemctl --user stop sd-solo-lnxd.service >/dev/null 2>&1 || true
    systemctl --user disable --now sd-solo-ssh.socket sd-solo-ai.socket sd-solo-api.socket sd-solo.service >/dev/null 2>&1 || true
    remove_unit_files "$unitdir"
    systemctl --user daemon-reload 2>/dev/null || true
  fi
  [ -z "$(unit_files_left "$unitdir")" ]
}
# END remove_units

# ---- 1. the service and the daemon
user_manager_env "/run/user/$(id -u)"
UNITDIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
# 22 Nov 26 (S.282; owner, 21 Nov 2026: "settings do not get changes after delete and install if the user chooses keep data"; Windows SOLO 85 was the
#            same defect): the API and ssh doors are the socket units removed just below, so with --keep-data they are noted first, as they ARE (read from
#            each unit's ListenStream line, as solo-service.sh's unit_mode reads them), in doors.saved beside the data; a reinstall that reloads the data
#            takes them as its answers and asks nothing.  SD Core keeps its API door the same way (api-access.saved).  A door this cannot read is not noted
#            (the reinstall then asks, as before) and is said.  test-install-solodoors.sh runs this block.
# DOORS-NOTE-BEGIN
door_mode() {   # door_mode UNITFILE -> off | local | open | unknown
  [ -f "$1" ] || { echo off; return 0; }
  case "$(sed -n 's/^ListenStream=//p' "$1" | head -1)" in
    127.0.0.1:*) echo local ;;
    0.0.0.0:*)   echo open ;;
    *)           echo unknown ;;
  esac
}
note_doors() {   # note_doors UNITDIR TREE
  local a s title="THE API AND SSH SETTINGS WERE NOT NOTED."
  a="$(door_mode "$1/sd-solo-api.socket")"; s="$(door_mode "$1/sd-solo-ssh.socket")"
  if [ "$a" = unknown ] || [ "$s" = unknown ]; then
    # S.299: one line to type for each door, the exact one for a door that was read, <open|local|off> to fill in for one that was not
    if [ "$a" = unknown ]; then a="<open|local|off>"; fi
    if [ "$s" = unknown ]; then s="<open|local|off>"; fi
    restore_warn "$title" "admin"
    restore_warn "$title" "remote.api $a"
    restore_warn "$title" "remote.ssh $s"
    return 0
  fi
  rm -f "$2/doors.saved"
  if printf 'api=%s\nssh=%s\n' "$a" "$s" > "$2/doors.saved" && chmod 600 "$2/doors.saved"; then
    say "kept: the API is $a and ssh is $s; a reinstall that reloads your data keeps them so"
  else
    restore_warn "$title" "admin"
    restore_warn "$title" "remote.api $a"
    restore_warn "$title" "remote.ssh $s"
  fi
}
# DOORS-NOTE-END
if [ "${data:-}" = "keep" ]; then note_doors "$UNITDIR" "$H"; fi   # ${data:-}: test-deleteunits-solo-units.py runs this part with no data set
remove_units_step "$H" "$UNITDIR" \
  || fail "the systemd user units could not be removed (still there: $(unit_files_left "$UNITDIR" | tr '\n' ' ')); THE INSTALLATION DIRECTORY AND YOUR DATA WERE NOT TOUCHED (SD itself may have been stopped). Run this from a shell that can reach your systemd user manager (a login session, or with XDG_RUNTIME_DIR set), or remove those files yourself and run this again"
for n in sd-solo sd; do   # the new name, then an old install's
  if [ -x "$H/bin/$n" ]; then "$H/bin/$n" -stop >/dev/null 2>&1 || true; fi
done
sleep 1
if pgrep -u "$(id -u)" -f "$H/bin/" >/dev/null 2>&1; then
  warn "processes are still running from $H; stopping them"
  pkill -u "$(id -u)" -f "$H/bin/" 2>/dev/null || true
  sleep 1
fi

# ---- 2. the link, the ssh lines, the sshd block
[ "$link_ours" -eq 1 ] && rm -f "$link" && say "removed $link"
[ "$solo_link_ours" -eq 1 ] && rm -f "$solo_link" && say "removed $solo_link"
if [ "${n_keys:-0}" -gt 0 ]; then
  tmp="$(mktemp "$AK.XXXXXX")" || fail "mktemp"
  removed=0
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in "$FORCED"*|"$FORCED_OLD"*) removed=$((removed+1)) ;; *) printf '%s\n' "$line" >> "$tmp" ;; esac
  done < "$AK"
  chmod 600 "$tmp"; mv "$tmp" "$AK" || fail "replace $AK"
  say "removed $removed ssh key line(s) from $AK"
fi
if [ -f "$DROPIN" ]; then
  if [ -f "$H/tools/solo-ssh.sh" ]; then bash "$H/tools/solo-ssh.sh" match "$H" --remove || warn "the sshd block was NOT removed; remove $DROPIN as an administrator"
  else warn "remove $DROPIN as an administrator (sudo rm, then reload sshd)"; fi
fi
if [ "$pam_ours" -eq 1 ]; then
  if sudo rm -f "$PAMFILE" && [ ! -e "$PAMFILE" ]; then say "removed $PAMFILE"
  else warn "$PAMFILE was NOT removed; remove it as an administrator (sudo rm $PAMFILE)"; fi
fi

# 03 Dec 26 (S.333): the installer's record of the firewall rules it added (<home>/fw-zones) is read BEFORE the tree goes: solo_firewall, at the end,
#            removes by it when the data is deleted.  With the data kept it stays in the tree (keep_prune), as the rules do.
# FW-RECORD-READ-BEGIN
fw_rec_text=""
if [ -f "$H/fw-zones" ] && [ ! -L "$H/fw-zones" ]; then fw_rec_text="$(cat "$H/fw-zones" 2>/dev/null || true)"; fi
# FW-RECORD-READ-END

# ---- 3. the data, then the tree
kept=0
if [ "$data" = "keep" ]; then
  if [ -d "$H/user_accounts/sduser/voc" ]; then
    # LSOLO 39: the data and sd.conf stay exactly where they are; the stamp says which release made them
    # and when they were left, so a new install can tell this folder from any other.  Nothing is moved, so
    # nothing can be lost in a move.  14 Nov 2026 (S.234 N9): what SD Core's keep cycle keeps stays too (keep_prune
    # names it); the system files and GLOBAL.BP.OUT go with the installation (the deny list, solo.policy, is kept: S.287).
    stamp="$(mktemp)" || fail "mktemp"
    { [ ! -f "$H/.sdcore-install" ] || cat "$H/.sdcore-install"; printf 'kept %s\n' "$(date -Is)"; } > "$stamp"
    # START-SAVE (SD Core's of 14 Nov 2026, owner: "an upgrade from 1.1-3 will always be prompt"): where sessions start is ALWAYS kept.  A tree whose
    # setting was never changed has no start.default; it is written as the tree behaved - the home screen when the tree has it (gpl.bp.out/tool_home,
    # the compiled program), the prompt otherwise.
    if [ ! -f "$H/start.default" ] && [ ! -L "$H/start.default" ]; then
      if [ -f "$H/gpl.bp.out/tool_home" ]; then printf 'menu\n' > "$H/start.default"; else printf 'terminal\n' > "$H/start.default"; fi
    fi
    keep_prune "$H" || fail "removing the installation from $H"
    find "$H/user_accounts" -mindepth 1 -maxdepth 1 ! -name sduser -exec rm -rf {} + || fail "removing the other accounts' folders from $H/user_accounts"
    mv "$stamp" "$H/.sdcore-kept" && chmod 600 "$H/.sdcore-kept" || fail "writing $H/.sdcore-kept"
    chmod -R go-rwx "$H"
    [ -d "$H/user_accounts/sduser/voc" ] || fail "your data is not in $H/user_accounts/sduser after the removal"
    kept=1
    say "removed everything in $H except your data and configuration"
    say "your data is in $H/user_accounts/sduser"
    if [ -f "$H/sd.conf" ]; then say "your configuration is in $H/sd.conf"; else warn "there is no $H/sd.conf to keep"; fi
    if [ -d "$H/newvoc.mods" ]; then say "your local VOC modifications are in $H/newvoc.mods"; fi
    if [ -d "$H/\$cred" ]; then say "your passwords, audit trail, keys and settings are kept with them (\$cred, audit, sd-tls, sshd, ai, netlogins, start.default)"; fi
    if [ -d "$H/\$jobs" ]; then say "your scheduled jobs' definitions are kept in $H/\$jobs; their timers were removed, and a reload gives them back"; fi
    say "a new install into $H will offer to reload them, keeping the passwords; to remove them for good: rm -rf $H"
  else
    warn "there is no $H/user_accounts/sduser to keep"
  fi
fi
if [ "$kept" -eq 0 ]; then
  rm -rf "$H" || fail "removing $H"
  [ ! -e "$H" ] || fail "$H is still there"
  say "removed $H"
fi

# 22 Nov 26 (S.283; the owner, 21 Nov 2026, relayed by the Windows agent: "if we opened it we manage it ... if they have saved accounts and data that that
#            includes leaving the port as it is as they are probably going to reinstall, if they choose delete data and config, then that should include
#            closing any port that we opened", and "Since we use non-standard ports in solo, we can assume that if they are open we have done it").  Solo's own
#            ports are 4249 (the API) and 4251 (ssh).  With --keep-data their firewall rules are LEFT, and said so; when the data is deleted they are REMOVED
#            (ufw and firewalld), as Windows Solo's uninstaller removes its rules.  They used to be only reported.  4243 is OpenQM's and ScarletDME's port and
#            is never touched.  Port 22 is not Solo's and is not looked at.  A rule sudo cannot remove without a password is named with the command.
#            test-delete-solofirewall.sh runs this block.
# 03 Dec 26  S.333 (owner, 3 Dec 2026: "Every zone, as Windows"; SD Core 0adf0461): firewalld's rules come out of exactly the zones fw-zones records
#            ($fw_rec_text, read before the tree went), runtime and saved with no --reload, a stopped firewalld's saved configuration too; a recorded zone
#            that no longer lists the port was closed by hand and is said and left.  No record (an install before 3 Dec 26): the default zone, as before.
#            ufw's rule is found with "ufw show added" (S.336: an inactive ufw gets the rule too, and "ufw status" lists nothing while it is inactive) and
#            only the rule for every address, "ufw allow PORT/tcp", is removed: rules the administrator narrowed by address are never touched.
# SOLO-FIREWALL-BEGIN
solo_firewall() {   # solo_firewall keep|delete
  local mode="$1" ufw_added p what z zones fwd_live=0
  # 22 Nov 26: or /usr/sbin/ufw - an ordinary user's PATH on Debian has no /usr/sbin, so `command -v ufw` found nothing and this whole step was skipped
  # (seen on the VM).  sudo finds ufw through its own secure_path.
  if command -v ufw >/dev/null 2>&1 || [ -x /usr/sbin/ufw ]; then
    ufw_added="$(sudo ufw show added 2>/dev/null || true)"
    for p in 4249 4251; do
      what="$( [ "$p" = 4249 ] && echo API || echo ssh )"
      printf '%s\n' "$ufw_added" | grep -qxF "ufw allow $p/tcp" || continue
      if [ "$mode" = keep ]; then
        say "ufw: the rule for TCP $p, this product's $what port, is kept with your data (an uninstall that deletes the data removes it)"
      elif sudo ufw delete allow "$p/tcp" >/dev/null 2>&1; then
        say "ufw: removed 'allow $p/tcp' ($what)"
      else
        warn "ufw still allows TCP $p, this product's $what port; remove it with 'sudo ufw delete allow $p/tcp'"
      fi
    done
    if printf '%s\n' "$ufw_added" | grep -qxF 'ufw allow 4243/tcp'; then
      warn "ufw allows TCP 4243: that is OpenQM's and ScarletDME's port, not this product's, so it was left alone"
    fi
  fi
  # (systemd, not "firewall-cmd --state", which polkit refuses an ordinary user - Fedora 44.)
  if systemctl is-active --quiet firewalld 2>/dev/null; then fwd_live=1; fi
  for p in 4249 4251; do
    what="$( [ "$p" = 4249 ] && echo API || echo ssh )"
    zones="$(printf '%s\n' "${fw_rec_text:-}" | awk -v p="$p/tcp" '$1 == p && NF == 2 { print $2 }' | grep -E '^[A-Za-z0-9_.-]+$' || true)"
    [ -n "$zones" ] || continue
    command -v firewall-cmd >/dev/null 2>&1 || command -v firewall-offline-cmd >/dev/null 2>&1 || { warn "fw-zones names firewalld zones for TCP $p but firewalld is not installed: nothing removed"; continue; }
    for z in $zones; do
      if [ "$fwd_live" -eq 1 ]; then
        sudo firewall-cmd --permanent --zone="$z" --list-ports 2>/dev/null | tr ' ' '\n' | grep -qx -- "$p/tcp" \
          || { say "firewalld zone $z no longer allows TCP $p ($what): closed by hand, left so."; continue; }
      else
        sudo firewall-offline-cmd --zone="$z" --list-ports 2>/dev/null | tr ' ' '\n' | grep -qx -- "$p/tcp" \
          || { say "firewalld zone $z no longer allows TCP $p ($what): closed by hand, left so."; continue; }
      fi
      if [ "$mode" = keep ]; then
        say "firewalld: TCP $p, this product's $what port, is kept in zone $z with your data (an uninstall that deletes the data removes it)"
      elif [ "$fwd_live" -eq 1 ]; then
        sudo firewall-cmd -q --zone="$z" --remove-port="$p/tcp" 2>/dev/null || true   # the runtime set: it may not hold it, which is not a failure
        if sudo firewall-cmd -q --permanent --zone="$z" --remove-port="$p/tcp" 2>/dev/null; then say "firewalld: removed TCP $p ($what) from zone $z"
        else warn "firewalld zone $z still allows TCP $p, this product's $what port; remove it with 'sudo firewall-cmd --zone=$z --remove-port=$p/tcp && sudo firewall-cmd --permanent --zone=$z --remove-port=$p/tcp'"; fi
      elif sudo firewall-offline-cmd --zone="$z" --remove-port="$p/tcp" >/dev/null 2>&1; then
        say "firewalld (not running): removed TCP $p ($what) from zone $z's saved configuration"
      else
        warn "firewalld zone $z still allows TCP $p, this product's $what port; remove it with 'sudo firewall-offline-cmd --zone=$z --remove-port=$p/tcp'"
      fi
    done
  done
  # No record for a port (an install before 3 Dec 26): the default zone's exact entry, as before.
  if command -v firewall-cmd >/dev/null 2>&1 && [ "$fwd_live" -eq 1 ]; then
    for p in 4249 4251; do
      what="$( [ "$p" = 4249 ] && echo API || echo ssh )"
      printf '%s\n' "${fw_rec_text:-}" | awk -v p="$p/tcp" '$1 == p && NF == 2 && $2 != "(ufw)" { f = 1 } END { exit !f }' && continue
      # the exact entry: Fedora Workstation's own 1025-65535/tcp would answer --query-port too
      sudo firewall-cmd --permanent --list-ports 2>/dev/null | tr ' ' '\n' | grep -qx -- "$p/tcp" || continue
      if [ "$mode" = keep ]; then
        say "firewalld: TCP $p, this product's $what port, is kept with your data (an uninstall that deletes the data removes it)"
      elif sudo firewall-cmd -q --permanent --remove-port="$p/tcp" 2>/dev/null && sudo firewall-cmd -q --reload 2>/dev/null; then
        say "firewalld: removed TCP $p ($what)"
      else
        warn "firewalld still allows TCP $p, this product's $what port; remove it with 'sudo firewall-cmd --permanent --remove-port=$p/tcp && sudo firewall-cmd --reload'"
      fi
    done
  fi
  # 3 Dec 26 S.336 (owner, 3 Dec 2026: "follow core where possible"): the remote-access helper's sudoers rule for this user, and root's helper itself when no
  #   other user's Solo still has a rule for it, go with the data (deletesdcore.sh removes SD Core's sudoers drop-in and sd-elevate); with --keep-data they
  #   stay, as the rules do ("all settings should be kept on all four versions when keep is chosen").  test-delete-solofirewall.sh runs it.
  local rule="/etc/sudoers.d/sd-solo-$(id -un)" helper=/usr/local/sbin/sd-solo-fw
  if sudo test -e "$rule" 2>/dev/null; then
    if [ "$mode" = keep ]; then
      say "remote access: $rule and $helper are kept with your data (an uninstall that deletes the data removes them)"
    elif sudo rm -f "$rule" && ! sudo test -e "$rule"; then
      say "remote access: removed $rule"
      if ! sudo sh -c 'ls /etc/sudoers.d/sd-solo-* >/dev/null 2>&1'; then sudo rm -f "$helper" && say "remote access: removed $helper (no other Solo uses it)"; fi
    else
      warn "$rule was NOT removed; remove it as an administrator: sudo rm $rule"
    fi
  fi
}
# SOLO-FIREWALL-END
if [ "$data" = "keep" ]; then solo_firewall keep; else solo_firewall delete; fi
say
say "SOLO DELETE COMPLETE $H"
# 22 Nov 26  S.292, S.299: what the uninstall could not save for the next install, in bold red at the very end, with the lines to type.
restore_warn_block "To correct, after the next install start SD Core Solo."
