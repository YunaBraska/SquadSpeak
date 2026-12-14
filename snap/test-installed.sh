#!/bin/sh
set -eu

version=$1
snap run squadspeak --version | grep -Fx "SquadSpeak $version"
profile="$HOME/snap/squadspeak/current"
shot="$profile/snap-smoke-$QT_QPA_PLATFORM.png"
snap run squadspeak --smoke-test --screenshot "$shot"
test -s "$shot"
