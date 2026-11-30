#!/bin/bash
# verify-solo-interactive.sh - the installer's own questions, answered at a (pseudo-)terminal.
#
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/verify-solo-interactive.sh
#
# No sudo.  Run as an ordinary user with a clean git tree (the installer builds the
# COMMITTED head of this repository, as verify-solo-install.sh does).  It drives
# installsdsolo.sh through ptyrun.py exactly as a person at a keyboard would: a weak account
# password (refused, asked again), a confirmation that does not match (asked again), the
# administrator password, the global password question, the API question, ssh, linger and
# "Continue?".  There is no mode question (LSOLO 38): the global password is optional.
# First a run answered "n" at "Continue?" that TYPES a global password (a weak one is
# refused, a confirmation that does not match is asked again) and must change nothing; then
# a run answered "n" that leaves the global password BLANK; then two runs against an install folder that
# holds kept data (the offer to reload it, answered y and answered n; LSOLO 39), which change nothing;
# then a run answered "y" with it
# blank, which does a real install (about three minutes), and is checked by a session with
# the passwords the pty typed and by the record that the computer is not managed.  Linger is
# answered n: it is a persistent account setting and this is a test.  Removes what it
# installed and its scratch directory.
#
# Exit 0 every leg passed, 1 a leg failed, 2 it could not measure.

set -uo pipefail

refuse() { echo "REFUSED: $*" >&2; exit 2; }
[ "$(id -u)" -ne 0 ] || refuse "do not run this as root"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$here/../../.." && pwd)"
INSTALL="$REPO/installsdsolo.sh"
[ -f "$INSTALL" ] || refuse "$INSTALL is missing"
command -v python3 >/dev/null || refuse "python3 is required"
git -C "$REPO" diff --quiet && git -C "$REPO" diff --cached --quiet || refuse "the working tree has uncommitted changes; the installer would install HEAD, not them"
systemctl --user is-active sd-solo.service >/dev/null 2>&1 && refuse "a Solo service is running for this user"
# 14 Nov 26: STOPPING THE SERVICE IS NOT ENOUGH.  A Solo's user units carry no tree path (sd-solo.service, sd-solo-*.socket), so leg 2's install
# replaced them and the cleanup's deletesdsolo.sh removed them - the owner's live Solo lost its service, its ssh and its AI socket.  This
# witness runs only for a user with no Solo installed: as another user, or on a VM.
ls "${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/" 2>/dev/null | grep -q '^sd-solo' \
  && refuse "Solo's user units are installed for this user (${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/sd-solo*); this witness would replace and then remove them.  Run it as a user with no Solo."
ss -ltn 2>/dev/null | grep -q ':14245 ' && refuse "port 14245 is in use"
[ ! -e "$HOME/.sdsolotmp" ] || refuse "$HOME/.sdsolotmp exists; remove it"

W="$(mktemp -d)"; chmod 700 "$W"
H="$W/inst"
cleanup() {
  [ -f "$H/tools/deletesdsolo.sh" ] && bash "$H/tools/deletesdsolo.sh" --delete-data --yes >/dev/null 2>&1
  rm -rf "$W"
}
trap cleanup EXIT
umask 077

ACC='Acct-Ia-Test-4711!'; ADM='Admin-Ia-Test-4712!'; WEAK='weak'; OTHER='Other-Ia-Test-9999!'; GLB='Glob-Ia-Test-4713!'
export SDSOLO_REPO_URL="$REPO"

# 14 Nov 26: the installer clones REPO_BRANCH, which is "main" (the last release), so a run from the Dev tree installed main's source with
# Dev's installer (its solo-stage.sh refused --os-access).  A private copy of the installer clones the branch this repository has checked out;
# it is refused unless that one line is the only difference.
BRANCH="$(git -C "$REPO" rev-parse --abbrev-ref HEAD)"
[ -n "$BRANCH" ] && [ "$BRANCH" != HEAD ] || refuse "the repository is not on a branch"
sed "s/^REPO_BRANCH=\"main\"\$/REPO_BRANCH=\"$BRANCH\"/" "$INSTALL" > "$W/installsdsolo.sh"
chmod 700 "$W/installsdsolo.sh"   # ptyrun.py starts the installer itself, so the copy must be executable
if [ "$BRANCH" != main ]; then
  [ "$(diff "$INSTALL" "$W/installsdsolo.sh" | grep -c '^[<>]')" = 2 ] || refuse "the branch copy of the installer differs in more than its REPO_BRANCH line"
