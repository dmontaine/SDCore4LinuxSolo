#!/bin/bash
#
# test-solofw-units.sh - S.336 (owner, 3 Dec 2026: "assume the user has [sudo] capability ... follow core where possible"; "A helper, like Core's"):
# root's firewall helper gplbld/solo-fw.sh (installed as /usr/local/sbin/sd-solo-fw) and solo-service.sh's FW-DOOR block, which calls it through
# sudo -n and keeps <home>/fw-zones.
#
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/test-solofw-units.sh
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/test-solofw-units.sh --selftest
#
# FREE CHECK: no root, no firewall.  A COPY of the helper is run with its root check and its fixed PATH taken out (in the copy only: the shipped helper
# keeps both, which H0 checks), against stub ufw, firewall-cmd and systemctl that log what they were asked and answer from files.  Exit 0 every row
# passed, 1 a row failed, 2 it could not run.
#
#   H0  the shipped helper refuses anyone but root, sets its own PATH, and takes only open|close|show and api|ssh (4249, 4251 fixed in it)
#   H1  a wrong action or door is refused (exit 2, SD-SOLO-FW FAILED) and nothing is asked of a firewall
#   H2  ufw, open api: "ufw allow 4249/tcp", ADDED 4249/tcp (ufw), DONE; already there: HAS, nothing added
#   H3  ufw, close ssh: exactly "ufw delete allow 4251/tcp" when SD's rule is there; a narrowed rule of the administrator's is not touched
#   H4  firewalld running, open api: every active zone gets 4249/tcp runtime and saved, a zone that already admits it gets nothing (HAS)
#   H5  firewalld running, close api: removed from every zone that LISTS 4249/tcp exactly, runtime and saved; other zones untouched
#   H6  no firewall: NONE, DONE, nothing asked
#   D1  FW-DOOR: open records each ADDED line in fw-zones (made with its header, mode 600); close removes each REMOVED line; no helper -> return 1
#   F1  installsdsolo.sh SOLO-FW-HELPER with remote access: the helper root 0755, the rule visudo-checked before it is put root 0440, the six commands only
#   F2  without remote access: nothing put; a rule left by an earlier install removed
# ANCHORED ON THE COMMANDS the stubs were given and the lines the helper printed.
HERE="$(cd "$(dirname "$0")" && pwd)"
THIS="$HERE/$(basename "$0")"
HELPER="${HELPER:-$HERE/solo-fw.sh}"
SVC="${SVC:-$HERE/solo-service.sh}"

if [ "${1:-}" = "--selftest" ]; then
  W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
  caught=0; missed=0
  mut() {   # name file sed
    local f="$W/$1"; cp "$HELPER" "$f.h"; cp "$SVC" "$f.s"
    if [ "$2" = h ]; then sed -i -e "$3" "$f.h"; cmp -s "$HELPER" "$f.h" && { echo "  [MISSED] $1: changed nothing"; missed=$((missed+1)); return; }
    else sed -i -e "$3" "$f.s"; cmp -s "$SVC" "$f.s" && { echo "  [MISSED] $1: changed nothing"; missed=$((missed+1)); return; }; fi
    if HELPER="$f.h" SVC="$f.s" bash "$THIS" > "$f.out" 2>&1; then echo "  [MISSED] $1"; missed=$((missed+1)); else echo "  [caught] $1"; caught=$((caught+1)); fi
  }
  bash "$THIS" > "$W/real.out" 2>&1 || { echo "  [FAIL] the real files do not pass"; tail -5 "$W/real.out"; exit 1; }
  echo "  [ok] the real files pass"
  mut no-root-check    h 's/^\[ "\$(id -u)" -eq 0 \] || die "must run as root (through sudo)"$/true/'
  mut any-port         h 's/api) port=4249 ;;/api) port=4249 ;; *[0-9]*) port=$2 ;;/'
  mut ufw-open-skipped h 's/    elif ufw allow "\$pp" >\/dev\/null 2>\&1; then echo "ADDED \$pp (ufw)"/    elif true; then echo "ADDED $pp (ufw)"/'
  mut ufw-close-any    h 's/      if ufw delete allow "\$pp"/      if ufw delete allow "$port"/'
  mut fwd-one-zone     h 's/^    for z in \$(fwd_zones); do$/    for z in $(fwd_zones | head -1); do/'
  mut fwd-no-runtime   h 's/        { firewall-cmd -q --zone="\$z" --add-port="\$pp" \&\& /        { /'
  mut door-no-record   s 's/      "ADDED "\*) { \[ -f "\$rec" \]/      "ADDED "*) { false \&\& [ -f "$rec" ]/'
  mut door-no-unrecord s 's/grep -vxF -- "\$p \$w" "\$rec" > "\$rec.new"/cat "$rec" > "$rec.new"/'
  echo "selftest: $caught caught, $missed missed"
  [ "$missed" -eq 0 ]; exit $?
