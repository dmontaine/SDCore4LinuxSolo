#!/bin/bash
# test-install-solofwzones.sh - S.333 and S.336 carried into SD Core Solo for Linux (3 Dec 2026; SD Core 0adf0461, its test-install-fwzones.sh).  The owner,
# 3 Dec 2026: "Every zone, as Windows", and of the narrowing, "sd opens the ports up but the admin can close them in specific zones using the firewall".
# Solo's installer puts an open door's rule (4249 the API, 4251 ssh) into EVERY ACTIVE firewalld zone, runtime and saved, or into an installed but inactive
# ufw or firewalld (S.336, audit D4: SD Core's order), and records each in <home>/fw-zones; an upgrade or a reload of kept data keeps the administrator's
# narrowing; the uninstaller removes by the record; the record stays with kept data; solo-service.sh's printed line names every zone and finds /usr/sbin/ufw.
# No install, no sudo (a function), no firewalld (gplbld/fake-firewalld.sh, copied as firewall-cmd and firewall-offline-cmd), no ufw (a function).
# Exit 0 every row held, 1 one did not, 2 it could not run.
#
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/test-install-solofwzones.sh [--selftest]
#
# THE BLOCKS.  installsdsolo.sh FW-ZONES (fw_open and its helpers) and FW-KEEP (the record carried over kept data, fw_keep) under the installer's
# `set -euo pipefail`; is_kept_tree; deletesdsolo.sh SOLO-FIREWALL, FW-RECORD-READ and keep_prune under the remover's `set -uo pipefail`; solo-service.sh FW-HINT.
# have_ufw is set by each case (this computer's own /usr/sbin/ufw must not decide a row); that it looks for /usr/sbin/ufw is read as TEXT (F1).
# It cannot say a real firewalld or ufw changed, nor that the printed line works when typed: that is a real-install row (S.335), NOT run for this change.
#
#   Z1  two active zones: 4249/tcp added to both, runtime and saved, both recorded, no --reload
#   Z2  a zone with target ACCEPT and a zone already listing it: nothing added there, neither recorded
#   Z3  firewalld installed but stopped (D4): the default zone's saved set (firewall-offline-cmd), recorded, and said
#   Z4  upgrade / reload (fw_keep=1) with the record: a zone closed by hand stays closed, an unrecorded active zone is not opened, nothing added
#   Z5  fw_keep=1 with no record for the port (an install before 3 Dec 26): every active zone, as Z1
#   Z6  a rule that cannot be added: the red warning's line is the every-zone one
#   U1  ufw installed but not active (D4): the rule goes into its rules, recorded "(ufw)", and said
#   U2  fw_keep=1, ufw's rule for every address was taken out (narrowed by address): none added, said
#   U3  fw_keep=1, ufw's rule for every address still there: allowed again (idempotent), not taken for narrowed
#   N1  no firewall at all: the warning, nothing recorded
#   K1  FW-KEEP: the kept record is copied into the new tree; fw_keep is 1 on a reload or an upgrade and 0 on a start-clean install
#   K2  keep_prune keeps fw-zones; is_kept_tree accepts a kept tree holding it
#   D1  delete, firewalld running: out of the recorded zones only, runtime and saved; a zone closed by hand said and left; an entry not on the record untouched
#   D2  delete, firewalld stopped: out of the recorded zone's saved set (firewall-offline-cmd)
#   D3  keep: nothing removed, the recorded zone said
#   D4  FW-RECORD-READ reads the record, and comes before the tree is removed
#   H1  solo-service.sh's line for a running firewalld names every active zone, runtime and saved
#   F1  have_ufw (installer) and fw_hint (solo-service.sh) look for /usr/sbin/ufw too (text)
#
# --selftest breaks the scripts in the ways listed at the end and requires the rows to notice each one.  Each row was made to fail once by hand (3 Dec 26).
set -uo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
THIS="$HERE/$(basename "${BASH_SOURCE[0]}")"
ROOT="$(cd "$HERE/../../.." && pwd)"
INSTALLER="${INSTALLER:-$ROOT/installsdsolo.sh}"
REMOVER="${REMOVER:-$ROOT/deletesdsolo.sh}"
SERVICE="${SERVICE:-$HERE/solo-service.sh}"
FAKE="$HERE/fake-firewalld.sh"
passed=0; failed=0
row() {   # row "name" ok(0|1) ["detail"]
  if [ "$2" = 0 ]; then passed=$((passed+1)); echo "  [PASS] $1"
  else failed=$((failed+1)); echo "  [FAIL] $1${3:+   <- $3}"; fi
}

