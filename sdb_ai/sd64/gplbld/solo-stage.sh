#!/bin/bash
# solo-stage.sh - lay out an SD Core Solo for Linux tree and run the bootstrap.
#
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/solo-stage.sh HOME_DIR
#
# No sudo, no root, no operating-system user: everything is done as the person
# running it, into HOME_DIR, which must not exist or must be empty.  Run it from
# anywhere; it finds the source tree from its own location.  Build first:
#   cd /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64 && make
#
# THIS IS THE STAGING HALF OF THE SOLO INSTALLER (LSOLO 9), written first so the
# BASIC system programs can be compiled and run before the installer exists.  It
# copies what the parent's installsdai.sh copied (lines 722-770 there) and runs
# its bootstrap passes 1-3 (1079-1200), minus everything about users, groups,
# sudo, /etc and systemd.  The account, the passwords and the service are NOT
# here yet.
#
# LAYOUT.  HOME_DIR is both the Solo home and the SDSYS directory (the C code
# finds <sysdir>/bin/sd-solo and <sysdir>/bin/pcode - see gplsrc/config.c):
#   HOME_DIR/bin/sd-solo ...           programs, and bin/pcode built below
#   HOME_DIR/sd.conf              beside bin's parent, found by inipath.c
#   HOME_DIR/.sdcoresolo          the marker inipath.c insists on
#   HOME_DIR/user_accounts/       the account folders
#   HOME_DIR/{gcat,voc,...}       the SDSYS files
#
# EVERY STEP PRINTS WHAT IT RAN AND THE RESULT IS JUDGED ON WHAT THE PROGRAM
# SAID, NOT ON ITS EXIT CODE (sd exits 0 when the command it was given never
# ran - the parent's S.48).  It stops at the first failure and says which.
#
# Exit 0 the bootstrap completed, 1 a step failed, 2 refused to start.

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
sd64="$(dirname "$here")"

refuse() { echo "REFUSED: $*" >&2; exit 2; }
fail()   { echo "FAILED at: $*" >&2; exit 1; }

[ "$(id -u)" -ne 0 ] || refuse "do not run this as root; Solo never runs as root"

# Everything this creates - and everything sd creates while it runs from here -
# is private to the user (files 0600, directories 0700): the tree is the user's
# own, and $cred holds the kept account password in clear (!SOLO_STORE_PW).
umask 077

# --account-password-file FILE: the account password, one line, printable ASCII
# (33-126).  For automation and tests; it goes to sd's INPUT, never a command
# line.  Without it no password is set and every session is refused (14909).
# --admin-password-file FILE: the same for the administrator password (ADMIN).
# Without it ADMIN answers 14896 and no administrator command can be unlocked.
# --global-password-file FILE: the global password - its presence IS managed mode
# (ruling 15).  Set AFTER the account password so the two records share a salt
# (!CRED_SET's partner rule, ruling 19); it must differ from the account password.
# --deny-verbs LIST: the verbs denied to the local user (ruling 34), a comma
# separated list; set with DENY.VERBS SET, which normalises each name and drops
# ADMIN, OFF, QUIT and LO.  Not a secret; only verb-name characters and commas.
pwfile=""
adminfile=""
globalfile=""
denyverbs=""
# --upgrade (LSOLO 13): HOME_DIR is an EXISTING Solo tree; replace its programs and
# system objects, keep the account, its data, the passwords, sd.conf, the audit
# trail, GLOBAL.BP.OUT and the deny list, run the bootstrap over it, refresh the
# account's VOC (UPDATE.ACCOUNTS ALL) and re-sync the global catalogue.  A full
# copy of the tree is made first and put back if any step fails.  Takes no
# password and no --deny-verbs: nothing about the credentials changes.
upgrade=0
# --reload-data DIR (LSOLO 39, owner 6 Oct 2026): DIR is a KEPT TREE, what deletesdsolo.sh --keep-data
# leaves (user_accounts/sduser and, if it was there, sd.conf), moved aside by the installer so
# HOME_DIR could be made.  After the account and its passwords exist, the new account's files are
# replaced by the kept ones, the kept sd.conf replaces the default (and is put back if SD will not
# start with it), and the account's VOC is refreshed as an upgrade does.  DIR is only read: it is
# copied, never moved.  Fresh stages only: an upgrade already keeps both.
reloaddir=""
# --os-access none|sh|os|both (20 Oct 26, the Solo OS switch; owner: "ask during install"): which of the two operating-system switches
# to turn ON for the account after it exists (SET.OS.ACCESS SH ON, SET.OS.ACCESS OS ON, in an internal session).  none, and no option,
# leaves both as they are: OFF on a new account, and whatever they were on an upgrade.  The installer's question is what gives it.
osaccess=""
# --viewer NAME|none (23 Oct 26, Solo carry 14): a PDF reader to allow for the pdf verb (SET.VIEWER ADD PDF NAME, in an internal session, which tests the program).  none, and no
# option, allow nothing: the list is empty as delivered, and an upgrade keeps what the administrator allowed.  The installer's question is what gives it.
viewer=""
# --keep-source (14 Nov 26, S.234 N1): leave gpl.bp, the C source and the build files in the tree.  ONLY sandbox-fromtree.py passes it: its suites
# recompile system programs.  The installer never does - an installed tree holds no source (SD Core's S.198, owner 10 Nov: "the gpl.bp and c source
# should never be installed just distributed with the installer").
keepsource=0
usage="usage: bash $0 [--account-password-file FILE] [--admin-password-file FILE] [--global-password-file FILE] [--deny-verbs LIST] [--reload-data DIR] [--os-access none|sh|os|both] [--viewer NAME|none] [--keep-source] HOME_DIR
       bash $0 --upgrade [--os-access none|sh|os|both] [--viewer NAME|none] [--keep-source] HOME_DIR"
while [ "${1:-}" = "--account-password-file" ] || [ "${1:-}" = "--admin-password-file" ] || [ "${1:-}" = "--global-password-file" ] || [ "${1:-}" = "--deny-verbs" ] || [ "${1:-}" = "--reload-data" ] || [ "${1:-}" = "--os-access" ] || [ "${1:-}" = "--viewer" ] || [ "${1:-}" = "--upgrade" ] || [ "${1:-}" = "--keep-source" ]; do
  if [ "$1" = "--upgrade" ]; then upgrade=1; shift; continue; fi
  if [ "$1" = "--keep-source" ]; then keepsource=1; shift; continue; fi
  [ "$#" -ge 3 ] || refuse "$usage"
  if [ "$1" = "--reload-data" ]; then reloaddir="$2"; shift 2; continue; fi
  if [ "$1" = "--viewer" ]; then
    case "$2" in none) viewer="" ;; ""|.*|*[!a-z0-9._+-]*) refuse "--viewer must be none or the name of a reader: letters, digits and . _ + - (got '$2')" ;; *) viewer="$2" ;; esac
    shift 2
    continue
  fi
  if [ "$1" = "--os-access" ]; then
    case "$2" in none|sh|os|both) osaccess="$2" ;; *) refuse "--os-access must be none, sh, os or both (got '$2')" ;; esac
    shift 2
    continue
  fi
  if [ "$1" = "--deny-verbs" ]; then
    case "$2" in
      *[!A-Za-z0-9.\$_,\ -]*) refuse "--deny-verbs holds a character that cannot be in a verb name" ;;
    esac
    denyverbs="$(printf '%s' "$2" | tr -d ' ')"
    shift 2
    continue
  fi
  f="$2"
  [ -r "$f" ] || refuse "cannot read the password file $f"
  [ -s "$f" ] || refuse "the password file $f is empty"
  case "$1" in
    --account-password-file) pwfile="$f" ;;
    --admin-password-file)   adminfile="$f" ;;
    --global-password-file)  globalfile="$f" ;;
  esac
  shift 2
