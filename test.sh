#!/bin/bash
set -eu
cd "$(dirname "$0")"
dev="$(xcode-select -p)"
if [ -d "$dev/usr/lib/swift/host/plugins/testing" ]; then
  swift test -Xswiftc -plugin-path -Xswiftc "$dev/usr/lib/swift/host/plugins/testing" "$@"
else
  swift test "$@"
fi