fi
INSTALL="$W/installsdsolo.sh"

echo "verify-solo-interactive inputs:"
echo "  installer  : $INSTALL (a copy that clones $BRANCH)"
echo "  source     : $REPO $BRANCH (HEAD $(git -C "$REPO" rev-parse --short HEAD)) via SDSOLO_REPO_URL"
echo "  scratch    : $W"
echo "  running as : $(id -un) (uid $(id -u))"

pass=0; fail=0; legs=0
leg() { legs=$((legs+1)); if [ "$3" -eq 0 ]; then pass=$((pass+1)); echo "  [PASS] $1 | $2"; else fail=$((fail+1)); echo "  [FAIL] $1 | expected: $2 | saw: $4"; fi; }
strip() { sed -e 's/\x1b\[[0-9;?]*[A-Za-z]//g' -e 's/\r//g'; }
# LSOLO 23: there is no --api-port; the private port goes through the installer's announced test
# hook, which ptyrun.py hands on in its environment.
export SDSOLO_TEST_API_PORT=14245
# 14 Nov 26: ssh is given as --ssh off (this witness never wanted Solo's sshd).  30 Nov 26 (S.315): the API is a menu of three, answered Enter (1, no API),
# which leaves it off as the y/N question's n did; leg 4 checks it.
# --viewer none and --start menu: the reader question is asked only when this machine has a known PDF reader, and the start question has its own
# free check (test-install-start.sh); both made the witness's prompts depend on the machine it runs on.  The shell and OS questions are answered n.
IA() { local t="$1"; shift; python3 "$here/ptyrun.py" --timeout "$t" --arg --home --arg "$H" --arg --skip-packages --arg --ssh --arg off --arg --viewer --arg none --arg --start --arg menu "$INSTALL" "$@"; }

# The answers, in the installer's order.  Each send waits for its prompt.
answers() {   # answers CONTINUE-ANSWER [typed-global] [reload-answer]  (no second argument = the global password left blank;
              # a third = a saved directory is offered first, and it is answered y or n)
  if [ -n "${3:-}" ]; then
    printf '%s\n' expect:'Saved data was found: ' expect:'Reload your saved data and configuration into this new install\? \[Y/n\]' send:"$3"
  fi
  printf '%s\n' expect:'Turn on the shell \(SH\) for your SD account\? \[y/N\]' send:n
  printf '%s\n' expect:'Turn on OS access \(os\.execute, outside files, Python, micro\) for your SD account\? \[y/N\]' send:n
  printf '%s\n' expect:'Choose the account password: ' send:"$WEAK"
  printf '%s\n' expect:'The password must be'
  printf '%s\n' expect:'Choose the account password: ' send:"$ACC"
  printf '%s\n' expect:'Confirm the account password: ' send:"$OTHER"
  printf '%s\n' expect:'The two did not match'
  printf '%s\n' expect:'Choose the account password: ' send:"$ACC"
  printf '%s\n' expect:'Confirm the account password: ' send:"$ACC"
  printf '%s\n' expect:'Choose the administrator password: ' send:"$ADM"
  printf '%s\n' expect:'Confirm the administrator password: ' send:"$ADM"
  if [ -n "${2:-}" ]; then
    printf '%s\n' expect:'Global password \(leave blank if no SD Core server manages this computer\): ' send:"$WEAK"
    printf '%s\n' expect:'The password must be'
    printf '%s\n' expect:'Global password \(leave blank if no SD Core server manages this computer\): ' send:"$GLB"
    printf '%s\n' expect:'Confirm the global password: ' send:"$OTHER"
    printf '%s\n' expect:'The two did not match'
    printf '%s\n' expect:'Global password \(leave blank if no SD Core server manages this computer\): ' send:"$GLB"
    printf '%s\n' expect:'Confirm the global password: ' send:"$GLB"
  else
    printf '%s\n' expect:'Global password \(leave blank if no SD Core server manages this computer\): ' send:
  fi
  printf '%s\n' expect:'3\) local and remote API access'
  printf '%s\n' expect:'Choose 1, 2 or 3 \(Enter for 1\): ' send:
  printf '%s\n' expect:'Keep SD running when you are signed out\? \[Y/n\]' send:n
  printf '%s\n' expect:'Ready to install:'
  printf '%s\n' expect:'Continue\? \[y/N\]' send:"$1"   # 30 Nov 26 (S.316): the default is no; this witness types its answer
}

