#!/bin/bash
#
# test-install-access.sh - installsdsolo.sh asks SD Core's two access MENUS (S.315, 30 Nov 2026; Core's installsdcore.sh ACCESS-ASK, owner 29 Nov 2026:
# "three options for ssh: 1. no ssh server 2. local ssh access only 3. local and remote ssh access - and then the same type of question for API - of
# course if the ssh server is already installed there would be only two ssh options").  Solo's off / local / open are Core's none / local / remote.
# Core's own check of its menus is test-install-sshchoice.sh in SD Core for Linux.
#
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/test-install-access.sh
#   bash /home/don/SDCoreProject/SDCore4LinuxSolo/sdb_ai/sd64/gplbld/test-install-access.sh --selftest
#   INSTALLER=<copy of the installer> bash .../test-install-access.sh                     (what --selftest uses)
#
# FREE CHECK: no install, no sudo, no sshd.  The block is cut out of the installer, its "< /dev/tty" is taken out so the answers come on stdin, the sshd
# detection line becomes have_sshd=$HAVE, ssh_default_choice is the installer's own (cut between its definition and "# END ssh_default"), and it runs
# under the installer's own set line.  Exit 0 every row passed, 1 a row failed, 2 it could not run.
#
#   S1  no sshd: the ssh menu has three options and says nothing about a kept server; Enter and 1 are off, 2 local, 3 open
#   S2  sshd installed: it says the server is kept, offers two options and never "no ssh server"; Enter and 1 are local, 2 open
#   S3  no sshd and --skip-packages: off, not asked, a warning naming the two commands
#   S4  --ssh given, or not interactive: no ssh question; the given value, or the tightest (off with no sshd, local with one)
#   A1  the API menu: three options; Enter and 1 are off, 2 local, 3 open
#   A2  not interactive -> off; an --api given on the command line is kept and nothing is asked
#   M   any other answer is asked again (3 where only two are offered, a word, 0) and the next answer counts; input that ends takes the tightest
#   Q   ssh is asked before the API, as Core asks them; no (y/N) access question and no off/local/open prompt is left in the installer
#   K   (owner, 29 Nov 2026: "remove it from solo to match core") no question anywhere in the installer asks for an ssh key
#       (no "read -p" naming a key) and no code line uses ssh_key: a key is added after the install with tools/solo-ssh.sh
#       key-add.  The refusals of --ssh-key and ssh-public-key-file are test-sshport-units.py's rows.
# ANCHORED ON THE VARIABLES the block set (api=, ssh=) and on the prompts and menu lines it printed.

HERE="$(cd "$(dirname "$0")" && pwd)"
THIS="$HERE/$(basename "$0")"
TREE="$(cd "$HERE/../../.." && pwd)"
INST="${INSTALLER:-$TREE/installsdsolo.sh}"