if [ "${1:-}" = "--selftest" ]; then
  T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
  caught=0; missed=0
  mutant() {   # name, file (i r s), sed expression
    local f="$T/$1.sh" ei="$INSTALLER" er="$REMOVER" es="$SERVICE" src
    case "$2" in i) src="$INSTALLER" ;; r) src="$REMOVER" ;; s) src="$SERVICE" ;; esac
    sed -e "$3" "$src" > "$f"
    if cmp -s "$src" "$f"; then echo "  [MISSED] $1: the mutation changed nothing"; missed=$((missed+1)); return; fi
    case "$2" in i) ei="$f" ;; r) er="$f" ;; s) es="$f" ;; esac
    if INSTALLER="$ei" REMOVER="$er" SERVICE="$es" bash "$THIS" > "$T/$1.out" 2>&1; then echo "  [MISSED] $1: the check still passed"; missed=$((missed+1))
    else echo "  [caught] $1"; caught=$((caught+1)); fi
  }
  echo "selftest: the real scripts first (must pass), then mutants (each must not)"
  bash "$THIS" > "$T/real.out" 2>&1 || { echo "  [FAIL] the real scripts do not pass:"; tail -8 "$T/real.out"; exit 1; }
  echo "  [ok] the real scripts pass"
  mutant default-zone-only   i 's/    z="\$(sudo firewall-cmd --get-active-zones /    z="$(sudo firewall-cmd --get-default-zone /'
  mutant not-recorded        i 's/    fw_record_add "\$1" "\$z" || warn/    : "$1" "$z" || warn/'
  mutant saved-only          i 's/{ sudo firewall-cmd -q --zone="\$z" --add-port="\$1" \&\& /{ /'
  mutant stopped-fwd-skipped i 's/^  elif command -v firewall-cmd >\/dev\/null 2>\&1 || command -v firewall-offline-cmd/  elif false/'
  mutant inactive-ufw-skipped i 's/^  elif have_ufw; then echo ufw/  elif false; then echo ufw/'
  mutant narrowing-reopened  i 's/      if \[ "\$fw_keep" -eq 1 \] \&\& \[ -n "\$kz" \]; then/      if false; then/'
  mutant ufw-narrow-ignored  i 's/      if \[ "\$fw_keep" -eq 1 \] \&\& printf/      if false \&\& printf/'
  mutant failure-default     i 's/then fw_failed "\$what" "\$(fwd_every_zone_cmd "\$port\/tcp")"/then fw_failed "$what" "sudo firewall-cmd --add-port=$port\/tcp"/'
  mutant record-not-carried  i 's/^  cp "\$kept_aside\/fw-zones" "\$fw_rec"/  : "$kept_aside\/fw-zones" "$fw_rec"/'
  mutant keep-not-set        i 's/then fw_keep=1; fi$/then :; fi/'
  mutant kept-tree-refuses   i 's/|doors.saved|fw-zones) {/|doors.saved) {/'
  mutant usr-sbin-ufw-gone   i 's/^have_ufw() { command -v ufw >\/dev\/null 2>\&1 || \[ -x \/usr\/sbin\/ufw \]; }/have_ufw() { command -v ufw >\/dev\/null 2>\&1; }/'
  mutant prune-drops-record  r 's/then keep+=(! -name fw-zones); fi/then :; fi/'
  mutant saved-not-removed   r 's/        if sudo -n firewall-cmd -q --permanent --zone="\$z" --remove-port="\$p\/tcp" 2>\/dev\/null; then/        if true; then/'
  mutant runtime-not-removed r 's/^        sudo -n firewall-cmd -q --zone="\$z" --remove-port=/        : firewall-cmd -q --zone="$z" --remove-port=/'
  mutant offline-not-removed r 's/      elif sudo -n firewall-offline-cmd --zone="\$z" --remove-port="\$p\/tcp"/      elif true || sudo -n firewall-offline-cmd --zone="$z" --remove-port="$p\/tcp"/'
  mutant keep-removes        r 's/^      if \[ "\$mode" = keep \]; then/      if false; then/'
  mutant record-not-read     r 's/^if \[ -f "\$H\/fw-zones" \] \&\& \[ ! -L "\$H\/fw-zones" \]; then fw_rec_text=/if false; then fw_rec_text=/'
  mutant hint-default-zone   s 's/sudo firewall-cmd --get-active-zones | grep/sudo firewall-cmd --get-default-zone | grep/'
  mutant hint-no-usr-sbin    s 's/^  elif command -v ufw >\/dev\/null 2>\&1 || \[ -x \/usr\/sbin\/ufw \]; then/  elif command -v ufw >\/dev\/null 2>\&1; then/'
  echo "selftest: $caught caught, $missed missed"
  [ "$missed" -eq 0 ]
  exit $?