# ---- 1. answered "n" at "Continue?": nothing is created, and it says so.
mapfile -t steps < <(answers n; printf '%s\n' expect:'cancelled by you; nothing was changed')
t="$(IA 60 "${steps[@]}" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$H" ] && [ ! -e "$HOME/.sdsolotmp" ]; then
  leg "1 answering n at Continue? changes nothing" "every question answered at the terminal, 'cancelled by you', no tree, no download" 0 "cancelled"
else
  leg "1 answering n at Continue? changes nothing" "'cancelled by you; nothing was changed', no tree" 1 "rc=$rc; $(printf '%s\n' "$t" | grep -E 'ptyrun:' | tr '\n' '|')"
  printf '%s\n' "$t" | tail -20
fi
if printf '%s\n' "$t" | grep -qF -e "$ACC" -e "$ADM" -e "$OTHER" -e "$WEAK"; then
  leg "1b no typed password is echoed" "none on the screen" 1 "one is"
else
  leg "1b no typed password is echoed" "none of the four typed passwords on the screen (stars only)" 0 "stars"
fi
if printf '%s\n' "$t" | grep -qF 'global pw     : none - no SD Core server manages this computer'; then
  leg "1d a blank global password reads as none" "the summary says 'global pw : none - no SD Core server manages this computer'" 0 "none"
else
  leg "1d a blank global password reads as none" "'global pw : none - no SD Core server manages this computer'" 1 "$(printf '%s\n' "$t" | grep -F 'global pw' | head -1)"
fi

# ---- 1c. the same, typing a global password (a weak one refused, a mismatch asked again).
mapfile -t steps < <(answers n typed; printf '%s\n' expect:'cancelled by you; nothing was changed')
t="$(IA 60 "${steps[@]}" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$H" ] && [ ! -e "$HOME/.sdsolotmp" ] \
   && printf '%s\n' "$t" | grep -qF 'global pw     : set - an SD Core server is expected to manage this computer' \
   && ! printf '%s\n' "$t" | grep -qF -e "$GLB" -e "$OTHER" -e "$WEAK"; then
  leg "1c a typed global password is checked, then accepted" "weak refused, mismatch asked again, the summary says 'set', no password on the screen, nothing created" 0 "set"
else
  leg "1c a typed global password is checked, then accepted" "summary 'global pw : set', no tree, no echo" 1 "rc=$rc; $(printf '%s\n' "$t" | grep -E 'ptyrun:|global pw' | tr '\n' '|')"
fi

# ---- 1e/1f (LSOLO 39). Data an uninstall left in the install folder (the stamp, the account, sd.conf and
# nothing else) is OFFERED, and the answer decides.  The fixture is made in the install folder, and removed after.
fixture() { rm -rf "$H"; mkdir -p "$H/user_accounts/sduser/voc" && printf 'commit 0123456789abcdef\nkept 2026-10-06T00:00:00+00:00\n' > "$H/.sdcore-kept" && printf '[sd]\nSORTMEM=2048\n' > "$H/sd.conf"; chmod -R go-rwx "$H"; }
fixture
mapfile -t steps < <(answers n "" y; printf '%s\n' expect:'cancelled by you; nothing was changed')
t="$(IA 60 "${steps[@]}" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$t" | grep -qF "Saved data was found: $H" && printf '%s\n' "$t" | grep -qF "reload        : your saved data and configuration from $H" \
   && [ -f "$H/.sdcore-kept" ] && [ ! -e "$H/.sdcoresolo" ]; then
  leg "1e saved data in the install folder is offered, and y puts it in the summary" "'Saved data was found: <folder>', the question, then 'reload : your saved data and configuration from <folder>', the kept folder untouched" 0 "offered, accepted"
else
  leg "1e saved data in the install folder is offered, and y puts it in the summary" "offered, accepted, in the summary, folder untouched" 1 "rc=$rc; $(printf '%s\n' "$t" | grep -E 'ptyrun:|Saved data|reload  ' | tr '\n' '|')"