if [ "${1:-}" = "--selftest" ]; then
  T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
  caught=0; missed=0; total=0
  A='/^# ACCESS-ASK-BEGIN/,/^# ACCESS-ASK-END/'
  mutant() {
    local f="$T/$1.sh"; total=$((total+1))
    sed -e "$2" "$TREE/installsdsolo.sh" > "$f"
    if cmp -s "$TREE/installsdsolo.sh" "$f"; then echo "  [MISSED] $1: the mutation changed nothing"; missed=$((missed+1)); return; fi
    if INSTALLER="$f" bash "$THIS" > "$T/$1.out" 2>&1; then echo "  [MISSED] $1: the check still passed"; missed=$((missed+1))
    else echo "  [caught] $1"; caught=$((caught+1)); fi
  }
  echo "selftest: the real installer first (must pass), then mutants (each must not)"
  bash "$THIS" > "$T/real.out" 2>&1 || { echo "  [FAIL] the real installer does not pass:"; tail -8 "$T/real.out"; exit 1; }
  echo "  [ok] the real installer passes"
  mutant ssh-enter-local       "$A s/\"\"|1) ssh=\"off\"; break ;;/\"\"|1) ssh=\"local\"; break ;;/"
  mutant ssh-3-local           "$A s/3) ssh=\"open\"; break ;;/3) ssh=\"local\"; break ;;/"
  mutant ssh-kept-2-local      "$A s/2) ssh=\"open\"; break ;;/2) ssh=\"local\"; break ;;/"
  mutant ssh-kept-enter-open   "$A s/\"\"|1) ssh=\"local\"; break ;;/\"\"|1) ssh=\"open\"; break ;;/"
  mutant no-sshd-menu-on-skip  "$A s/\[ \"\$skip_pkgs\" -ne 1 \]/true/"
  mutant kept-menu-offers-none "$A s/  1) local ssh access only\"/  1) no ssh server\"/"
  mutant api-enter-local       "$A s/\"\"|1) api=\"off\"; break ;;/\"\"|1) api=\"local\"; break ;;/"
  mutant api-3-local           "$A s/3) api=\"open\"; break ;;/3) api=\"local\"; break ;;/"
  mutant bad-answer-taken      "$A s/\*) say \"Please answer 1, 2 or 3.\" ;;/*) api=\"open\"; ssh=\"open\"; break ;;/"
  mutant noninteractive-open   "$A s/^    api=\"off\"$/    api=\"open\"/"
  mutant default-no-sshd-local "/^# BEGIN ssh_default/,/^# END ssh_default/ s/else echo off; fi/else echo local; fi/"
  mutant skip-warning-gone     "$A s/then warn \"\$ssh_off_warn\"; fi/then :; fi/"
  mutant old-yn-back           "/^# ACCESS-ASK-END/i read -r -p \"Allow API access from other computers? opens TCP port 4249 (y/N) \" x < /dev/tty || true"
  mutant old-prompt-back       "/^# ACCESS-ASK-END/i read -r -p \"API listener [off/local/open] (default off): \" x < /dev/tty || true"
  mutant key-question-back     "/^# ACCESS-ASK-END/a read -r -p \"Path to a public key to add for ssh into sd (blank to skip): \" ssh_key < /dev/tty || true"
  echo "selftest: $caught of $total mutants caught, $missed missed"
  [ "$missed" -eq 0 ]
  exit $?
fi

cut_block() { awk -v b="# $1-BEGIN" -v e="# $1-END" '$0 == b {f=1; next} $0 == e {f=0} f {print}' "$INST"; }
BLK=$(cut_block ACCESS-ASK)
FN=$(awk '/^ssh_default_choice\(\) *\{/{f=1} f{print} /^# END ssh_default/{f=0}' "$INST")
OPTS=$(grep -m1 -E '^set -' "$INST")
echo "installer : $INST"
[ -z "$BLK" ] && { echo "test-install-access: CANNOT RUN - no ACCESS-ASK block"; exit 2; }
[ -z "$FN" ] && { echo "test-install-access: CANNOT RUN - no ssh_default_choice"; exit 2; }
[ -z "$OPTS" ] && { echo "test-install-access: CANNOT RUN - no set line"; exit 2; }
BLK="${BLK// < \/dev\/tty/}"
BLK=$(printf '%s\n' "$BLK" | sed -E 's/^have_sshd=0; if command -v sshd .*$/have_sshd=$HAVE/')
printf '%s\n' "$BLK" | grep -q '^have_sshd=\$HAVE$' || { echo "test-install-access: CANNOT RUN - the sshd detection line was not found"; exit 2; }

pass=0; fail=0
row() { if [ "$2" -eq 0 ]; then pass=$((pass+1)); echo "  [PASS] $1"; else fail=$((fail+1)); echo "  [FAIL] $1   <- $3"; fi; }