fi

[ -r "$HELPER" ] && [ -r "$SVC" ] || { echo "test-solofw-units: CANNOT RUN - no $HELPER or $SVC"; exit 2; }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin"
pass=0; fail=0
row() { if [ "$2" -eq 0 ]; then pass=$((pass+1)); echo "  [PASS] $1"; else fail=$((fail+1)); echo "  [FAIL] $1   <- $3"; fi; }
echo "helper  : $HELPER"
echo "service : $SVC"

# The test copy: the root check and the fixed PATH out, so it runs as this user against the stubs.
grep -v -e '^\[ "$(id -u)" -eq 0 \] || die' -e '^PATH=/usr/sbin:/usr/bin:/sbin:/bin$' "$HELPER" > "$T/h.sh"
# Stubs.  ufw: "show added" from $T/ufw.added, "status" from $T/ufw.status; firewall-cmd: zones from $T/zones (name list), ports per zone in $T/z.<zone>.
for c in ufw firewall-cmd firewall-offline-cmd systemctl; do
  cat > "$T/bin/$c" <<EOF
#!/bin/bash
echo "$c \$*" >> "$T/log"
D="$T"
case "$c \$*" in
  "ufw show added") cat "\$D/ufw.added" 2>/dev/null ;;
  "ufw status") cat "\$D/ufw.status" 2>/dev/null ;;
  "ufw allow "*|"ufw delete allow "*) exit 0 ;;
  "systemctl is-active --quiet firewalld") [ -e "\$D/fwd.up" ] ;;
  "firewall-cmd --get-active-zones") for z in \$(cat "\$D/zones"); do echo "\$z"; echo "  interfaces: eth0"; done ;;
  "firewall-cmd --get-zones") tr '\n' ' ' < "\$D/allzones"; echo ;;
  "firewall-cmd --get-default-zone") head -1 "\$D/zones" ;;
  *"--get-target") echo default ;;
  *"--query-port="*) z=\$(printf '%s\n' "\$*" | sed -n 's/.*--zone=\([^ ]*\).*/\1/p'); p=\$(printf '%s\n' "\$*" | sed -n 's/.*--query-port=\([^ ]*\).*/\1/p'); grep -qx -- "\$p" "\$D/z.\$z" 2>/dev/null ;;
  *"--list-ports") z=\$(printf '%s\n' "\$*" | sed -n 's/.*--zone=\([^ ]*\).*/\1/p'); tr '\n' ' ' < "\$D/z.\$z" 2>/dev/null; echo ;;
  *) exit 0 ;;
esac
EOF
  chmod +x "$T/bin/$c"
done
reset() { rm -f "$T"/log "$T"/ufw.* "$T"/fwd.up "$T"/zones "$T"/allzones "$T"/z.*; : > "$T/log"; }
helper() { PATH="$T/bin:/usr/bin:/bin" bash "$T/h.sh" "$@" 2>&1; echo "RC=$?"; }
logged() { cat "$T/log" 2>/dev/null | tr '\n' '|'; }

# H0 the shipped helper
row "H0 the shipped helper refuses anyone but root, sets its own PATH, takes only open|close|show and api|ssh (4249 and 4251 fixed in it)" \
  "$(grep -qx '\[ "$(id -u)" -eq 0 \] || die "must run as root (through sudo)"' "$HELPER" && grep -qx 'PATH=/usr/sbin:/usr/bin:/sbin:/bin' "$HELPER" \
     && grep -q 'case "\$2" in api) port=4249 ;; ssh) port=4251 ;; \*) die' "$HELPER" && echo 0 || echo 1)" ""

reset; out=$(helper open 22); out2=$(helper wipe api)
row "H1 a wrong door or action is refused (exit 2, SD-SOLO-FW FAILED), no firewall asked" \
  "$([[ "$out" == *"RC=2"* && "$out" == *"SD-SOLO-FW FAILED"* && "$out2" == *"RC=2"* ]] && [ -z "$(logged | tr -d '|')" ] && echo 0 || echo 1)" "$out / $out2 / $(logged)"

