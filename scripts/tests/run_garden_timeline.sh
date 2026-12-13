#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    VerseGarden/Models/{BibleVerse,LocalBibleVerse,LikedVerseRecord,GardenActivity,QTModels,WritingRecord,PrayerWritingRecord}.swift \
    VerseGarden/Services/{BibleDataService,BibleSearchIndex,GardenActivityTimelineBuilder,GardenActivityStore,GardenAchievement,HabitActivityAggregator}.swift \
    scripts/tests/GardenTimelineRegression.swift -o "$scratch/regression"
"$scratch/regression"
