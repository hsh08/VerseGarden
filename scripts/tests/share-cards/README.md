# Share card technical checks

`../run_garden_share.sh` compiles the real aggregate/privacy code for a headless check.
It tests counts, Bloom eligibility, Monday weeks, future periods, Garden cell counts,
long streaks, profile ownership, nickname normalization and private-data omission.

`prepare_render.py` copies the application to a fresh directory outside the checkout.
Pass a **local demo project** GoogleService-Info.plist via `--demo-config`; production
configuration is refused. The copy has its own bundle ID, App Group, display name
and no app URL schemes. It never authenticates or inserts records.

Build this disposable project with the usual Simulator SDK/signing options, install
it on a dedicated test Simulator, then launch `local.VerseGarden.ShareRenderQA` with
`VG_ACCOUNT_DELETION_EMULATOR=1`. Read Documents/garden-share-render-results.json
from that app's data container. The app renders in memory; it does not capture the
screen or save image fixtures. Do not copy generated projects, results, configuration
or credentials into Git.

The renderer checks both resolutions, native SwiftUI content height, all templates,
visibility and missing-public-handle pixel equivalence, long Korean names, large
streak values, a six-row month and refusal to render Bloom for incomplete days.
These are technical checks; typography/design approval and actual share/save UI
flows belong to the developer's manual QA.