reset; printf 'Status: active\n' > "$T/ufw.status"; printf 'Added user rules:\n' > "$T/ufw.added"
out=$(helper open api); l=$(logged)
printf 'Added user rules:\nufw allow 4249/tcp\n' > "$T/ufw.added"; : > "$T/log"; out2=$(helper open api); l2=$(logged)
row "H2 ufw, open api: ufw allow 4249/tcp, ADDED 4249/tcp (ufw), DONE; already there: HAS and nothing added" \
  "$([[ "$l" == *"ufw allow 4249/tcp|"* && "$out" == *"ADDED 4249/tcp (ufw)"* && "$out" == *"SD-SOLO-FW DONE"* && "$out" == *"RC=0"* && "$out2" == *"HAS 4249/tcp (ufw)"* && "$l2" != *"ufw allow"* ]] && echo 0 || echo 1)" "$out | $l | $out2 | $l2"

reset; printf 'Status: active\n' > "$T/ufw.status"; printf 'Added user rules:\nufw allow 4251/tcp\nufw allow from 192.0.2.0/24 to any port 4249 proto tcp\n' > "$T/ufw.added"
out=$(helper close ssh); l=$(logged); : > "$T/log"; out2=$(helper close api); l2=$(logged)
row "H3 ufw, close ssh: exactly 'ufw delete allow 4251/tcp'; close api with only a narrowed rule deletes nothing" \
  "$([[ "$l" == *"ufw delete allow 4251/tcp|"* && "$out" == *"REMOVED 4251/tcp (ufw)"* && "$l2" != *"delete"* && "$out2" == *"SD-SOLO-FW DONE"* ]] && echo 0 || echo 1)" "$out | $l | $out2 | $l2"

reset; : > "$T/fwd.up"; printf 'public\nhome\n' > "$T/zones"; printf 'public home work\n' > "$T/allzones"; : > "$T/z.public"; printf '4249/tcp\n' > "$T/z.home"
out=$(helper open api); l=$(logged)
row "H4 firewalld running, open api: public gets 4249/tcp runtime and saved; home already admits it (HAS), nothing added there" \
  "$([[ "$l" == *"firewall-cmd -q --zone=public --add-port=4249/tcp|firewall-cmd -q --permanent --zone=public --add-port=4249/tcp|"* && "$l" != *"--zone=home --add-port"* \
     && "$out" == *"ADDED 4249/tcp public"* && "$out" == *"HAS 4249/tcp home"* && "$out" == *"SD-SOLO-FW DONE"* ]] && echo 0 || echo 1)" "$out | $l"

reset; : > "$T/fwd.up"; printf 'public\n' > "$T/zones"; printf 'public\nhome\nwork\n' > "$T/allzones"; printf '4249/tcp\n' > "$T/z.public"; printf '4249/tcp\n' > "$T/z.home"; printf '1025-65535/tcp\n' > "$T/z.work"
out=$(helper close api); l=$(logged)
row "H5 firewalld running, close api: out of public and home (both list it), runtime and saved; work's range untouched" \
  "$([[ "$out" == *"REMOVED 4249/tcp public"* && "$out" == *"REMOVED 4249/tcp home"* && "$out" != *"work"* && "$l" == *"--permanent --zone=home --remove-port=4249/tcp"* && "$l" == *"-q --zone=public --remove-port=4249/tcp"* && "$l" != *"--zone=work --remove-port"* ]] && echo 0 || echo 1)" "$out | $l"

reset; out=$(PATH="$T/empty:/usr/bin:/bin" bash "$T/h.sh" open ssh 2>&1; echo "RC=$?")
row "H6 no firewall: NONE, DONE" "$([[ "$out" == *"NONE"* && "$out" == *"SD-SOLO-FW DONE"* && "$out" == *"RC=0"* ]] && echo 0 || echo 1)" "$out"

