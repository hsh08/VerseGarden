#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
fixture=scripts/tests/liked-isolation
compiler=(xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)")
"${compiler[@]}" -emit-module -emit-library -static -module-name FirebaseAuth \
    scripts/tests/qt-isolation/FirebaseAuth.swift -o "$scratch/libFirebaseAuth.a" -emit-module-path "$scratch/FirebaseAuth.swiftmodule"
"${compiler[@]}" -I "$scratch" -L "$scratch" -lFirebaseAuth \
    VerseGarden/Models/{LocalBibleVerse,BibleVerse,LikedVerseRecord}.swift \
    VerseGarden/Services/{AccountSession,LikedVerseStore,LikedVerseSyncCoordinator}.swift \
    "$fixture/Regression.swift" -o "$scratch/regression"
suite="test.versegarden.liked.$(uuidgen)"
"$scratch/regression" "$suite" exercise
"$scratch/regression" "$suite" reopen