run() {   # input interactive have-sshd skip-packages given-api given-ssh
  printf '%s' "$1" | OPTS="$OPTS" FN="$FN" BLK="$BLK" IA="$2" HAVE="$3" SKIP="$4" GA="$5" GS="$6" bash -c '
      eval "$OPTS"
      say() { echo "SAY: $*"; }; warn() { echo "WARN: $*"; }; refuse() { echo "REFUSED: $*"; exit 3; }
      read() { [ "${2:-}" = -p ] && echo "PROMPT: $3"; builtin read "$@"; }   # read -p prints its prompt only on a terminal
      eval "$FN"
      interactive=$IA; skip_pkgs=$SKIP; api=$GA; ssh=$GS; api_port=4249; ssh_port=4251; managed=0
      eval "$BLK"
      echo "API=$api SSH=$ssh"' 2>&1
}
nprompts() { printf '%s\n' "$1" | grep -c '^PROMPT: Choose' || true; }
has() { printf '%s\n' "$1" | grep -qF -- "$2"; }

# S1 no sshd: three ssh options; the API answered 1 each time.
bad=""
for a in "" 1; do out=$(run "$a"$'\n1\n' 1 0 0 "" ""); [[ "$out" == *"SSH=off"* ]] || bad="$bad '$a'"; done
out=$(run $'2\n1\n' 1 0 0 "" ""); [[ "$out" == *"SSH=local"* ]] || bad="$bad 2"
out=$(run $'3\n1\n' 1 0 0 "" ""); [[ "$out" == *"SSH=open"* ]] || bad="$bad 3"
has "$out" "SAY:   1) no ssh server" && has "$out" "SAY:   3) local and remote ssh access" && ! has "$out" "already installed" || bad="$bad menu-lines"
has "$out" "PROMPT: Choose 1, 2 or 3 (Enter for 1): " || bad="$bad prompt"
row "S1 no sshd: three options, Enter and 1 off, 2 local, 3 open" "$([ -z "$bad" ] && echo 0 || echo 1)" "wrong for:$bad"

# S2 sshd installed: two options, never "no ssh server".
bad=""
for a in "" 1; do out=$(run "$a"$'\n1\n' 1 1 0 "" ""); [[ "$out" == *"SSH=local"* ]] || bad="$bad '$a'"; done
out=$(run $'2\n1\n' 1 1 0 "" ""); [[ "$out" == *"SSH=open"* ]] || bad="$bad 2"
has "$out" "SAY: The ssh server is already installed; it is kept." && has "$out" "SAY:   1) local ssh access only" && ! has "$out" "no ssh server" || bad="$bad menu-lines"
has "$out" "PROMPT: Choose 1 or 2 (Enter for 1): " || bad="$bad prompt"
row "S2 sshd installed: kept, two options, Enter and 1 local, 2 open, no 'no ssh server'" "$([ -z "$bad" ] && echo 0 || echo 1)" "wrong for:$bad"

out=$(run $'3\n1\n' 1 0 1 "" "")
row "S3 no sshd and --skip-packages: off, not asked, a warning with the commands" \
    "$([[ "$out" == *"SSH=off"* && "$out" == *"WARN: no ssh server program"* && "$out" == *"solo-ssh.sh setup"* ]] && [ "$(nprompts "$out")" = 1 ] && echo 0 || echo 1)" "$out"

o1=$(run $'1\n' 1 1 0 "" local); o2=$(run $'1\n' 1 0 0 "" off); o3=$(run "" 0 1 0 "" "" ""); o4=$(run "" 0 0 0 "" "" "")
row "S4 a given --ssh, or no terminal: ssh not asked (local, off; local with sshd, off without)" \
    "$([[ "$o1" == *"SSH=local"* && "$o2" == *"SSH=off"* && "$o3" == *"SSH=local"* && "$o4" == *"SSH=off"* ]] && [ "$(nprompts "$o1")" = 1 ] && [ "$(nprompts "$o2")" = 1 ] && [ "$(nprompts "$o3")" = 0 ] && [ "$(nprompts "$o4")" = 0 ] && ! has "$o4" "WARN:" && echo 0 || echo 1)" "$o1 | $o2 | $o3 | $o4"