# D1 FW-DOOR, cut from solo-service.sh, against a fake helper that prints what it is given to print.
blk=$(awk '/^# FW-DOOR-BEGIN$/,/^# FW-DOOR-END$/' "$SVC")
[ -n "$blk" ] || { echo "test-solofw-units: CANNOT RUN - no FW-DOOR block"; exit 2; }
H="$T/home"; mkdir -p "$H"
printf '#!/bin/bash\ncat "%s/helper.say"\n' "$T" > "$T/fakehelper"; chmod +x "$T/fakehelper"
door() { BLK="$blk" SD_SOLO_FW="$T/fakehelper" bash -c 'sudo() { [ "$1" = -n ] && shift; "$@"; }; eval "$BLK"; fw_door "$@"; echo "RC=$?"' _ "$@" 2>&1; }
printf 'ADDED 4249/tcp public\nADDED 4249/tcp home\nSD-SOLO-FW DONE\n' > "$T/helper.say"; o1=$(door open api "$H")
r1=$(grep -v '^#' "$H/fw-zones" 2>/dev/null | tr '\n' '|'); m1=$(stat -c %a "$H/fw-zones" 2>/dev/null)
printf 'REMOVED 4249/tcp public\nSD-SOLO-FW DONE\n' > "$T/helper.say"; o2=$(door close api "$H")
r2=$(grep -v '^#' "$H/fw-zones" 2>/dev/null | tr '\n' '|')
o3=$(BLK="$blk" SD_SOLO_FW="$T/nohelper" bash -c 'eval "$BLK"; fw_door open api /nowhere; echo "RC=$?"' 2>&1)
row "D1 FW-DOOR: open records each ADDED line (fw-zones made, 600); close takes each REMOVED line out; no helper -> 1 (the line to type instead)" \
  "$([[ "$r1" == "4249/tcp public|4249/tcp home|" && "$m1" = 600 && "$r2" == "4249/tcp home|" && "$o1" == *"RC=0"* && "$o2" == *"RC=0"* && "$o3" == *"RC=1"* ]] && echo 0 || echo 1)" "$o1 | $r1 $m1 | $o2 | $r2 | $o3"

# F1 / F2 the installer's SOLO-FW-HELPER block (installsdsolo.sh), with sudo, visudo, install and rm logged by stubs.
INST="${INST:-$HERE/../../../installsdsolo.sh}"
fb=$(awk '/^# SOLO-FW-HELPER-BEGIN$/,/^# SOLO-FW-HELPER-END$/' "$INST")
[ -n "$fb" ] || { echo "test-solofw-units: CANNOT RUN - no SOLO-FW-HELPER block in $INST"; exit 2; }
fh() { : > "$T/flog"; FB="$fb" RO="$1" EXIST="$2" FLOG="$T/flog" HD="$T/tree" bash -c '
  say() { echo "SAY: $*"; }; warn() { echo "WARN: $*"; }
  sudo() { [ "$1" = -n ] && shift; case "$1" in
      install) echo "$*" >> "$FLOG"; if [ "${@: -1}" != /usr/local/sbin/sd-solo-fw ]; then cp "${@: -2:1}" "$FLOG.rule"; fi ;;
      visudo) echo "$*" >> "$FLOG"; grep -q "NOPASSWD" "${@: -1}" ;;
      test) [ "$EXIST" = 1 ] ;;
      rm) echo "$*" >> "$FLOG" ;;
      *) "$@" ;; esac; }
  HOME_DIR="$HD"; remote_ok="$RO"; eval "$FB"' 2>&1; }
me=$(id -un)
o1=$(fh 1 0); l1=$(tr '\n' '|' < "$T/flog"); rule=$(cat "$T/flog.rule" 2>/dev/null | grep -v '^#')
want="$me ALL=(root) NOPASSWD: /usr/local/sbin/sd-solo-fw open api, /usr/local/sbin/sd-solo-fw open ssh, /usr/local/sbin/sd-solo-fw close api, /usr/local/sbin/sd-solo-fw close ssh, /usr/local/sbin/sd-solo-fw show api, /usr/local/sbin/sd-solo-fw show ssh"
row "F1 with remote access: the helper installed root 0755 from the tree, the rule checked by visudo BEFORE it is installed root 0440 as /etc/sudoers.d/sd-solo-$me, naming exactly the six commands" \
  "$([[ "$l1" == "install -o root -g root -m 0755 $T/tree/tools/solo-fw.sh /usr/local/sbin/sd-solo-fw|visudo -cf "*"|install -o root -g root -m 0440 "*" /etc/sudoers.d/sd-solo-$me|" ]] && [ "$rule" = "$want" ] && [[ "$o1" == *"SAY: Remote access:"* ]] && echo 0 || echo 1)" "$o1 | $l1 | $rule"
o2=$(fh 0 1); l2=$(tr '\n' '|' < "$T/flog"); o3=$(fh 0 0); l3=$(tr '\n' '|' < "$T/flog")
row "F2 without remote access: nothing installed; a rule left by an earlier install is removed, said; none there, nothing done" \
  "$([[ "$l2" == "rm -f /etc/sudoers.d/sd-solo-$me|" && "$o2" == *"removed /etc/sudoers.d/sd-solo-$me"* && -z "$l3" && "$o3" != *SAY* ]] && echo 0 || echo 1)" "$o2 | $l2 | $o3 | $l3"

echo "test-solofw-units: $pass passed, $fail failed"
[ "$pass" -gt 0 ] || { echo "test-solofw-units: NOTHING RAN"; exit 2; }
[ "$fail" -eq 0 ]
