<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/banner-dark.png">
    <img src="docs/screenshots/banner.png" alt="Lift Cycle: today's session, a workout in progress, progress charts and the nutrition diary">
  </picture>
</p>

<h1 align="center">Lift Cycle</h1>

<p align="center">
  Strength training and nutrition tracker for iPhone and Apple Watch.<br>
  Cyclical programs, offline-first workouts, progress charts and an AI-assisted food diary.
</p>

<p align="center">
  <img alt="Flutter" src="https://img.shields.io/badge/Flutter-3.38-02569B?logo=flutter&logoColor=white">
  <img alt="Dart" src="https://img.shields.io/badge/Dart-3-0175C2?logo=dart&logoColor=white">
  <img alt="Supabase" src="https://img.shields.io/badge/Supabase-Postgres%20%2B%20Edge%20Functions-3ECF8E?logo=supabase&logoColor=white">
  <img alt="iOS 14+" src="https://img.shields.io/badge/iOS-14%2B-000000?logo=apple&logoColor=white">
  <img alt="watchOS 10+" src="https://img.shields.io/badge/watchOS-10%2B-000000?logo=apple&logoColor=white">
  <img alt="Status: TestFlight beta" src="https://img.shields.io/badge/status-TestFlight%20beta-D4F28A">
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-blue"></a>
</p>

## Features

**Training**

- **Cyclical programs** made of session templates (Upper A, Lower B…). The home
  screen always shows the next session in the cycle, the week at a glance and
  your workout and meal streaks.
- **Workouts that never wait for signal.** A session lives on the phone, a draft
  is saved after every set, and finishing it sends everything in one idempotent
  transaction. Without a connection it waits in a queue and syncs later.
- **Previous marks under every set**, a progression hint when you reach the top
  of the rep range, and a rest timer with a notification.
- **History** as a calendar and **progress charts** per exercise: top set,
  estimated 1RM, tonnage, RPE trend and rep PRs, plus body weight from
  Apple Health.
- **kg or lb**, converted atomically on the server when you switch.

**Nutrition**

- Daily **diary** with calories and macros, reusable foods, and goals that take
  effect from a date.
- **Weekly menu** with recipes, a computed **shopping list**, and one-tap
  logging of a planned meal.