bad=""
for a in "" 1; do out=$(run $'1\n'"$a"$'\n' 1 1 0 "" ""); [[ "$out" == *"API=off "* ]] || bad="$bad '$a'"; done
out=$(run $'1\n2\n' 1 1 0 "" ""); [[ "$out" == *"API=local "* ]] || bad="$bad 2"
out=$(run $'1\n3\n' 1 1 0 "" ""); [[ "$out" == *"API=open "* ]] || bad="$bad 3"
has "$out" "SAY:   1) no API" && has "$out" "SAY:   2) local API access only" && has "$out" "SAY:   3) local and remote API access" || bad="$bad menu-lines"
row "A1 the API: three options, Enter and 1 off, 2 local, 3 open" "$([ -z "$bad" ] && echo 0 || echo 1)" "wrong for:$bad"
out1=$(run $'3\n3\n' 0 1 0 "" ""); out2=$(run $'1\n3\n' 1 1 0 local "")
row "A2 not interactive -> off; a given --api is kept and not asked" \
    "$([[ "$out1" == *"API=off "* && "$out2" == *"API=local "* ]] && [ "$(nprompts "$out2")" = 1 ] && echo 0 || echo 1)" "$out1 | $out2"

bad=""
out=$(run $'3\nyes\n1\n0\nmaybe\n3\n' 1 1 0 "" "")
[[ "$out" == *"API=open SSH=local"* ]] || bad="$bad result"
[ "$(printf '%s\n' "$out" | grep -c 'Please answer 1 or 2.')" = 2 ] && [ "$(printf '%s\n' "$out" | grep -c 'Please answer 1, 2 or 3.')" = 2 ] || bad="$bad re-ask"
[ "$(nprompts "$out")" = 6 ] || bad="$bad prompts=$(nprompts "$out")"
out=$(run "" 1 0 0 "" ""); [[ "$out" == *"API=off SSH=off"* ]] || bad="$bad ended-no-sshd"
out=$(run "" 1 1 0 "" ""); [[ "$out" == *"API=off SSH=local"* ]] || bad="$bad ended-sshd"
row "M any other answer is asked again; input that ends takes the tightest" "$([ -z "$bad" ] && echo 0 || echo 1)" "wrong for:$bad"

out=$(run $'1\n1\n' 1 0 0 "" "")
first=$(printf '%s\n' "$out" | grep -m1 -E 'SAY: (ssh access|SD API access)')
yn=$(grep -v '^ *#' "$INST" | grep 'read -r -p' | grep -c -E 'access from other computers|\(y/N\) " yn_(api|ssh)' || true)
old=$(grep -v '^ *#' "$INST" | grep -c -E '\[off/local/open\]' || true)
row "Q ssh asked before the API; no (y/N) access question, no off/local/open prompt left" \
    "$([[ "$first" == "SAY: ssh access"* ]] && [ "$yn" = 0 ] && [ "$old" = 0 ] && echo 0 || echo 1)" "first=$first yn=$yn old=$old"
kq=$(grep -v '^ *#' "$INST" | grep 'read -r -p' | grep -c -i 'key' || true)
kv=$(grep -v '^ *#' "$INST" | grep -c 'ssh_key' || true)
row "K no question asks for an ssh key and no code line uses ssh_key (a key is added after the install)" "$([ "$kq" = 0 ] && [ "$kv" = 0 ] && echo 0 || echo 1)" "key questions=$kq ssh_key lines=$kv"

echo "test-install-access: $pass passed, $fail failed"
[ "$pass" -eq 0 ] && { echo "test-install-access: NOTHING RAN"; exit 2; }
[ "$fail" -eq 0 ]
