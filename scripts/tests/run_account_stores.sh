#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
compiler=(xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)")
"${compiler[@]}" -emit-module -emit-library -static -module-name FirebaseAuth \
    scripts/tests/qt-isolation/FirebaseAuth.swift -o "$scratch/libFirebaseAuth.a" -emit-module-path "$scratch/FirebaseAuth.swiftmodule"
compiler+=(-I "$scratch" -L "$scratch" -lFirebaseAuth)
"${compiler[@]}" VerseGarden/Models/{CommunityModels,UserProfile}.swift \
    VerseGarden/Services/{AccountSession,CommunityStore,TodayQuietTimeContentStore,DailyQuietTimeDateKeyProvider,WritingPlanSelectionStore}.swift \
    VerseGarden/ViewModels/UserProfileStore.swift scripts/tests/account-isolation/SharedStoreRegression.swift -o "$scratch/shared"
"$scratch/shared"
"${compiler[@]}" VerseGarden/Models/{WritingRecord,GardenActivity}.swift \
    VerseGarden/Services/{AccountSession,WritingRecordSyncCoordinator,GardenActivityStore}.swift \
    scripts/tests/account-isolation/WritingOwnerRegression.swift -o "$scratch/writing"
"$scratch/writing"
"${compiler[@]}" VerseGarden/Models/{ScriptureWritingPlan,PlanDayAssignment}.swift \
    VerseGarden/Services/AccountSession.swift VerseGarden/Services/WritingPlanSyncCoordinator.swift \
    scripts/tests/account-isolation/PlanCallbackRegression.swift -o "$scratch/plan-callback"
"$scratch/plan-callback"
"${compiler[@]}" VerseGarden/Models/{PrayerTemplate,PrayerWritingRecord,PrayerTopic,PrayerDraft,LocalBibleVerse}.swift \
    scripts/tests/account-isolation/PrayerStoreRegression.swift -o "$scratch/prayer"
"$scratch/prayer"
