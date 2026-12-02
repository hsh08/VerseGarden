#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
fixture=scripts/tests/qt-isolation
compiler=(xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)")
"${compiler[@]}" -emit-module -emit-library -static -module-name FirebaseAuth \
    "$fixture/FirebaseAuth.swift" -o "$scratch/libFirebaseAuth.a" -emit-module-path "$scratch/FirebaseAuth.swiftmodule"
"${compiler[@]}" -I "$scratch" -L "$scratch" -lFirebaseAuth \
    VerseGarden/Models/{LocalBibleVerse,QTModels}.swift \
    VerseGarden/Services/{AccountSession,QTStore,QTRecordSyncCoordinator}.swift \
    "$fixture/Regression.swift" -o "$scratch/regression"
suite="test.versegarden.qt.$(uuidgen)"
"$scratch/regression" "$suite" exercise
"$scratch/regression" "$suite" reopen
