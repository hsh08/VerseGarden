#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    VerseGarden/Models/{BibleVerse,LocalBibleVerse,LikedVerseRecord,GardenActivity,QTModels,WritingRecord,PrayerWritingRecord,UserProfile}.swift \
    VerseGarden/Services/{BibleDataService,BibleSearchIndex,GardenActivityTimelineBuilder,HabitActivityAggregator,GardenAchievement,GardenShareContent}.swift \
    scripts/tests/GardenShareRegression.swift -o "$scratch/regression"
"$scratch/regression"
