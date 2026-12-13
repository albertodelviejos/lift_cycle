# Lift Cycle

Flutter app for strength training, backed by Supabase. State uses Provider;
navigation uses GoRouter. Historical data is also consumed by NewAsana.

## Local checks

```sh
make setup
make check
scripts/test_database.sh
```

`make check` runs the analyzer and Flutter tests. Existing analyzer warnings are
not fatal. The database check requires Docker, creates an isolated PostgreSQL
container, tests migrations and RLS with multiple users, and removes the container.
It never connects to the application's Supabase project. To test upgrading an old
schema, pass its SQL file as the first argument.

## Database setup and release order

For a new database, apply `lib/supabase/supabase_tables.sql`, then
`lib/supabase/supabase_policies.sql`, then all files in
`lib/supabase/migrations/` in filename order. Existing databases only need pending
migrations. Use the Supabase SQL editor or the project's database migration runner.

Apply `20260923_120000_data_integrity.sql` **before releasing this app version**.
It adds missing exercise/program/metric columns, tightens profile policies,
creates profiles when email accounts are registered, and installs the two RPCs
used by the app. No production migration is applied by local checks.

- Completing a workout saves all series and the completion flag in one transaction.
  A retry after a lost response is safe; it also handles partial saves from older
  versions. The server rejects another user's exercises and stale weight units.
- Programs, session templates and exercises with workout history cannot be deleted.
  Their foreign keys are deferred so deleting the whole account still cascades.
- Weights remain stored in the user's chosen unit, preserving the NewAsana
  integration contract. `change_weight_units` converts series and body weights
  together with the preference, atomically. Repeated requests for the same unit
  do not convert twice. Apple Health imports kg into the selected storage unit.
- Missing columns now cause visible save failures instead of discarding fields.
  Explicit null updates clear optional fields.

Previously mixed-unit records have no per-record unit metadata: the migration
cannot infer or repair their original unit. Likewise, previously deleted history
requires a backup. Verify the existing production data before any manual repair.

Apply `20261213_120000_account_integrity.sql` **before releasing the version with
"Delete account"** (it is safe for current builds, so it can go first):

- API clients can no longer change `users.email` or `users.use_kg` with a plain
  update. The email follows the account email (the migration realigns any copy
  that differs) and is no longer `UNIQUE` there, so a profile can no longer block
  someone else's sign-up. Units change only through `change_weight_units`.
- `delete_user` deletes the caller's auth account; every table cascades from it.
  It runs as the function owner and deletes from `auth.users`: after applying it,
  delete a throwaway account once in production to confirm that owner may do so.
  NewAsana keeps its own mirror of the deleted history.
- Apply migrations in filename order and never re-run an older one on its own:
  `change_weight_units` is redefined here, and re-running
  `20260923_120000_data_integrity.sql` alone would make unit changes fail until
  this one is reapplied.

## Manual device checks

1. Register with email confirmation enabled; confirm the email and sign in.
2. Complete a multi-series workout, including retrying after a connection failure.
3. Try deleting its program, session or exercise: history must remain intact.
4. Toggle kg → lb → kg; check body weight, history, charts and previous-set hints.
5. Import Apple Health with lb selected and compare against the source weight.
6. Edit exercise settings, restart the app, and verify all fields persist.
7. Settings → Delete account with a throwaway account: the app returns to the
   login screen, the old password no longer works, and registering again with
   the same email starts from the starter program with no history.

Apple Health and native iOS/Android behavior require a device; local Dart and SQL
checks do not replace those checks. Build/signing/store publication run separately.

## TestFlight

El pipeline manual de GitHub Actions genera un IPA firmado y puede subirlo a
App Store Connect. Configuración de secretos, ejecución y requisitos:
[docs/testflight.md](docs/testflight.md).

## Alimentación

Diario de kcal/macros, alimentos, recetas, menú semanal, lista de compra,
escáner de códigos/fotos y revisión nutricional experimental. Las migraciones y
la función de servidor se desplegaron el 23/09/2026. El análisis de fotos está activo mediante la sesión OAuth de Codex en
`openhands`.
Configuración, límites y verificación: [docs/nutrition.md](docs/nutrition.md).

App de Apple Watch (25/09/2026): durante el entreno muestra ejercicio, serie,
marca anterior, sugerencia de peso y el descanso; «Serie hecha» con la corona
rellena la serie en el iPhone (WatchConnectivity). Detalles de firma en
[docs/testflight.md](docs/testflight.md).

Entrenos sin cobertura (25/09/2026): la sesión se crea en el móvil, se guarda
un borrador tras cada serie y al terminar se envía con `save_workout`; sin red
queda en cola y se sube al volver a abrir la app. Temporizador de descanso con
notificación, sugerencia de peso al llegar al tope de repeticiones y programa
inicial «Full Body (starter)» para cuentas nuevas (`seed_starter_training`).
En el diario: «Repetir del día anterior» y corregir una foto hablando con la IA.

Chat para registrar comidas («Contar lo que he comido» en el diario): se describe
lo que se ha comido, se corrige en la conversación y se revisa antes de guardar
(origen `chat_ai`). Comparte el límite diario de IA con fotos y dieta. Migración y
función desplegadas el 25/09/2026.

Creador de dieta con formulario inicial y chat: propone menús y cambios de platos
o raciones, muestra una vista previa y actualiza menú, recetas y compra al aceptar.
Mantiene el diario y detecta conflictos con ediciones manuales. El inicio muestra
rachas de entreno y comidas; se pueden activar recordatorios locales para las 20:00
y las 21:00.