fi
mapfile -t steps < <(answers n "" n; printf '%s\n' expect:'cancelled by you; nothing was changed')
t="$(IA 60 "${steps[@]}" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && printf '%s\n' "$t" | grep -qF "Saved data was found: $H" && printf '%s\n' "$t" | grep -qF "start clean   : your saved data in $H is moved aside" \
   && ! printf '%s\n' "$t" | grep -qF 'reload        :' && [ -f "$H/.sdcore-kept" ] && [ ! -e "$H/.sdcoresolo" ]; then
  leg "1f answering n starts clean" "offered, n, 'start clean : ... moved aside' and no 'reload' line in the summary, the kept folder untouched (nothing is moved until Continue)" 0 "declined"
else
  leg "1f answering n starts clean" "offered, declined, start-clean line, no reload line" 1 "rc=$rc; $(printf '%s\n' "$t" | grep -E 'ptyrun:|start clean|reload  ' | tr '\n' '|')"
fi
rm -rf "$H"

# ---- 2. answered "y": a real install.
mapfile -t steps < <(answers y; printf '%s\n' expect:'SOLO INSTALL COMPLETE')
t="$(IA 900 "${steps[@]}" 2>&1)"; rc=$?
if [ "$rc" -eq 0 ] && [ -f "$H/.sdcoresolo" ]; then
  leg "2 answering y installs" "the questions answered, 'SOLO INSTALL COMPLETE'" 0 "installed"
else
  leg "2 answering y installs" "'SOLO INSTALL COMPLETE'" 1 "rc=$rc; $(printf '%s\n' "$t" | grep -E 'ptyrun:|REFUSED|FAILED' | tr '\n' '|')"
  printf '%s\n' "$t" | tail -25
  echo; echo "verify-solo-interactive: $pass passed, $fail failed, of $legs legs"; exit 1
fi

# ---- 3. what the person typed is what was installed.
chk() { printf '%s\n' "$1" WHO OFF | timeout 60 "$H/bin/sd-solo" 2>&1 | strip; }
o1="$(chk "$ACC")"; o2="$(printf '%s\n' "$ACC" ADMIN "$ADM" LISTU OFF | timeout 60 "$H/bin/sd-solo" 2>&1 | strip)"; o3="$(chk "$OTHER")"
if printf '%s\n' "$o1" | grep -qE '^[0-9]+ sduser$' && printf '%s\n' "$o2" | grep -qx 'Administrator commands unlocked for this session' \
   && ! printf '%s\n' "$o3" | grep -qE '^[0-9]+ sduser$'; then
  leg "3 the typed passwords are the installed ones" "the account and administrator passwords work; the mismatched one does not" 0 "as typed"
else
  leg "3 the typed passwords are the installed ones" "account pw and admin pw work; the mismatched one does not" 1 "$(printf '%s\n' "$o1" | tail -1) / $(printf '%s\n' "$o2" | tail -1)"
fi

# ---- 3b. the blank global password made an unmanaged computer: no $global record, and the stamp says so.
if [ ! -e "$H/\$cred/\$global" ] && [ "$(sed -n 's/^mode //p' "$H/.sdcore-install")" = "unmanaged" ]; then
  leg "3b a blank global password installs an unmanaged computer" "no \$cred/\$global; .sdcore-install says 'mode unmanaged'" 0 "unmanaged"
else
  leg "3b a blank global password installs an unmanaged computer" "no \$cred/\$global; mode unmanaged" 1 "global-record=$([ -e "$H/\$cred/\$global" ] && echo present || echo absent) mode=$(sed -n 's/^mode //p' "$H/.sdcore-install")"
fi

# ---- 4. the API answer took: Enter (1, no API) leaves the API off, so nothing listens on the port given.
if ss -ltn 2>/dev/null | grep -q ':14245 '; then
  leg "4 the API answer Enter (no API) took" "nothing listening on port 14245" 1 "$(ss -ltn 2>/dev/null | grep ':14245' | head -1)"
else
  leg "4 the API answer Enter (no API) took" "nothing listening on port 14245" 0 "nothing"
fi

echo
echo "verify-solo-interactive: $pass passed, $fail failed, of $legs legs"
[ "$legs" -gt 0 ] || refuse "no leg ran"
[ "$fail" -eq 0 ]
