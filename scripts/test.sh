#!/bin/bash
# Avec les Command Line Tools seuls, SwiftPM ne trouve pas le plugin de Swift Testing : on le lui indique.
set -euo pipefail
cd "$(dirname "$0")/.."
flags=()
plugins="$(xcode-select -p)/usr/lib/swift/host/plugins/testing"
[ -d "$plugins" ] && flags=(-Xswiftc -plugin-path -Xswiftc "$plugins")
swift test ${flags[@]+"${flags[@]}"}
