#!/bin/bash
# SERIAL=<phone> run_vault_ops_alternating.sh BEFORE_TREE AFTER_TREE OUTDIR [ROUNDS]
#
# Runs run_vault_ops_phone.sh from two checkouts in turn, before then
# after, ROUNDS times (default 3), so drift in the phone's state falls on
# both builds alike. Each tree must hold integration_test/vault_ops_test.dart
# and this folder's run_vault_ops_phone.sh. If a tree carries
# tool/timing/vault_split_timers.patch applied, its VAULT_SPLIT lines (one
# per write: keyguard, pair lookup, lock key check, sign-in key lookup,
# cipher start, cipher finish, file write, in ms) go to <run>/split.tsv.
# Writes OUTDIR/runs.tsv: run, build, exit, TOO_MANY lines, split lines.
# Stops if the phone's own Scarab install time changes.
set -u
B=$1; A=$2; OUT=$3; N=${4:-3}
mkdir -p "$OUT"; R=$OUT/runs.tsv; : > "$R"
n=0
for _ in $(seq 1 "$N"); do for b in before after; do
  n=$((n+1)); T=$B; [ $b = after ] && T=$A
  D=$OUT/${n}_$b
  ( cd "$T" && exec tool/device_tests/run_vault_ops_phone.sh "$D" ) > "$D.out" 2>&1; rc=$?
  sed -n 's/^.*I\/VAULT_SPLIT *( *[0-9]*): //p' "$D/logcat.txt" > "$D/split.tsv"
  printf '%s\t%s\t%s\t%s\t%s\n' $n $b $rc "$(wc -l < "$D/too_many.txt")" "$(wc -l < "$D/split.tsv")" >> "$R"
  grep -q "keep.*CHANGED" "$D/steps.tsv" && { echo "install changed, stopping" >> "$R"; exit 1; }
done; done
echo done >> "$R"