fi

for f in "$INSTALLER" "$REMOVER" "$SERVICE" "$FAKE"; do [ -r "$f" ] || { echo "test-install-solofwzones: CANNOT RUN - $f is not there"; exit 2; }; done
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cut_block() { awk -v b="# $2-BEGIN" -v e="# $2-END" '$0 == b { f = 1; next } $0 == e { f = 0 } f { print }' "$1"; }
ZONES="$(cut_block "$INSTALLER" FW-ZONES)"; FWKEEP="$(cut_block "$INSTALLER" FW-KEEP)"
DFW="$(cut_block "$REMOVER" SOLO-FIREWALL)"; DREAD="$(cut_block "$REMOVER" FW-RECORD-READ)"; HINT="$(cut_block "$SERVICE" FW-HINT)"
PRUNE="$(awk '/^# BEGIN keep_prune$/,/^# END keep_prune$/' "$REMOVER")"; KEPT="$(awk '/^is_kept_tree\(\) \{/,/^# END is_kept_tree$/' "$INSTALLER")"
echo "installer : $INSTALLER"; echo "remover   : $REMOVER"; echo "service   : $SERVICE"
for b in ZONES FWKEEP DFW DREAD HINT PRUNE KEPT; do [ -n "${!b}" ] || { echo "test-install-solofwzones: CANNOT RUN - no $b block"; exit 2; }; done
mkdir -p "$T/bin" "$T/home"
cp "$FAKE" "$T/bin/firewall-cmd"; cp "$FAKE" "$T/bin/firewall-offline-cmd"; chmod 755 "$T/bin/firewall-cmd" "$T/bin/firewall-offline-cmd"
REC="$T/home/fw-zones"

fw_reset() {   # running|stopped|none DEFAULT "ACTIVE ZONES" - an empty state, each active zone bound to an interface; "none": no firewalld programs
  rm -rf "$T/fw" "$REC"; mkdir -p "$T/fw/perm" "$T/fw/rt"; : > "$T/fw/log"
  [ "$1" = running ] && : > "$T/fw/running"
  [ "$1" = none ] && : > "$T/fw/absent"
  echo "$2" > "$T/fw/default"
  : > "$T/fw/active"; local z i=0
  for z in $3; do i=$((i+1)); printf '%s\n  interfaces: eth%s\n' "$z" "$i" >> "$T/fw/active"; done
}
has() { grep -qx "$3" "$T/fw/$1/$2" 2>/dev/null; }   # has perm|rt ZONE "port 4249/tcp"
fwpath() { if [ -e "$T/fw/absent" ]; then printf '%s' "$PATH"; else printf '%s' "$T/bin:$PATH"; fi; }

run_open() {   # run_open FW_KEEP   (env: UFW_ON, UFW_ACTIVE, UFW_ADDED, FAIL_ADD) - fw_open 4249 "the API"
  FAKE_FW="$T/fw" H="$T/home" BLK="$ZONES" KEEP="$1" PATH="$(fwpath)" bash -c '
    set -euo pipefail
    HOME_DIR=$H
    say() { printf "%s\n" "$*"; }; warn() { printf "WARN %s\n" "$*"; }
    fw_failed() { printf "FW-FAILED %s | %s\n" "$1" "$2"; }
    sudo() { if [ "$1" = -n ]; then shift; fi; case "$*" in *--add-port*) if [ -n "${FAIL_ADD:-}" ]; then return 1; fi ;; esac; "$@"; }
    systemctl() { [ "$*" = "is-active --quiet firewalld" ] && [ -e "$FAKE_FW/running" ]; }
    ufw() { echo "ufw $*" >> "$FAKE_FW/log"
      case "$*" in
        status) if [ -n "${UFW_ACTIVE:-}" ]; then echo "Status: active"; else echo "Status: inactive"; fi ;;
        "show added") printf "Added user rules (see ufw status for running firewall):\n%s\n" "${UFW_ADDED:-}" ;;
      esac; return 0; }
    eval "$BLK"
    have_ufw() { [ -n "${UFW_ON:-}" ]; }
    fw_keep=$KEEP
    fw_open 4249 "the API"; echo "RC=$?"' 2>&1
}