done
# LSOLO 14 (Windows Solo SOLO 18): a managed tree may be staged with NO account
# password.  LOGIN then has the user choose it at the console on first login, and
# !CRED_SET takes $global's salt for the new record, so the master still logs in.
[ "$#" -eq 1 ] || refuse "$usage"
if [ -n "$reloaddir" ]; then
  [ "$upgrade" -eq 0 ] || refuse "--reload-data is for a new install: an upgrade keeps the account and sd.conf as they are"
  case "$reloaddir" in /*) ;; *) refuse "--reload-data must be an absolute path (got '$reloaddir')" ;; esac
  [ -d "$reloaddir/user_accounts/sduser/voc" ] || refuse "--reload-data: $reloaddir holds no kept account (no user_accounts/sduser/voc): it is not what deletesdsolo.sh --keep-data leaves"
  [ ! -L "$reloaddir" ] && [ ! -L "$reloaddir/user_accounts" ] && [ ! -L "$reloaddir/user_accounts/sduser" ] || refuse "--reload-data: $reloaddir or its account folder is a symbolic link; give the real directory"
fi
H="$1"
case "$H" in
  /*) ;;
  *) refuse "HOME_DIR must be an absolute path (got '$H')" ;;
esac
if [ "$upgrade" -eq 1 ]; then
  [ -z "$pwfile$adminfile$globalfile$denyverbs" ] || refuse "--upgrade takes no password file and no --deny-verbs: the credentials and the deny list are kept as they are"
  [ -f "$H/.sdcoresolo" ] || refuse "$H has no .sdcoresolo marker - not an SD Core Solo for Linux tree, nothing to upgrade"
  # 02 Oct 26 - the server's file name is sd-solo; a tree installed before that still has bin/sd.
  [ -x "$H/bin/sd-solo" ] || [ -x "$H/bin/sd" ] || refuse "$H/bin/sd-solo is not there (nor the old bin/sd) - the tree is damaged; reinstall"
  [ -d "$H/user_accounts/sduser" ] || refuse "$H/user_accounts/sduser is not there - the tree is damaged; reinstall"
elif [ -e "$H" ] && [ -n "$(ls -A "$H" 2>/dev/null)" ]; then
  refuse "$H exists and is not empty; remove it yourself (this script never deletes)"
fi
for f in bin/sd-solo bin/sdlnxd bin/sdtic sdsys gplbld/bbcmp.py gplbld/pcode_bld.py sd.conf; do
  [ -e "$sd64/$f" ] || refuse "$sd64/$f is missing - run make in $sd64 first"
done
command -v python3 >/dev/null || refuse "python3 is required"

echo "solo-stage inputs:"
echo "  source tree : $sd64"
echo "  HOME_DIR    : $H"
echo "  running as  : $(id -un) (uid $(id -u))"

UPGRADE_BACKUP=""
upgrade_ok=0
if [ "$upgrade" -eq 1 ]; then
  # Stop the OLD daemon with the OLD binary, then take the safety copy.  The copy
  # is of everything, data included: a step that fails halfway through the
  # bootstrap can leave SDSYS's own files half-replaced, and only a whole copy
  # puts that right.  It is kept after a good upgrade too (the installer says
  # where); the user deletes it.
  # stop_any stops with whichever name the tree has: sd-solo, or bin/sd on a tree installed
  # before the rename (the new name alone would stop nothing and leave the daemon running).
  stop_any() { local n; for n in sd-solo sd; do if [ -x "$H/bin/$n" ]; then "$H/bin/$n" -stop >/dev/null 2>&1 || true; fi; done; return 0; }
  echo "stopping the running SD ($H/bin/sd-solo -stop, or the old $H/bin/sd -stop)"
  stop_any
  sleep 1
  if [ -e "$H/\$internal" ]; then rm -f "$H/\$internal"; fi
  UPGRADE_BACKUP="$H.before-upgrade-$(date +%Y%m%d%H%M%S)"
  [ ! -e "$UPGRADE_BACKUP" ] || refuse "$UPGRADE_BACKUP already exists"
  echo "safety copy: $UPGRADE_BACKUP"
  cp -a "$H" "$UPGRADE_BACKUP" || { rm -rf "$UPGRADE_BACKUP"; refuse "could not make the safety copy (disk full?); the tree is unchanged"; }
  put_back() {
    if [ "$upgrade_ok" -eq 0 ] && [ -n "$UPGRADE_BACKUP" ] && [ -d "$UPGRADE_BACKUP" ]; then
      echo "UPGRADE FAILED - putting the tree back from $UPGRADE_BACKUP" >&2
      stop_any
      rm -rf "$H" && mv "$UPGRADE_BACKUP" "$H" && echo "the tree is as it was before the upgrade" >&2
    fi
  }
  trap put_back EXIT
  # What is replaced is code and shipped system objects only.  Nothing below names
  # user_accounts, \$cred, audit, errlog, global.bp.out, solo.policy, sd.conf,
  # sd-tls or the account register's sduser file.
  rm -rf "$H/bin" "$H/gplsrc" "$H/gplobj" "$H/terminfo" "$H/microcfg" "$H/nanocfg" "$H/gplbld/FILES_DICTS" "$H/tools"
  # The bootstrap refuses a tree whose gpl.bp.out already holds LOGIN ("System
  # Already Installed?", bbproc) and re-creates SDSYS's own VOC, so the objects and
  # SDSYS's VOC - system files, rebuilt from the release's sources and templates -
  # go too.  No account file is among them: an account has its own voc.
  # Likewise the files bbproc's create.file makes (it stops on one that exists):
  # SDSYS's VOC and the dictionaries and work files of the system account.
  rm -rf "$H/gpl.bp.out" "$H/voc" "$H/voc.dic" "$H/accounts.dic" "$H/\$hold.dic" \
         "$H/\$map" "$H/\$map.dic" "$H/\$ipc" "$H/dict.dic" "$H/dir_dict"
  # RETIRED FILES (LSOLO 30, 3 Oct 2026).  The overlay below ("cp -R sdsys/. $H/") only adds
  # and replaces, so a file a release stops shipping would stay in the tree - and be compiled
  # and catalogued again, or (the VOC templates) copied back into the account's VOC by
  # UPDATE.ACCOUNTS.  A file removed from sdsys/ in a release goes on this list in the same
  # commit; gplbld/test-retired-units.py checks that none is still shipped.
  # 9 Nov 26 (Solo carry 22): the list is the file gplbld/retired-sdsys.txt, one path a line (it
  # was the words of a for loop here; SD Core's S.87 removals added 302 paths).  Read line by
  # line, so a name holding ! & # or % is taken literally.  An empty directory left behind
  # (sd.voclib, whose ten records all went) is removed.
  retired_list="$sd64/gplbld/retired-sdsys.txt"
  [ -f "$retired_list" ] || fail "the list of retired files $retired_list is missing"
  while IFS= read -r f || [ -n "$f" ]; do
    case "$f" in ''|'#'*) continue ;; esac
    rm -f -- "$H/$f"
  done < "$retired_list"
  rmdir "$H/sd.voclib" 2>/dev/null || true
fi
# RETIRED-CONF (9 Nov 26, Solo carry 22; SD Core's installsdcore.sh RETIRED-CONF block, S.87 / S.89).  config.c
# refuses a parameter it does not know and SD then does not start, so an upgrade, which keeps the user's sd.conf,
# takes out the parameters SD no longer has.  Only a line that BEGINS with the exact name and an equals sign goes.
# The names are the literal words of the for (a list in a variable is one word under IFS=$'\n\t', S.89).  The
# reload of a kept sd.conf (--reload-data) does the same before it starts SD on it (the reload branch below).
strip_retired_conf() {
  local conf="$1" k
  [ -f "$conf" ] || return 0
  for k in INVCASE CODEPAGE EXCLREM RINGWAIT TXCHAR APILOGIN CREATUSR JNLDIR JNLMODE GDI FIXUSERS PORTMAP FILERULE; do
    if grep -q "^${k}=" "$conf"; then
      sed -i "/^${k}=/d" "$conf" || fail "removing the retired parameter $k from $conf"
      echo "Removed the retired parameter $k from $conf."
    fi
  done
}
# SCREENTHEME (S.293, owner 21 Nov 26: "Each user can change their theme, I would think they would get their existing theme back"):
# a KEPT sd.conf (an upgrade, or --reload-data) is left exactly as it is, its SCREENTHEME line or the lack of one.  Nothing is added.
if [ "$upgrade" -eq 1 ]; then strip_retired_conf "$H/sd.conf"; fi

mkdir -p "$H"
cd "$sd64"

# ---- the SDSYS files, then the empty places the parent's installer touched.
cp -R sdsys/. "$H/"
touch "$H/gcat/\$cproc"        # fool sd's vm into thinking gcat is populated (lower case since LSOLO 43: that is what config.c looks for)
touch "$H/errlog"
# The audit trail (K$AUDIT appends to it; it is not created on demand).  The
# parent made it append-only with chattr +a, which needs root; Solo cannot, so
# the user who owns the tree can edit it - say so in the docs.
[ "$upgrade" -eq 1 ] && [ -f "$H/audit" ] || : > "$H/audit"
mkdir -p "$H/user_accounts" "$H/group_accounts" "$H/gplbld"
# LSOLO 12 (rulings 33, 34, 36): the SD Core server's compiled programs (managed
# mode; starts empty) and the deny-verbs list's directory.  Both belong to the
# server: SD refuses a user program's write to either (op_dio3.c).
mkdir -p "$H/global.bp.out" "$H/solo.policy"
mkdir -p "$H/\$cred"           # the credential register: SCRAM verifiers, $STORED
chmod 700 "$H/\$cred"
echo "  credential register: $(stat -c '%U %a' "$H/\$cred")"

# ---- programs and what the bootstrap compiles from.
cp -R bin "$H/bin"
cp -R gplsrc "$H/gplsrc"
cp -R gplobj "$H/gplobj"
cp -R gplbld/FILES_DICTS "$H/gplbld/FILES_DICTS"
cp -R terminfo "$H/terminfo"
cp Makefile gpl.src terminfo.src "$H/"
# The MICRO verb copies its SD BASIC syntax file from <sdsys>/microcfg on first use.
cp -R gplbld/microcfg "$H/microcfg"
# (9 Nov 26, Solo carry 22: the NANO verb and its nanocfg are gone, S.87; the rm -rf above still clears an old tree's nanocfg.)
# The scripts a user needs AFTER the install: stop/start the service, add an ssh key,
# uninstall.  deletesdsolo.sh is at the repository root (beside the installer), two
# levels above this tree's sd64; it is copied when it is there (an installed tree
# built from a clone always has it).
mkdir -p "$H/tools"
cp gplbld/solo-service.sh gplbld/solo-ssh.sh gplbld/solo-sshguard.py gplbld/solo-mcp.py "$H/tools/"   # sshguard: the ssh lockout, LSOLO 29; solo-mcp.py: the MCP launcher, S.211 (11 Nov 26; nothing runs it unless an MCP client starts it)
cp gplbld/solo-fw.sh "$H/tools/"   # 3 Dec 26 S.336: the firewall helper's source; the installer puts it as root's /usr/local/sbin/sd-solo-fw only with remote access
# 23 Oct 26 - LSOLO 66 (Solo carry 15, S.69 step 2): the AI helper, its client and the table of the three shipped providers.  They run as the user (the user unit
# sd-solo-ai.socket, solo-service.sh); the settings and keys the helper keeps are in <home>/ai, which the helper makes (mode 0700) on its first change.
cp gplbld/sd-ai gplbld/sd-ai-ctl gplbld/ai-providers "$H/tools/"
chmod 0755 "$H/tools/sd-ai" "$H/tools/sd-ai-ctl"
chmod 0644 "$H/tools/ai-providers"
# 11 Nov 26 (carried from SD Core, S.160): the shipped standing text, beside the providers table where the helper looks for it; the administrator's own is <home>/ai/context.
cp gplbld/ai-context "$H/tools/ai-context"
chmod 0644 "$H/tools/ai-context"
# 02 Oct 26 - LSOLO 20 (S.50): BACKUP.ACCOUNT / RESTORE.ACCOUNT's archive tool, in
# bin beside sd, which runs it: the helpers name <sysdir>/bin/sd-accarchive and
# start_sd() runs "sd-accarchive swap" to put a waiting restore in place.
cp gplbld/sd-accarchive "$H/bin/sd-accarchive"
chmod 0755 "$H/bin/sd-accarchive"
[ -f ../../deletesdsolo.sh ] && cp ../../deletesdsolo.sh "$H/tools/deletesdsolo.sh"
[ "$upgrade" -eq 1 ] && [ -f "$H/sd.conf" ] || cp sd.conf "$H/sd.conf"   # an upgrade keeps the user's
: > "$H/.sdcoresolo"

# ---- program objects for the bootstrap, and the pcode file.
echo "building the bootstrap objects"
python3 gplbld/bbcmp.py "$H" gpl.bp/bbproc gpl.bp.out/bbproc
python3 gplbld/bbcmp.py "$H" gpl.bp/bcomp gpl.bp.out/bcomp
python3 gplbld/bbcmp.py "$H" gpl.bp/pathtkn gpl.bp.out/pathtkn
python3 gplbld/pcode_bld.py "$H"
[ -s "$H/bin/pcode" ] || fail "pcode_bld.py wrote no $H/bin/pcode"

SD="$H/bin/sd-solo"
cd "$H"

# THE INTERNAL DOOR IS ONE-SHOT (ruling 13): "sd -internal" is admitted only against a
# fresh marker file $internal in the tree, which LOGIN deletes on admission.  So a
# marker is written immediately before EVERY internal session - and only these.  sdi
# is "sd -internal" with that marker; run_step does the same for any command it is
# given that contains -internal.
write_marker() { printf 'solo-stage pid=%s %s\n' "$$" "$(date -Is)" > "$H/\$internal"; }
sdi() { write_marker; "$SD" -internal "$@"; }

# 07 Oct 26 (LSOLO 43, the full product's PAL-1 D2 walk).  THE KEPT ACCOUNT'S FILES ARE MADE CASE
# INSENSITIVE.  The kernel now makes every NEW file so, but an upgrade or a reload keeps the old
# ones, built case sensitive.  upgrade_nocase reads every file first and rebuilds only those proven
# to hold no two ids that differ only by case; a file that holds a pair is left as it was and named.
# It also makes the private catalogue's names lower case (cat/ZZSUB -> cat/zzsub), which PAL-1
# stage 3a needs on ext4.  A WARNING about a pair is not a failure; a run that did not reach
# COMPLETE is said, and the stage goes on, because an unconverted file works as it did.
convert_nocase() {
  local nc_out nc_plain
  echo
  echo "Making the kept account's files case insensitive ($SD -internal RUN gpl.bp upgrade_nocase)"
  nc_out="$(sdi RUN gpl.bp upgrade_nocase 2>&1)" || true
  printf '%s\n' "$nc_out"
  nc_plain="$(printf '%s\n' "$nc_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  if ! printf '%s\n' "$nc_plain" | grep -qx '[[:space:]]*COMPLETE[[:space:]]*'; then
    echo "WARNING: the case-insensitive conversion of the kept account did not finish."
    echo "  Nothing was lost: a file that was not converted works as it did."
  fi
}

echo
echo "Starting SD ($SD -start)"
"$SD" -stop >/dev/null 2>&1 || true
"$SD" -start || fail "$SD -start"

# run_step LABEL COMMAND... - run one sd step, print its whole output, and
# refuse on failure WORDING, because sd's exit code is not evidence (it exits 0
# when the command never ran, and did so for both a refusal and a crash here).
# Success wording for -i and SECOND.COMPILE is NOT anchored: it has not been
# read from a clean run yet, so a step that prints none of these but did
# nothing would pass.  Pass 3 below is anchored on COMPLETE.
run_step() {
  local label="$1"; shift
  local o rc=0 plain badw
  echo
  echo "$label ($*)"
  case " $* " in *" -internal "*) write_marker ;; esac
  o="$("$@" 2>&1)" || rc=$?
  printf '%s\n' "$o"
  plain="$(printf '%s\n' "$o" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  badw="$(printf '%s\n' "$plain" | grep -i -E 'requires administrator|Unable to load|Segmentation|core dumped|System Already Installed|compilation (failed|aborted)|error[s]? (found|in)|[1-9][0-9]* error\(s\)|not registered|Connection terminated|not allowed|restricted to|Unrecognised|cannot open|not found' || true)"
  [ "$rc" -eq 0 ] || fail "$label: exit code $rc"
  [ -z "$badw" ] || fail "$label said: $badw"
}

run_step "Bootstrap pass 1" "$SD" -i
run_step "Bootstrap pass 2" "$SD" -internal SECOND.COMPILE

# Steps from here run through the INTERNAL door (-internal), not as a session in
# the account: the account does not exist until solo_account below, and in Solo
# nobody but the installer lands in SDSYS.
echo
echo "Bootstrap pass 3 ($SD -internal RUN gpl.bp write_install_dicts NO.PAGE)"
out="$(sdi RUN gpl.bp write_install_dicts NO.PAGE 2>&1)" || true
printf '%s\n' "$out"
plain="$(printf '%s\n' "$out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
bad="$(printf '%s\n' "$plain" | grep -E 'ERROR OPENING|PROCESS ABORTED|READLIST EMPTY|NO DIRECTORY RECORDS FOUND|CANNOT READ TRANSFER_FILE|ERROR CANNOT OPEN|Invalid runfile|requires administrator' || true)"
if [ -n "$bad" ] || ! printf '%s\n' "$plain" | grep -qx '[[:space:]]*COMPLETE[[:space:]]*'; then
  fail "pass 3: no COMPLETE line, or it said: ${bad:-nothing matched}"
fi

run_step "Compiling C and I type dictionaries" "$SD" -internal THIRD.COMPILE

if [ "$upgrade" -eq 1 ]; then
  # LSOLO 13.  The account, its data and every password are kept.  What the new
  # release changes in the account's own files - its VOC, from the shipped
  # vocabulary - is refreshed the way Windows Solo's upgrade does it.
  echo
  echo "Refreshing the account's VOC ($SD -internal UPDATE.ACCOUNTS ALL)"
  ua_out="$(sdi UPDATE.ACCOUNTS ALL 2>&1)" || true
  ua_plain="$(printf '%s\n' "$ua_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  printf '%s\n' "$ua_plain" | tail -4
  printf '%s\n' "$ua_plain" | grep -qx '1 account(s) had their VOC updated from the shipped vocabulary.' \
    || fail "UPDATE.ACCOUNTS ALL did not print '1 account(s) had their VOC updated ...'"
  printf '%s\n' "$ua_plain" | grep -q 'requires administrator\|Cannot update every' && fail "UPDATE.ACCOUNTS ALL was refused"
  convert_nocase
else
echo
echo "Creating the one account ($SD -internal RUN gpl.bp solo_account)"
acct_out="$(sdi RUN gpl.bp solo_account 2>&1)" || true
printf '%s\n' "$acct_out"
acct_plain="$(printf '%s\n' "$acct_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
printf '%s\n' "$acct_plain" | grep -qE '^SOLO ACCOUNT READY sduser ' || fail "solo_account did not print 'SOLO ACCOUNT READY sduser'"
[ -d "$H/user_accounts/sduser" ] || fail "solo_account said READY but $H/user_accounts/sduser is not there"

if [ -n "$pwfile" ]; then
  echo
  echo "Setting the account password (cat $pwfile | $SD -internal RUN gpl.bp solo_password ACCOUNT sduser)"
# A PIPE, NOT "< FILE": measured 29 Sep 2026, sd ends the session ("Process
# terminated") at the first INPUT when its standard input is a redirected
# regular file, and reads the same bytes from a pipe.
  pw_out="$(write_marker; cat "$pwfile" | "$SD" -internal RUN gpl.bp solo_password ACCOUNT sduser 2>&1)" || true
  pw_plain="$(printf '%s\n' "$pw_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  printf '%s\n' "$pw_plain" | tail -3
  printf '%s\n' "$pw_plain" | grep -qx 'SOLO PASSWORD SET ACCOUNT' || fail "solo_password did not print 'SOLO PASSWORD SET ACCOUNT'"
  printf '%s\n' "$pw_plain" | grep -q 'solo_password:' && fail "solo_password said: $(printf '%s\n' "$pw_plain" | grep 'solo_password:' | head -1)"
  echo "  credential register now holds: $(ls "$H/\$cred" | tr '\n' ' ')"
else
  echo
  echo "NOTE: no --account-password-file, so NO PASSWORD IS SET and every session will be refused (14909)."
fi

if [ -n "$adminfile" ]; then
  echo
  echo "Setting the administrator password (cat $adminfile | $SD -internal RUN gpl.bp solo_password ADMIN)"
  ad_out="$(write_marker; cat "$adminfile" | "$SD" -internal RUN gpl.bp solo_password ADMIN 2>&1)" || true
  ad_plain="$(printf '%s\n' "$ad_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  printf '%s\n' "$ad_plain" | tail -3
  printf '%s\n' "$ad_plain" | grep -qx 'SOLO PASSWORD SET ADMIN' || fail "solo_password did not print 'SOLO PASSWORD SET ADMIN'"
  printf '%s\n' "$ad_plain" | grep -q 'solo_password:' && fail "solo_password said: $(printf '%s\n' "$ad_plain" | grep 'solo_password:' | head -1)"
else
  echo
  echo "NOTE: no --admin-password-file, so ADMIN cannot be unlocked (14896)."
fi

if [ -n "$globalfile" ]; then
  echo
  echo "Setting the global password - MANAGED MODE (cat $globalfile | $SD -internal RUN gpl.bp solo_password GLOBAL)"
  gl_out="$(write_marker; cat "$globalfile" | "$SD" -internal RUN gpl.bp solo_password GLOBAL 2>&1)" || true
  gl_plain="$(printf '%s\n' "$gl_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  printf '%s\n' "$gl_plain" | tail -3
  printf '%s\n' "$gl_plain" | grep -qx 'SOLO PASSWORD SET GLOBAL' || fail "solo_password did not print 'SOLO PASSWORD SET GLOBAL'"
  printf '%s\n' "$gl_plain" | grep -q 'solo_password:' && fail "solo_password said: $(printf '%s\n' "$gl_plain" | grep 'solo_password:' | head -1)"
  # The two records must share a salt or the master cannot log in (ruling 19).
  if [ -n "$pwfile" ]; then
    s_acc="$(sed -n 3p "$H/\$cred/sduser")"; s_glb="$(sed -n 3p "$H/\$cred/\$global")"
    [ -n "$s_acc" ] && [ "$s_acc" = "$s_glb" ] || fail "sduser and \$global do not share a salt ('$s_acc' / '$s_glb')"
    echo "  the account and global records share a salt"
  else
    [ ! -e "$H/\$cred/sduser" ] || fail "no account password was given but \$cred/sduser exists"
    echo "  no account password yet: the user sets it at the console on first login (14912)"
  fi
fi
fi   # end of "not an upgrade"

if [ -n "$denyverbs" ]; then
  echo
  echo "Setting the denied verbs ($SD -internal DENY.VERBS SET $denyverbs)"
  dv_out="$(sdi DENY.VERBS SET "$denyverbs" 2>&1)" || true
  dv_plain="$(printf '%s\n' "$dv_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  printf '%s\n' "$dv_plain" | tail -4
  printf '%s\n' "$dv_plain" | grep -q 'is not a verb name\|deny.verbs: cannot open\|can only be listed' && fail "DENY.VERBS refused: $(printf '%s\n' "$dv_plain" | tail -2)"
  printf '%s\n' "$dv_plain" | grep -qE '^deny\.verbs [0-9]+: ' || fail "DENY.VERBS did not print its 'deny.verbs <n>:' line"
fi

# 20 Oct 26, THE SOLO OS SWITCH (owner: "ask during install").  The two operating-system switches, SH and OS, are fields 7 and 8 of the
# register record accounts/sduser and are OFF unless someone turned them on; the installer asked, and --os-access carries the answer.
# SET.OS.ACCESS is an administrator verb and an internal session is an administrator, so the verb is the one place the fields are written.
# The no-argument form is run every time: it is the state line the installer shows, and it proves the verb works on this tree.
osacc_one() {   # osacc_one SH|OS
  local o p
  echo
  echo "Turning on $1 for the account ($SD -internal SET.OS.ACCESS $1 ON)"
  o="$(sdi SET.OS.ACCESS "$1" ON 2>&1)" || true
  p="$(printf '%s\n' "$o" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  printf '%s\n' "$p" | tail -3
  if [ "$1" = SH ]; then want='^Account sduser has SH yes, OS\.EXECUTE (yes|no)[[:space:]]*$'; else want='^Account sduser has SH (yes|no), OS\.EXECUTE yes[[:space:]]*$'; fi
  printf '%s\n' "$p" | grep -qE "$want" || printf '%s\n' "$p" | grep -q 'already had that access' \
    || fail "SET.OS.ACCESS $1 ON did not say the switch is on (got: $(printf '%s\n' "$p" | tail -2 | tr '\n' '|'))"
}
case "$osaccess" in sh|both) osacc_one SH ;; esac
case "$osaccess" in os|both) osacc_one OS ;; esac
echo
echo "Reading the OS access switches ($SD -internal SET.OS.ACCESS)"
oa_out="$(sdi SET.OS.ACCESS 2>&1)" || true
oa_plain="$(printf '%s\n' "$oa_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
printf '%s\n' "$oa_plain" | tail -2
oa_line="$(printf '%s\n' "$oa_plain" | grep -E '^Account sduser has SH (yes|no), OS\.EXECUTE (yes|no)[[:space:]]*$' | tail -1)"
[ -n "$oa_line" ] || fail "SET.OS.ACCESS (no argument) did not print its 'Account sduser has SH ..., OS.EXECUTE ...' line"
echo "solo-stage: OS access: $oa_line"

# 23 Oct 26, Solo carry 14 (S.75): THE DOCUMENTATION.  The pdf directory the pdf verb reads ($H/pdf; the PDFs are generated from the documentation and are not part of the source, so
# the administrator puts them there with DOCS.INSTALL), the context help ($H/context.help; LOAD.HELP, idempotent: an upgrade refreshes the shipped records and keeps ones the
# administrator added), and the PDF reader the person said yes to (--viewer NAME; none and no option allow nothing, and an upgrade keeps what was allowed).  None of this stops the
# install: a step that did not do what it should says so in a WARNING line and the stage goes on.  The reader goes through SET.VIEWER, which tests the program, and the
# result is judged on the list file, not on sd's exit code (sd exits 0 when it refused).
mkdir -p "$H/pdf" || fail "making $H/pdf"
echo
echo "Loading the context help ($SD -internal LOAD.HELP)"
lh_out="$(sdi LOAD.HELP 2>&1)" || true
lh_plain="$(printf '%s\n' "$lh_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
printf '%s\n' "$lh_plain" | tail -2
if printf '%s\n' "$lh_plain" | grep -qE '^Context help: [0-9]+ new, [0-9]+ changed, [0-9]+ already current, [0-9]+ added by the administrator and kept[[:space:]]*$'; then
  echo "solo-stage: context help: loaded"
else
  echo "solo-stage: WARNING: LOAD.HELP did not report; the [?] buttons have no text until you type ADMIN and then LOAD.HELP"
fi
if [ -n "$viewer" ]; then
  echo "Allowing the PDF reader $viewer ($SD -internal SET.VIEWER ADD PDF $viewer)"
  sv_out="$(sdi SET.VIEWER ADD PDF "$viewer" 2>&1)" || true
  printf '%s\n' "$sv_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g' | tail -2
fi
if grep -qs '^pdf ' "$H/viewers"; then
  echo "solo-stage: PDF reader: allowed $(sed -n 's/^pdf //p' "$H/viewers" | tr '\n' ' ')"
else
  echo "solo-stage: PDF reader: none allowed$([ -z "$viewer" ] || echo " (WARNING: $viewer was asked for and was not allowed; ADMIN, then set.viewer add pdf $viewer)")"
fi

# 17 Nov 26 (S.261; the owner: "just include examples.bp in the single account, no need to load or remove"): THE EXAMPLE PROGRAMS.  The account's file examples.bp holds
#            the shipped programs of the examples directory, compiled; gpl.bp/solo_examples makes it from this session, as solo_account makes the account (Solo has no
#            LOGTO and no verb for it).  An upgrade and a reload run it again: a shipped program is replaced, one the person added is kept.  A failure says so in a WARNING
#            line and the stage goes on, as the context help does.  Before SOURCE-GONE, which takes the gpl.bp VOC entry this runs through.
# EXAMPLES-BEGIN
examples_step() {
  echo
  echo "Putting the example programs into the account ($SD -internal RUN gpl.bp solo_examples)"
  ex_out="$(sdi RUN gpl.bp solo_examples 2>&1)" || true
  ex_plain="$(printf '%s\n' "$ex_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  printf '%s\n' "$ex_plain" | tail -2
  if printf '%s\n' "$ex_plain" | grep -qE '^solo_examples: examples\.bp ready: [0-9]+ new, [0-9]+ changed, [0-9]+ the same, compiled [0-9]+ of [0-9]+, 0 failed[[:space:]]*$'; then
    echo "solo-stage: example programs: ready"
  else
    echo "solo-stage: WARNING: the example programs were not put into the account (solo_examples did not report 0 failed); run the installer again to retry"   # 17 Nov 26: it said "ADMIN, then RUN gpl.bp solo_examples", which no session can do - the program is the installer's alone and SOURCE-GONE takes gpl.bp out of the VOC (seen by the Windows agent)
  fi
}
# EXAMPLES-END
examples_step

# Ruling 33: the SD Core server's programs in GLOBAL.BP.OUT go into the global
# catalogue, last, whether or not there is a global password (without one it says so and succeeds).
echo
echo "Syncing the global catalogue ($SD -internal SYNC.GLOBAL.CATALOG)"
sg_out="$(sdi SYNC.GLOBAL.CATALOG 2>&1)" || true
sg_plain="$(printf '%s\n' "$sg_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
printf '%s\n' "$sg_plain" | tail -3
printf '%s\n' "$sg_plain" | grep -qE '^sync global catalog done [0-9]+ cataloged [0-9]+ removed 0 refused[[:space:]]*$' \
  || fail "SYNC.GLOBAL.CATALOG did not print its DONE line with 0 refused"
# LSOLO 38: a fresh stage with no global password must SAY so in the new words (and a managed one must not).
if [ "$upgrade" -eq 0 ]; then
  nogp='sync.global.catalog: this computer has no global password, so no SD Core server manages it and there is nothing to manage.'
  if [ -z "$globalfile" ]; then
    printf '%s\n' "$sg_plain" | grep -qF "$nogp" || fail "SYNC.GLOBAL.CATALOG did not say that this computer has no global password (got: $(printf '%s\n' "$sg_plain" | tail -2 | tr '\n' '|'))"
  else
    ! printf '%s\n' "$sg_plain" | grep -qF 'has no global password' || fail "SYNC.GLOBAL.CATALOG said there is no global password on a tree that has one"
  fi
fi

# LSOLO 39: reload what deletesdsolo.sh --keep-data saved.  The account and its passwords exist
# by now, so nothing in the new account's files is the user's: they are replaced whole by the
# saved copy.  The saved sd.conf replaces the default; SD is started on it, and if SD refuses it
# (an item this release no longer knows) the default is put back and that is said - the saved
# copy is never touched, so it can be corrected and loaded by hand.  Then the account's VOC is
# refreshed the way an upgrade does it, because the saved account may be from an older release.
reload_conf="none was saved"
if [ -n "$reloaddir" ]; then
  echo
  echo "Reloading the saved data and configuration from $reloaddir"
  "$SD" -stop >/dev/null 2>&1 || true
  rm -rf "$H/user_accounts/sduser" || fail "removing the new account's files before the reload"
  cp -a "$reloaddir/user_accounts/sduser" "$H/user_accounts/sduser" || fail "copying the kept account into $H/user_accounts"
  chmod -R go-rwx "$H/user_accounts/sduser"
  [ -d "$H/user_accounts/sduser/voc" ] || fail "the reloaded account has no voc"
  # 14 Nov 26 (S.234 N9, the owner: "N9 same as core"): WHAT SD CORE'S KEEP CYCLE KEEPS IS PUT BACK, each replacing what this stage made:
  #            the credential register $cred (so the passwords are the kept ones; the installer gave this stage none and checks the line
  #            "solo-stage: passwords: reloaded"), the API's TLS identity sd-tls, the ssh server's directory sshd (its host key and the authorized
  #            keys; solo-ssh.sh setup keeps a host key that is there), the AI settings and keys ai, the SDNet logins netlogins, and start.default.
  #            The audit trail is JOINED, not replaced: the kept trail, then the lines this install wrote; rotated copies are put back as they were.
  #            SD is stopped here.  Only a real directory or a regular file is taken: the installer's is_kept_tree refuses the folder otherwise.
  # RELOAD-KEPT-BEGIN
  #            $cred only when this stage was given no password file: passwords given with a reload replace the kept ones (the installer's rule).
  #            17 Nov 26 (S.247): the scheduled jobs' definitions $jobs too; their timers are given back after the reload (JOBS-RESTORE, below).
  for kept_item in '$cred' '$jobs' sd-tls sshd ai netlogins; do
    if [ "$kept_item" = '$cred' ] && [ -n "$pwfile$adminfile$globalfile" ]; then echo "solo-stage: passwords: set by this install, the kept ones not used"; continue; fi
    if [ -d "$reloaddir/$kept_item" ] && [ ! -L "$reloaddir/$kept_item" ]; then
      rm -rf "${H:?}/$kept_item" || fail "removing the new tree's $kept_item before the reload"
      cp -a "$reloaddir/$kept_item" "$H/$kept_item" || fail "copying the kept $kept_item into $H"
      chmod -R go-rwx "$H/$kept_item"
      case "$kept_item" in '$cred') echo "solo-stage: passwords: reloaded" ;; *) echo "solo-stage: $kept_item: reloaded" ;; esac
    fi
  done
  if [ -f "$reloaddir/start.default" ] && [ ! -L "$reloaddir/start.default" ]; then
    cp "$reloaddir/start.default" "$H/start.default" && chmod 600 "$H/start.default" || fail "copying the kept start.default into $H"
    echo "solo-stage: start.default: reloaded"
  fi
  # 22 Nov 26 (S.287; the outcome audit with Windows, owner 21 Nov: "settings do not get changes after delete and install if the user chooses keep
  #            data"): the PDF reader allow-list (viewers) replaces the new tree's; a managed computer's denied commands (solo.policy) replace the new
  #            tree's unless this install was given --deny-verbs (the given list wins, as given passwords do); the documents DOCS.INSTALL put in pdf/ are
  #            added beside the ones this release ships, never over them.  A real file or directory only.  test-install-keepmods.sh reads it as text.
  if [ -f "$reloaddir/viewers" ] && [ ! -L "$reloaddir/viewers" ]; then
    cp "$reloaddir/viewers" "$H/viewers" && chmod 600 "$H/viewers" || fail "copying the kept viewers into $H"
    echo "solo-stage: viewers: reloaded"
  fi
  if [ -d "$reloaddir/solo.policy" ] && [ ! -L "$reloaddir/solo.policy" ]; then
    if [ -n "$denyverbs" ]; then
      echo "solo-stage: solo.policy: set by this install (--deny-verbs), the kept one not used"
    else
      rm -rf "${H:?}/solo.policy" && cp -a "$reloaddir/solo.policy" "$H/solo.policy" && chmod -R go-rwx "$H/solo.policy" || fail "copying the kept solo.policy into $H"
      echo "solo-stage: solo.policy: reloaded"
    fi
  fi
  if [ -d "$reloaddir/pdf" ] && [ ! -L "$reloaddir/pdf" ]; then
    mkdir -p "$H/pdf"
    for kept_item in "$reloaddir"/pdf/*; do
      if [ -f "$kept_item" ] && [ ! -L "$kept_item" ] && [ ! -e "$H/pdf/${kept_item##*/}" ]; then
        cp -p "$kept_item" "$H/pdf/" || fail "copying the kept ${kept_item##*/} into $H/pdf"
      fi
    done
    echo "solo-stage: pdf: reloaded (the documents this release ships kept as shipped)"
  fi
  if [ -f "$reloaddir/audit" ] && [ ! -L "$reloaddir/audit" ]; then
    { cat "$reloaddir/audit"; [ ! -f "$H/audit" ] || cat "$H/audit"; } > "$H/audit.joined" && mv "$H/audit.joined" "$H/audit" && chmod 600 "$H/audit" \
      || fail "joining the kept audit trail with this install's"
    echo "solo-stage: audit trail: reloaded"
  fi
  for kept_item in "$reloaddir"/audit.*; do
    if [ -f "$kept_item" ] && [ ! -L "$kept_item" ]; then
      cp -a "$kept_item" "$H/${kept_item##*/}" || fail "copying the kept ${kept_item##*/} into $H"
    fi
  done
  # RELOAD-KEPT-END
  # 20 Nov 26 (S.278; the owner, Windows chat, asked whether Keep should restore what the administrator had turned on: "yes"; his rule of 13 Nov: an upgrade does not
  #            shut what the administrator opened, delivered-closed governs a FRESH install).  The kept register record accounts/sduser carries the administrator's
  #            switches; the new install made its own record (its path, group and the switches this install asked about), so only the SWITCHES are read back, and only
  #            ever TO yes: a switch the kept record had on (fields 7-12 SH, OS.EXECUTE, SD.ACCOUNTS and the three edit gates; 15 NET; 18 PINS; 19 RECOVERY; 20-21 MCP;
  #            22 XFER; 23 JOBS; 24 STORED.ANY) is turned on here, one this install turned on stays on, and nothing is turned off or opened that was not.  Field 17
  #            (the tiles that are off) is taken when the new record's is blank.  Not carried: the path, description, group, suspension, the start word (start.default is
  #            kept itself) and the shared account's two (13 and 14).  SD is stopped, so the record is written as a file; a record that cannot be read or written leaves
  #            the install as delivered (closed) and says so.  test-install-keepmods.sh runs this function.
  # REGISTER-CARRY-BEGIN
  carry_register() {   # carry_register KEPT_RECORD NEW_RECORD: prints "solo-stage: register: ..."
    local kept="$1" fresh="$2" out nl=0 n
    if [ ! -f "$kept" ] || [ -L "$kept" ]; then echo "solo-stage: register: none was saved"; return 0; fi
    if [ ! -f "$fresh" ] || [ -L "$fresh" ]; then echo "solo-stage: register: NOT carried (the new install has no register record), the switches are as delivered"; return 0; fi
    [ "$(tail -c1 "$fresh" | od -An -c | tr -d ' ')" = '\n' ] && nl=1
    out="$(mktemp "${fresh}.carry.XXXXXX")" || { echo "solo-stage: register: NOT carried (no scratch file), the switches are as delivered"; return 0; }
    n="$(awk -v kept="$kept" -v nl="$nl" -v tmp="$out" '
      BEGIN { nb = split("7 8 9 10 11 12 15 18 19 20 21 22 23 24", bl, " "); while ((getline l < kept) > 0) k[++nk] = l }
      { f[NR] = $0 }
      END {
        top = NR; changed = 0
        for (i = 1; i <= nb; i++) { j = bl[i] + 0
          if (tolower(k[j]) == "yes" && tolower(f[j]) != "yes") { f[j] = "yes"; changed++; if (j > top) top = j } }
        if (k[17] != "" && f[17] == "") { f[17] = k[17]; changed++; if (17 > top) top = 17 }
        for (i = 1; i <= top; i++) printf "%s%s", f[i], (i < top || nl == 1) ? "\n" : "" > tmp
        print changed }' "$fresh")" || n=""
    if [ -n "$n" ] && cat "$out" > "$fresh"; then
      echo "solo-stage: register: $n switch(es) carried from the kept record"
    else
      echo "solo-stage: register: NOT carried (the record could not be written), the switches are as delivered"
    fi
    rm -f "$out"
    return 0
  }
  # REGISTER-CARRY-END
  carry_register "$reloaddir/accounts/sduser" "$H/accounts/sduser"
  # 24 Oct 26 (PAL-36, the owner: "build the keep cycle"): the administrator's site-local VOC additions (newvoc.mods, QM4 gap 501) were kept beside the account
  # by deletesdsolo.sh; put them back BEFORE the VOC is refreshed below, because UPDATE.ACCOUNTS applies them.  Only a real directory is taken (the installer's
  # is_kept_tree refuses a link); the new tree has none of its own, and whatever is there is replaced whole.  The line the installer reads is printed either way.
  reload_mods="none was saved"
  if [ -d "$reloaddir/newvoc.mods" ] && [ ! -L "$reloaddir/newvoc.mods" ]; then
    rm -rf "$H/newvoc.mods" || fail "removing the new tree's newvoc.mods before the reload"
    cp -a "$reloaddir/newvoc.mods" "$H/newvoc.mods" || fail "copying the kept newvoc.mods into $H"
    chmod -R go-rwx "$H/newvoc.mods"
    reload_mods="reloaded"
  fi
  echo "solo-stage: newvoc.mods: $reload_mods"
  # 9 Nov 26 (Solo carry 22; SD Core's S.87 VOC deletion list): the copies the VOC update saved of the records it removed (voc_removed.saved, which
  # RESTORE.VOC puts back) were kept beside the account by deletesdsolo.sh, as newvoc.mods is; a real directory only, replacing the new tree's empty one.
  if [ -d "$reloaddir/voc_removed.saved" ] && [ ! -L "$reloaddir/voc_removed.saved" ]; then
    rm -rf "$H/voc_removed.saved" || fail "removing the new tree's voc_removed.saved before the reload"
    cp -a "$reloaddir/voc_removed.saved" "$H/voc_removed.saved" || fail "copying the kept voc_removed.saved into $H"
    chmod -R go-rwx "$H/voc_removed.saved"
    echo "solo-stage: voc_removed.saved: reloaded"
  fi
  if [ -f "$reloaddir/sd.conf" ]; then
    cp "$H/sd.conf" "$H/sd.conf.default" || fail "keeping the default sd.conf"
    cp "$reloaddir/sd.conf" "$H/sd.conf" && chmod 600 "$H/sd.conf" || fail "copying the saved sd.conf"
    strip_retired_conf "$H/sd.conf"
    if "$SD" -start > "$H/.reload-start.log" 2>&1; then
      reload_conf="reloaded"
    else
      reload_conf="NOT accepted by SD, the default was kept ($(tr '\n' ' ' < "$H/.reload-start.log" | cut -c1-160))"
      echo "the saved sd.conf was not accepted: $(tr '\n' ' ' < "$H/.reload-start.log" | cut -c1-200)"
      cp "$H/sd.conf.default" "$H/sd.conf"
      "$SD" -stop >/dev/null 2>&1 || true
    fi
    rm -f "$H/sd.conf.default" "$H/.reload-start.log"
  fi
  "$SD" -stop >/dev/null 2>&1 || true
  "$SD" -start || fail "$SD -start after the reload"
  echo "Refreshing the reloaded account's VOC ($SD -internal UPDATE.ACCOUNTS ALL)"
  ua_out="$(sdi UPDATE.ACCOUNTS ALL 2>&1)" || true
  ua_plain="$(printf '%s\n' "$ua_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
  printf '%s\n' "$ua_plain" | tail -4
  printf '%s\n' "$ua_plain" | grep -qx '1 account(s) had their VOC updated from the shipped vocabulary.' \
    || fail "after the reload, UPDATE.ACCOUNTS ALL did not print '1 account(s) had their VOC updated ...'"
  convert_nocase
  examples_step                                  # 17 Nov 26 (S.261): the kept account may be from a release with no examples.bp
  # 17 Nov 26 (S.247): the kept job definitions get their timers again (deletesdsolo.sh removed the units with the others).  A failure is said and the
  #            reload goes on: the definitions are kept, and set.job lists each job "not scheduled" until it is set again.
  # JOBS-RESTORE-BEGIN
  if [ -d "$H/\$jobs" ] && [ ! -L "$H/\$jobs" ]; then
    jr_out="$(sdi SET.JOB RESTORE 2>&1)" || true
    jr_plain="$(printf '%s\n' "$jr_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g')"
    # 22 Nov 26  S.299: set.job restore prints its count line even when jobs failed ("0 job(s) given their timers again"), and that line was read
    #            as success, so the red box never saw a failed timer.  Success is now every kept definition counted; each one that was not given its
    #            timer is named on a line of its own, for the installer to print the step that makes it again.
    jr_n="$(printf '%s\n' "$jr_plain" | sed -n -E 's/^([0-9]+) job\(s\) given their timers again from the kept definitions$/\1/p' | head -1)"
    jr_total=0
    for jr_f in "$H/\$jobs"/*; do
      if [ -f "$jr_f" ]; then jr_total=$((jr_total + 1)); fi
    done
    if [ -n "$jr_n" ] && [ "$jr_n" -eq "$jr_total" ]; then
      echo "solo-stage: jobs: $(printf '%s\n' "$jr_plain" | grep -E '^[0-9]+ job\(s\) given' | head -1)"
    else
      echo "solo-stage: jobs: the kept definitions were NOT given their timers: $(printf '%s\n' "$jr_plain" | tail -3 | tr '\n' ' ' | cut -c1-200)"
      for jr_f in "$H/\$jobs"/*; do
        [ -f "$jr_f" ] || continue
        jr_name="${jr_f##*/}"
        # with a count line only the jobs it complained of ("NAME: ...") and the names it skips as not plain failed; with none, all did
        if [ -n "$jr_n" ] && [[ "$jr_name" =~ ^[a-z]([a-z0-9-]{0,30}[a-z0-9])?$ ]] && ! printf '%s\n' "$jr_plain" | grep -q "^$jr_name: "; then
          continue
        fi
        echo "solo-stage: job-not-restored: $jr_name"
      done
    fi
  fi
  # JOBS-RESTORE-END
  echo "SOLO RELOAD DONE data=reloaded config=$reload_conf"
