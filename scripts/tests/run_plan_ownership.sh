#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    VerseGarden/Models/{ScriptureWritingPlan,PlanDayAssignment,LocalBibleVerse,WritingRecord}.swift \
    VerseGarden/Services/{BibleDataService,BibleSearchIndex,ScriptureWritingPlanBuilder,ScriptureWritingPlanService,PlanAssignmentStateEvaluator}.swift \
    scripts/tests/account-isolation/PlanOwnershipRegression.swift -o "$scratch/regression"
"$scratch/regression"