# Z1
fw_reset running public "public home"; o="$(run_open 0)"
row "Z1 two active zones: 4249/tcp added to both, runtime and saved, both recorded, no --reload" \
  "$(has perm public 'port 4249/tcp' && has rt public 'port 4249/tcp' && has perm home 'port 4249/tcp' && has rt home 'port 4249/tcp' \
     && grep -qx '4249/tcp public' "$REC" && grep -qx '4249/tcp home' "$REC" && ! grep -q -- '--reload' "$T/fw/log" && [[ "$o" == *RC=0* ]] && echo 0 || echo 1)" "$o"
# Z2
fw_reset running public "public trusted work"; echo "target ACCEPT" > "$T/fw/perm/trusted"; echo "port 4249/tcp" > "$T/fw/perm/work"; o="$(run_open 0)"
row "Z2 a zone with target ACCEPT and a zone already listing it: nothing added there, neither recorded; the other zone gets it" \
  "$(! has perm trusted 'port 4249/tcp' && ! grep -q trusted "$REC" && ! grep -q work "$REC" && has perm public 'port 4249/tcp' \
     && [[ "$o" == *"zone trusted already admits"* && "$o" == *"zone work already admits"* ]] && echo 0 || echo 1)" "$o"
# Z3
fw_reset stopped public ""; o="$(run_open 0)"
row "Z3 firewalld installed but stopped (D4): the default zone's saved set gets it, recorded, and it is said" \
  "$(has perm public 'port 4249/tcp' && grep -qx '4249/tcp public' "$REC" && grep -q '^firewall-offline-cmd --zone=public --add-port=4249/tcp' "$T/fw/log" \
     && [[ "$o" == *"installed but not running"* ]] && echo 0 || echo 1)" "$o"
# Z4
fw_reset running public "public home work"; echo "port 4249/tcp" > "$T/fw/perm/public"; echo "port 4249/tcp" > "$T/fw/rt/public"
printf '# header\n4249/tcp public\n4249/tcp home\n4251/tcp work\n' > "$REC"; o="$(run_open 1)"
row "Z4 upgrade or reload with the record: home (closed by hand) stays closed and is said; work (not on the record for 4249) is not opened; nothing added" \
  "$(! has perm home 'port 4249/tcp' && ! has rt home 'port 4249/tcp' && ! has perm work 'port 4249/tcp' && ! grep -q -- '--add-port' "$T/fw/log" \
     && [[ "$o" == *"zone home no longer admits"*"left closed"* && "$o" == *"zone public still admits"* ]] && echo 0 || echo 1)" "$o"
# Z5
fw_reset running public "public home"; printf '# header\n4251/tcp public\n' > "$REC"; o="$(run_open 1)"
row "Z5 fw_keep=1 with no record for the port (an install before 3 Dec 26): every active zone, recorded" \
  "$(has perm public 'port 4249/tcp' && has perm home 'port 4249/tcp' && grep -qx '4249/tcp home' "$REC" && echo 0 || echo 1)" "$o"
# Z6
fw_reset running public "public"; o="$(FAIL_ADD=1 run_open 0)"
row "Z6 a rule that cannot be added: the warning's line adds it to every active zone, runtime and saved" \
  "$([[ "$o" == *"FW-FAILED the API | for z in \$(sudo firewall-cmd --get-active-zones"*"--zone=\"\$z\" --add-port=4249/tcp && sudo firewall-cmd --permanent --zone=\"\$z\" --add-port=4249/tcp; done"* ]] && ! [ -e "$REC" ] && echo 0 || echo 1)" "$o"
# U1
fw_reset none public ""; o="$(UFW_ON=1 run_open 0)"
row "U1 ufw installed but not active (D4): 'ufw allow 4249/tcp' is run, recorded as (ufw), and it is said" \
  "$(grep -qx 'ufw allow 4249/tcp' "$T/fw/log" && grep -qx '4249/tcp (ufw)' "$REC" && [[ "$o" == *"installed but not active"* ]] && echo 0 || echo 1)" "$o"
# U2
fw_reset none public ""; printf '# header\n4249/tcp (ufw)\n' > "$REC"
o="$(UFW_ON=1 UFW_ACTIVE=1 UFW_ADDED='ufw allow from 192.0.2.0/24 to any port 4249 proto tcp' run_open 1)"
row "U2 upgrade or reload, ufw narrowed by address since this product added its rule: no rule for every address is added, and it is said" \
  "$(! grep -qx 'ufw allow 4249/tcp' "$T/fw/log" && [[ "$o" == *"narrowed after this product added it"* ]] && echo 0 || echo 1)" "$o"
