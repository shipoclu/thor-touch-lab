#!/bin/bash
# SPDX-License-Identifier: BSD-2-Clause-Patent
set -euo pipefail
dir=$(cd "$(dirname "$0")" && pwd)
out=${1:?usage: build.sh NEW_APPLICATION_PATH}
[[ $# == 1 && $out == *.app && ! -e $out ]] || { echo "Choose an unused .app destination" >&2; exit 2; }
parent=$(dirname "$out")
mkdir -p "$parent"
staging=$(mktemp -d "$parent/.thor-touch-lab.XXXXXX")
trap 'rm -rf "$staging"' EXIT
bundle="$staging/Thor Touch Lab.app"
mkdir -p "$bundle/Contents/MacOS"
cp "$dir/Info.plist" "$bundle/Contents/"
compiler=(xcrun clang -Wall -Wextra -Werror -fobjc-arc -O2 -mmacosx-version-min=13.0)
"${compiler[@]}" -framework Foundation -I "$dir" \
    "$dir/TouchState.m" "$dir/tests/thor-touch-lab-test.m" -o "$staging/self-test"
"$staging/self-test"
xcrun clang -Wall -Wextra -Werror -O2 -I "$dir" \
    "$dir/TouchReport.c" "$dir/tests/thor-touch-report-test.c" -o "$staging/report-test"
"$staging/report-test"
"${compiler[@]}" -arch arm64 -framework AppKit -framework CoreGraphics -framework IOKit \
    "$dir/TouchReport.c" "$dir/TouchState.m" "$dir/ThorTouchLab.m" -o "$bundle/Contents/MacOS/ThorTouchLab"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict "$bundle"
mv -n "$bundle" "$out"
[[ ! -e $bundle ]] || { echo "Destination already exists: $out" >&2; exit 2; }
