#!/bin/bash
# Runs the tests. With Xcode this is just `swift test`; with only the Command Line Tools, Swift has to be told where its testing library is.
set -euo pipefail
cd "$(dirname "$0")/.."
tools="$(xcode-select -p)"
flags=()
if [[ -d "$tools/Library/Developer/Frameworks/Testing.framework" ]]; then
    for dir in "$tools/Library/Developer/Frameworks" "$tools/Library/Developer/usr/lib"; do flags+=(-Xlinker -rpath -Xlinker "$dir"); done
    # Incremental builds can lose track of the macro plugin, so name it.
    flags+=(-Xswiftc -plugin-path -Xswiftc "$tools/usr/lib/swift/host/plugins/testing")
fi
# Cats walk many thousands of steps in these tests, which takes ages in code that is not optimized. Its own folder keeps other builds from starting over.
swift test --scratch-path .build/tests -Xswiftc -O ${flags[@]+"${flags[@]}"} "$@"
