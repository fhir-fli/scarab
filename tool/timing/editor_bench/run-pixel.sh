#!/bin/bash
# Runs the editor bench once on the Pixel 7 in profile mode; LABEL is $1, extra flags $2.
S=/home/grey/.cache/claude-tmp/claude-1000/s/365596587312/scratchpad
D=$S/richtext/edbench; mkdir -p $D/out/$1
cd $D; export TMPDIR=$S/ftmp
flutter drive --profile -d 29081FDH2000E6 \
  --driver=test_driver/integration_test.dart --target=integration_test/bench_test.dart \
  $2 > $D/out/$1/run.log 2>&1
echo "rc=$?" >> $D/out/$1/run.log
grep -a -o -P 'ROW\t.*' $D/out/$1/run.log | cut -f2- > $D/out/$1/results.tsv