# U3
fw_reset none public ""; printf '# header\n4249/tcp (ufw)\n' > "$REC"
o="$(UFW_ON=1 UFW_ACTIVE=1 UFW_ADDED='ufw allow 4249/tcp' run_open 1)"
row "U3 upgrade or reload, ufw's rule for every address still there: allowed again, not taken for narrowed" \
  "$(grep -qx 'ufw allow 4249/tcp' "$T/fw/log" && [[ "$o" != *"narrowed"* ]] && echo 0 || echo 1)" "$o"
# N1
fw_reset none public ""; o="$(run_open 0)"
row "N1 no firewall: the warning, nothing recorded" "$([[ "$o" == *"WARN the API is open on port 4249"* ]] && ! [ -e "$REC" ] && echo 0 || echo 1)" "$o"

run_keep() {   # run_keep UPGRADE RELOAD_DIR KEPT_ASIDE
  H="$T/new" BLK="$FWKEEP" UP="$1" RD="$2" KA="$3" bash -c '
    set -euo pipefail
    HOME_DIR=$H; fw_rec="$HOME_DIR/fw-zones"; fw_keep=0; upgrade=$UP; reload_dir=$RD; kept_aside=$KA
    warn() { printf "WARN %s\n" "$*"; }
    eval "$BLK"
    echo "KEEP=$fw_keep"; cat "$fw_rec" 2>/dev/null || echo "NO-RECORD"' 2>&1
}
rm -rf "$T/new" "$T/aside"; mkdir -p "$T/new" "$T/aside"; printf '# header\n4249/tcp public\n' > "$T/aside/fw-zones"
o1="$(run_keep 0 "$T/aside" "$T/aside")"
rm -f "$T/new/fw-zones"; o2="$(run_keep 0 "" "$T/aside")"
rm -f "$T/new/fw-zones"; o3="$(run_keep 1 "" "")"
row "K1 FW-KEEP: the kept record is carried into the new tree (reload and start-clean alike); fw_keep is 1 on a reload or an upgrade, 0 on a start-clean install" \
  "$([[ "$o1" == *KEEP=1*"4249/tcp public"* && "$o2" == *KEEP=0*"4249/tcp public"* && "$o3" == *KEEP=1*NO-RECORD* ]] && echo 0 || echo 1)" "$o1 // $o2 // $o3"

rm -rf "$T/kp"; mkdir -p "$T/kp/user_accounts/sduser/voc" "$T/kp/bin"; printf '4249/tcp public\n' > "$T/kp/fw-zones"; : > "$T/kp/junk"
o="$(BLK="$PRUNE" D="$T/kp" bash -c 'set -uo pipefail; eval "$BLK"; keep_prune "$D"' 2>&1)"
: > "$T/kp/.sdcore-kept"; rm -rf "$T/kp/bin"
k="$(BLK="$KEPT" D="$T/kp" bash -c 'set -euo pipefail; eval "$BLK"; if is_kept_tree "$D"; then echo ACCEPTED; else echo REFUSED; fi' 2>&1)"
row "K2 keep_prune keeps fw-zones (and removes the rest); is_kept_tree accepts a kept tree holding it" \
  "$([ -f "$T/kp/fw-zones" ] && [ ! -e "$T/kp/junk" ] && [ "$k" = ACCEPTED ] && echo 0 || echo 1)" "$o / $k"

run_del() {   # run_del MODE RECORD_TEXT
  FAKE_FW="$T/fw" BLK="$DFW" RT="$2" PATH="$(fwpath)" bash -c '
    set -uo pipefail
    say() { printf "%s\n" "$*"; }; warn() { printf "WARN %s\n" "$*"; }
    sudo() { if [ "$1" = -n ]; then shift; fi; "$@"; }
    systemctl() { [ "$*" = "is-active --quiet firewalld" ] && [ -e "$FAKE_FW/running" ]; }
    ufw() { return 1; }
    fw_rec_text=$RT
    eval "$BLK"
    solo_firewall "$1"; echo REACHED-END' _ "$1" 2>&1
}
# D1
fw_reset running public "public home work"
for z in public work; do echo "port 4249/tcp" > "$T/fw/perm/$z"; echo "port 4249/tcp" > "$T/fw/rt/$z"; done
o="$(run_del delete '# header
4249/tcp public
4249/tcp home
4251/tcp (ufw)')"
row "D1 delete, firewalld running: out of the recorded zone (public) runtime and saved; home (closed by hand) said and left; work's entry, not on the record, untouched" \
  "$(! has perm public 'port 4249/tcp' && ! has rt public 'port 4249/tcp' && has perm work 'port 4249/tcp' && has rt work 'port 4249/tcp' \
     && [[ "$o" == *"zone home no longer allows TCP 4249"* && "$o" == *"removed TCP 4249 (API) from zone public"* && "$o" == *REACHED-END* ]] && echo 0 || echo 1)" "$o"
