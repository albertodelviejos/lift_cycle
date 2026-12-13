# lift_cycle

Flutter app for logging strength training and nutrition. It is distributed
through TestFlight (not yet on the App Store) and since 1.8.0 includes an Apple
Watch app (target `LiftCycleWatch`, generated with
`scripts/add_watch_target.rb`). Workout history is mirrored to NewAsana by a
daily sync, so the ids and units produced here are consumed by another system.

Weights are stored in the unit the user chose; anything that leaves the device
is normalized to kilograms.

## Autonomous agent protocol

When you run headless on a task, nobody is on the other side to answer in real
time. Rules:

1. Work on the current branch. Make small, frequent commits.
2. Before finishing, run `make check`. If it fails, fix it or report `failed`.
3. **Always** write `.agent-result.json` at the repository root before exiting,
   also when you fail or get blocked. A run without that file is a lost run.
4. Before writing `.agent-result.json`, commit everything you have, even if it
   is incomplete.
5. If you need a product decision or information that is not in the repo, do
   not make it up: report `needs_input` with a concrete, closed question, and
   exit.
6. Never merge into the default branch. Never force-push. Never touch files
   outside the task's `file_scope`.
7. Do not add new dependencies without declaring them in the `summary`.

### Format your code, not the repository

`dart format .` would rewrite most files: this repo has never been through the
formatter. Doing it inside your task would turn a ten-line change into an
unreadable diff nobody can review. Careful: `make format` formats the *whole*
files you touched, not only your lines. If you touch a large unformatted file,
do not use it: check `git diff --stat` before committing.

If you think the whole repo should be formatted, say so in `notes`. It is a
task of its own, best done on its own.

### `make check`

Runs the analyzer with no warnings allowed (main has had zero since
2026-09-25) and every test in `test/`. If your change can be tested, add a test
there. Database tests (`scripts/test_database.sh`) need Docker and run
separately.

Tests do not cover the app on a real iPhone, so the `summary` still matters:
write what to open in the app and what should happen.

### No builds, no store uploads

Building for iOS or Android needs signing and credentials the worker does not
have, and publishing goes through a review that takes days. Write the code;
releases are started by hand from the release machine.

### The .agent-result.json file

```json
{
  "status": "to_test",
  "summary": "What you did, how, and what to open in the app to see it. Markdown.",
  "branch": "task/1a2b-whatever",
  "files_changed": ["lib/..."],
  "checks_passed": true,
  "notes": "debt, risks, new dependencies"
}
```

`status` is `to_test`, `needs_input` or `failed`. With `needs_input` the
`question` field is required and `summary` is not; with the other two, the
other way round. A missing file, or one that does not validate, counts as a
failed run.