- **Barcode scanner** and food search backed by
  [Open Food Facts](https://world.openfoodfacts.org/).
- **Log by photo or by chat**: an AI reads a plate or a nutrition label, or
  turns "two eggs and toast" into diary entries. You always review before saving.
- **Diet creator**: a weekly chat that proposes menus and swaps, previews the
  changes and applies them only when you accept.
- **Calorie target** computed from Apple Health energy or, as a fallback,
  Mifflin–St Jeor, and adjusted weekly from your real intake and weight trend.

**Apple Watch**

- During a workout the watch shows the current exercise, set, previous mark,
  suggested weight and rest countdown. "Set done" with the Digital Crown fills
  in the set on the iPhone.

## Screenshots

<table>
  <tr>
    <td><img src="docs/screenshots/home.png" width="250" alt="Today: next session, week and streaks"></td>
    <td><img src="docs/screenshots/workout.png" width="250" alt="Workout in progress with previous marks and rest timer"></td>
    <td><img src="docs/screenshots/progress.png" width="250" alt="Progress chart for one exercise"></td>
  </tr>
  <tr>
    <td align="center">Today</td>
    <td align="center">Workout</td>
    <td align="center">Progress</td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/programs-dark.png" width="250" alt="Program with its sessions"></td>
    <td><img src="docs/screenshots/history-dark.png" width="250" alt="History calendar"></td>
    <td><img src="docs/screenshots/nutrition-dark.png" width="250" alt="Nutrition diary with today's menu"></td>
  </tr>
  <tr>
    <td align="center">Program</td>
    <td align="center">History</td>
    <td align="center">Food</td>
  </tr>
</table>

Screenshots are rendered from the real screens with demo data
(`test/screenshots_test.dart`); regenerate them with `make screenshots`.

## Tech stack

| Layer | Technology |
| --- | --- |
| App | Flutter, Provider, go_router, fl_chart |
| Backend | Supabase: Postgres with row-level security, SQL functions (RPC), Auth |
| Server logic | Supabase Edge Function in TypeScript (Deno) for food search and AI features |
| AI | Any OpenAI Responses-compatible endpoint: the OpenAI API, or a small self-hosted bridge |
| Apple Watch | SwiftUI watchOS app talking to the phone over WatchConnectivity |
| Health | HealthKit (weight, steps, basal and active energy) |
| CI/CD | GitHub Actions: tests, signed IPA and TestFlight upload |

## Project layout

```text
lib/
  screens/          one file per screen
  services/         ChangeNotifier services (workouts, programs, nutrition…)
  models/           plain data classes with JSON mapping
  supabase/         client config, base schema, policies and migrations
  widgets/          shared widgets
ios/LiftCycleWatch/ the Apple Watch app
supabase/functions/nutrition-assistant/
                    Edge Function: food search, photo and chat logging, diet chat
scripts/            database tests, TestFlight pipeline, watch target, AI bridge
test/               Flutter tests and SQL integrity suites
docs/               nutrition and release guides, screenshots
```

## Getting started

You need Flutter 3.38 (Dart 3.6+), a Supabase project and, for iOS, Xcode.

1. **Database.** Apply `lib/supabase/supabase_tables.sql`, then
   `lib/supabase/supabase_policies.sql`, then every file in
   `lib/supabase/migrations/` in filename order (Supabase SQL editor or your
   migration runner).
2. **Edge Function** (only for food search and AI features). Deploy
   `supabase/functions/nutrition-assistant` and set its secrets as described in
   [docs/nutrition.md](docs/nutrition.md).
3. **Run the app** against your project:

   ```sh
   make setup
   flutter run \
     --dart-define=SUPABASE_URL=https://<your-project>.supabase.co \
     --dart-define=SUPABASE_ANON_KEY=<your-anon-key>
   ```

   Without these defines the app uses the Lift Cycle project in
   `lib/supabase/supabase_config.dart`. The anon key is public by design;
   row-level security protects every table.

New accounts get a starter "Full Body" program so the app is usable from the
first launch.

## Testing

```sh
make check              # analyzer (no warnings allowed) + Flutter tests
scripts/test_database.sh
npx --yes deno test --allow-env supabase/functions/nutrition-assistant
python3 -m unittest discover -s scripts -p 'test_*.py'
python3 -m unittest discover -s scripts/nutrition_bridge
```

`scripts/test_database.sh` needs Docker. It starts a disposable Supabase
Postgres container, applies the schema and every migration, runs the SQL
integrity suites in `test/*.sql` (RLS across users, idempotent saves, unit
changes, account deletion…) and removes the container. It never connects to a
real project. To test an upgrade from an old schema, pass its SQL file as the
first argument. Edge Function and bridge tests mock their providers and never
spend API credit.

Tests do not replace a device. Before a release, check on an iPhone:

1. Register with email confirmation enabled; confirm the email and sign in.
2. Complete a multi-set workout, including retrying after a connection failure.
3. Try deleting its program, session or exercise: history must remain intact.
4. Toggle kg → lb → kg; check body weight, history, charts and previous-set hints.
5. Import Apple Health with lb selected and compare against the source weight.
6. Edit exercise settings, restart the app, and verify all fields persist.
7. Settings → Delete account with a throwaway account: the app returns to the
   login screen, the old password no longer works, and registering again with
   the same email starts from the starter program with no history.

## Data model notes

Workout history is also consumed by an external system through a daily sync,
so ids and units are a contract:

- Weights are stored in the unit the user chose. `change_weight_units` converts
  every set and body weight together with the preference, atomically, and a
  repeated request for the same unit never converts twice. Anything that leaves
  the device is normalized to kilograms; Apple Health imports are converted to
  the user's unit.
- Completing a workout saves every set and the completion flag in one
  transaction (`save_workout`). Retrying after a lost response is safe, and the
  server rejects another user's exercises and stale weight units.
- Programs, sessions and exercises with history cannot be deleted. Their
  foreign keys are deferred, so deleting the whole account still cascades.
- Profiles cannot change `email` or `use_kg` with a plain update: the email
  follows the auth account and units change only through `change_weight_units`.
  `delete_user` removes the caller's auth account and every table cascades from it.

Apply migrations in filename order and never re-run an older one on its own:
some functions are redefined by later migrations.

## Releasing

Releases go to TestFlight through a manual GitHub Actions workflow that tests,
builds, signs and uploads the IPA with the Apple Watch app embedded. See
[docs/testflight.md](docs/testflight.md).

Database migrations are applied separately and must reach production before
the build that needs them. In particular, apply
`20261213_120000_account_integrity.sql` before releasing a build with
"Delete account"; it is safe for current builds, so it can go first. Then
delete a throwaway account once in production to confirm that the function
owner may delete from `auth.users`.

## Documentation

- [docs/nutrition.md](docs/nutrition.md): nutrition features, the Edge
  Function, AI providers and the calorie target.
- [docs/testflight.md](docs/testflight.md): signing, secrets and releases.
- [CLAUDE.md](CLAUDE.md): conventions for automated coding agents working on
  this repo.

## License

[MIT](LICENSE) © 2026 Alberto del Viejo
