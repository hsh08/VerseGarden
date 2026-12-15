#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
for mode in qa standard; do
  flags=(-D QA_CONFIGURATION_TEST)
  if [[ "$mode" == qa ]]; then flags+=(-D LOCAL_QA -D DEBUG); fi
  xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" "${flags[@]}" \
    VerseGarden/Services/LocalQAConfiguration.swift scripts/tests/LocalQAConfigurationRegression.swift -o "$scratch/regression"
  "$scratch/regression" "$mode"
done