fi

# 14 Nov 26 - S.234 N1, SD Core's SOURCE-GONE (S.198; owner, 10 Nov: "the gpl.bp and c source should never be installed just distributed with the
#            installer"; "it applies to linux").  Last, because every step above runs programs through the gpl.bp VOC entry.  The VOC records that name
#            the source go first (they leave voc_template too, or the VOC update at a login would bring them back), then the source and build files.  An
#            upgrade copies the source in for its build, so this also clears what an older install left.  Solo's cproc has no IS_INSTALL code (LSOLO 30),
#            so unlike SD Core there is no closing recompile.  Judged on DELETE's own count and on each name being gone.  --keep-source skips it.
# SOURCE-GONE-BEGIN
if [ "$keepsource" -eq 0 ]; then
  echo
  echo "Removing the source from the installed tree ($SD -internal DELETE VOC gpl.bp first.compile second.compile)"
  sg_out="$(sdi DELETE VOC gpl.bp first.compile second.compile 2>&1)" || true
  printf '%s\n' "$sg_out" | sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g' | tail -2
  printf '%s\n' "$sg_out" | grep -qF '3 record(s) deleted' || fail "DELETE VOC gpl.bp first.compile second.compile did not say '3 record(s) deleted'"
  for source_item in gpl.bp gplsrc gplobj gplbld gpl.src Makefile voc_template/gpl.bp voc_template/first.compile voc_template/second.compile; do
    rm -rf -- "${H:?}/$source_item"
    [ ! -e "$H/$source_item" ] || fail "$H/$source_item could not be removed"
  done
  echo "solo-stage: source: removed (gpl.bp, gplsrc, gplobj, gplbld, gpl.src, Makefile)"
else
  echo "solo-stage: source: kept (--keep-source)"
fi
# SOURCE-GONE-END

upgrade_ok=1
if [ "$upgrade" -eq 1 ]; then
  echo
  echo "solo-stage: UPGRADE COMPLETE in $H"
  echo "  the safety copy of the tree as it was is $UPGRADE_BACKUP (delete it when you are satisfied)"
  echo "$UPGRADE_BACKUP" > "$H/.last-upgrade-backup"
  "$SD" -stop >/dev/null 2>&1 || true
  exit 0
fi
echo
echo "solo-stage: bootstrap passes 1-3, THIRD.COMPILE and the account completed in $H"
echo "  SD is running from $H; stop it with: $SD -stop"