# D2
fw_reset stopped public ""; echo "port 4251/tcp" > "$T/fw/perm/dmz"
o="$(run_del delete '4251/tcp dmz')"
row "D2 delete, firewalld stopped: out of the recorded zone's saved set with firewall-offline-cmd" \
  "$(! has perm dmz 'port 4251/tcp' && grep -q '^firewall-offline-cmd --zone=dmz --remove-port=4251/tcp' "$T/fw/log" && echo 0 || echo 1)" "$o"
# D3
fw_reset running public "public"; echo "port 4249/tcp" > "$T/fw/perm/public"; echo "port 4249/tcp" > "$T/fw/rt/public"
o="$(run_del keep '4249/tcp public')"
row "D3 keep: nothing removed, and the recorded zone is said" \
  "$(has perm public 'port 4249/tcp' && has rt public 'port 4249/tcp' && ! grep -q -- '--remove-port' "$T/fw/log" && [[ "$o" == *"kept in zone public with your data"* ]] && echo 0 || echo 1)" "$o"
# D4
rm -rf "$T/rd"; mkdir -p "$T/rd"; printf '4249/tcp public\n' > "$T/rd/fw-zones"
o="$(BLK="$DREAD" H="$T/rd" bash -c 'set -uo pipefail; eval "$BLK"; printf "%s\n" "$fw_rec_text"' 2>&1)"
l_read="$(grep -n -m1 '^# FW-RECORD-READ-BEGIN$' "$REMOVER" | cut -d: -f1)"; l_rm="$(grep -n -m1 '^  rm -rf "\$H" || fail "removing \$H"$' "$REMOVER" | cut -d: -f1)"
l_prune="$(grep -n -m1 '^    keep_prune "\$H" || fail' "$REMOVER" | cut -d: -f1)"
row "D4 FW-RECORD-READ reads the record, before keep_prune and before the tree is removed" \
  "$([ "$o" = "4249/tcp public" ] && [ -n "$l_read" ] && [ -n "$l_rm" ] && [ -n "$l_prune" ] && [ "$l_read" -lt "$l_prune" ] && [ "$l_read" -lt "$l_rm" ] && echo 0 || echo 1)" "read=[$o] lines $l_read $l_prune $l_rm"

# H1
fw_reset running public "public"
o="$(FAKE_FW="$T/fw" BLK="$HINT" PATH="$T/bin:$PATH" bash -c 'set -uo pipefail; systemctl() { [ "$*" = "is-active --quiet firewalld" ] && [ -e "$FAKE_FW/running" ]; }; eval "$BLK"; fw_hint 4251' 2>&1)"
row "H1 solo-service.sh, firewalld running: the line to type adds the port to every active zone, runtime and saved" \
  "$([[ "$o" == *"in every active zone"* && "$o" == *"for z in \$(sudo firewall-cmd --get-active-zones | grep -v '^[[:space:]]' | awk '{print \$1}'); do sudo firewall-cmd --zone=\"\$z\" --add-port=4251/tcp && sudo firewall-cmd --permanent --zone=\"\$z\" --add-port=4251/tcp; done"* ]] && echo 0 || echo 1)" "$o"
# F1
row "F1 the installer's have_ufw and solo-service.sh's fw_hint look for /usr/sbin/ufw too (an ordinary user's PATH on Debian has no /usr/sbin)" \
  "$(printf '%s\n' "$ZONES" | grep -qxF 'have_ufw() { command -v ufw >/dev/null 2>&1 || [ -x /usr/sbin/ufw ]; }' \
     && printf '%s\n' "$HINT" | grep -qxF '  elif command -v ufw >/dev/null 2>&1 || [ -x /usr/sbin/ufw ]; then' && echo 0 || echo 1)"

echo
echo "test-install-solofwzones: $passed passed, $failed failed"
[ "$failed" -eq 0 ] && [ "$passed" -gt 0 ]
