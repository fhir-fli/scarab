#!/bin/bash
# One Patients-screen scale run on the Pixel 7, profile build; LABEL is $1, extra flags $2.
cd "$(dirname "$0")/../.."
# The log goes to build/timing (git-ignored); the steps are its STEP lines.
S=${S:-$PWD/build/timing}; mkdir -p "$S"
flutter drive --profile -d 29081FDH2000E6 \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/patient_list_scale_test.dart $2 > $S/$1.log 2>&1
echo "rc=$?" >> $S/$1.log
