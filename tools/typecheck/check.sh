#!/bin/bash
# Type-checks the app's Swift code on a computer without Xcode (Linux included), against
# stand-ins for Apple's frameworks in stubs/. It catches typos and wrong types, not wrong
# guesses about Apple's real API: the stand-ins only describe what the app uses. A real build
# (Xcode, or the GitHub workflow) has the final say.
#
# Needs a Swift 6 toolchain on PATH (nix develop has one).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
S="$here/stubs"; M="${TMPDIR:-/tmp}/filebridge-typecheck"
mkdir -p "$M"
F="-swift-version 5 -I $M -parse-as-library -suppress-warnings"
if [ ! -f "$M/SwiftUI.swiftmodule" ] || [ "${1:-}" = fresh ]; then
    for m in UIKit System os UniformTypeIdentifiers LocalAuthentication Security Network AuthenticationServices SwiftTerm SafariServices AppleArchive QuickLook SwiptermKit CryptoKit; do
        swiftc $F -emit-module -module-name $m -emit-module-path "$M/$m.swiftmodule" "$S/$m.swift"
    done
    swiftc $F -emit-module -module-name SwiftUI -emit-module-path "$M/SwiftUI.swiftmodule" "$S/SwiftUI.swift" "$S/SwiftUIExtra.swift"
    swiftc $F -emit-module -module-name SwiptermKernel -emit-module-path "$M/SwiptermKernel.swiftmodule" "$S/SwiptermKernel.swift"
fi
# Swipe.swift needs Objective-C, so its outline stands in for it.
swiftc -swift-version 5 -I "$M" -I "$repo/Core/Sources/CSQLite" -parse-as-library -typecheck -module-name FileBridge \
    "$S/Shim.swift" "$S/SwipeOutline.swift" \
    $(ls "$repo"/App/*.swift | grep -v Swipe.swift) "$repo"/App/Linux/*.swift "$repo"/Core/Sources/FileBridgeCore/*.swift
echo "Type-check passed."
