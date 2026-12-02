#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cp VerseGarden/Data/bible_krv_full.json "$scratch/"
xcrun --sdk macosx swiftc -sdk "$(xcrun --sdk macosx --show-sdk-path)" \
    VerseGarden/Models/{ScriptureWritingPlan,PlanDayAssignment,LocalBibleVerse,WritingRecord}.swift \
    VerseGarden/Services/{BibleDataService,BibleSearchIndex,ScriptureWritingPlanBuilder,ScriptureWritingPlanService,PlanAssignmentStateEvaluator}.swift \
    scripts/tests/WritingPlanRegression.swift -o "$scratch/regression"
"$scratch/regression"
