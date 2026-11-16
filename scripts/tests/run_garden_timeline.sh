#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    VerseGarden/Models/{BibleVerse,LocalBibleVerse,GardenActivity,QTModels,WritingRecord,PrayerWritingRecord}.swift \
    VerseGarden/Services/{BibleDataService,BibleSearchIndex,LikedVerseStore,GardenActivityTimelineBuilder,HabitActivityAggregator}.swift \
    scripts/tests/GardenTimelineRegression.swift -o "$scratch/regression"
"$scratch/regression"
