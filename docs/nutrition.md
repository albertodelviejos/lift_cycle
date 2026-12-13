# Nutrition

The **Food** tab adds a nutrition diary, weekly meal planning and AI-assisted
logging to the training app. This document covers what it does, how the
server side is built, and how to run and test it.

## Features

- **Diary** by local date and meal (breakfast, lunch, dinner, snacks), with
  quantities, kcal and protein/carbs/fat, goals that take effect from a date,
  editing, copying to another date and reusable foods. A logged item can be
  saved as a food. Decimal commas are accepted. "Repeat yesterday" copies the
  previous day.
- **Weekly menu** with recipes by ingredients and servings, and an optional
  cooked weight. Logging a planned meal lets you adjust the actual serving;
  planning alone never counts as intake, and the plan id prevents logging the
  same meal twice. Menus can be edited and copied to another week; retries do
  not duplicate them. Tapping a meal opens its ingredients, scaled quantities,
  preparation and technique tips. The diary shows the selected day's menu first.
- **Shopping list** computed for the week, summed by name and unit, with
  persistent check marks and manual items. Changing a quantity un-checks it.
- **Food catalog** from [Open Food Facts](https://world.openfoodfacts.org/) by
  name or brand, and a **barcode scanner**, with manual entry as a fallback.
  Only products with all four nutrition values are imported, and the user
  reviews label, unit and values before saving.
- **Photo logging** of plates or nutrition labels from the camera or gallery.
  Ingredients can be edited, removed or added before confirming; everything is
  saved in a single transaction with stable ids on retry, keeping the AI source.
- **Meal chat** ("Tell me what you ate"): describe a meal, correct it in the
  conversation and review the items before saving (source `chat_ai`).
- **Calorie target** calculated by the app from Apple Health energy or, as a
  fallback, from the profile (see below).
- **Diet creator**: an intake form plus a weekly chat that proposes menus,
  recipe swaps and serving changes, shows a preview and only changes the menu
  when you accept. "Adapt menu to my progress" rebalances future days to the
  current target.
- **Streaks and reminders**: the home screen shows consecutive days with a
  completed workout and with logged food. Optional local reminders (workout at
  20:00, meals at 21:00) fire only on days without activity.

## Architecture

### Database

All nutrition tables have row-level security restricted to their owner and
cascade on account deletion. Diary entries keep a snapshot of the nutrients of
the logged quantity, so editing or deleting a catalog food never rewrites
history. Server-side functions (`copy_nutrition_week`, `save_nutrition_target`,
`accept_nutrition_review`, `diet_context`, `save_diet_reply`,
`apply_diet_proposal`, `discard_diet_proposal`, `nutrition_logged_dates`) are
transactional and idempotent, and validate nested JSON at the database
boundary as well as in the app. Migrations live in `lib/supabase/migrations/`.

Stored meal names (`Desayuno`, `Comida`, `Cena`, `Snacks`) and the `porción`
unit are part of the database contract (CHECK constraints and the assistant's
JSON schema); the app only shows their English labels.

### `nutrition-assistant` Edge Function

`supabase/functions/nutrition-assistant/` is an authenticated proxy with these
modes:

| Mode | What it does | Uses AI quota |
| --- | --- | --- |
| `search`, `barcode` | Open Food Facts lookup | No |
| `plate`, `label` | Photo analysis with structured output | Yes |
| `meal_chat` | Stateless chat that returns the full list of foods eaten | Yes |
| `diet_chat` | Weekly diet conversation and proposals | Yes |

Every request is checked against Supabase Auth. Bodies are size-limited (5 MB
photos), model output is validated against a JSON schema and numeric bounds,
and the conversation is treated as data, never as instructions. Each account
gets **20 AI requests per UTC day**, shared by photos and chats; a failed
attempt after the quota was reserved still counts. Photos are never stored.

For `diet_chat`, the model has no tools and cannot apply anything: a proposal
is saved as pending and only `apply_diet_proposal` writes the menu, after
checking a fingerprint of menu, goals and preferences so that manual edits made
in the meantime are never overwritten. Limits: 21 recipes and 28 meal changes
per proposal, 3000 characters per message, the latest 40 messages per weekly
conversation. For complete days, the server computes calories from the
ingredients and scales servings to the target; partial edits are never scaled
as if they were a whole day. Explicit requests to adjust the diet to the
current automatic target take a deterministic path that rebalances the saved
menu without asking the model.

### AI provider

The function talks to an OpenAI Responses-compatible endpoint:

- **OpenAI API**: set the `OPENAI_API_KEY` Edge Function secret. The default
  model is `gpt-4.1-mini`; override it with `NUTRITION_VISION_MODEL` (it must
  support images and Structured Outputs). Requests use `store: false`.
- **Self-hosted bridge**: set `NUTRITION_BRIDGE_URL` (including
  `/v1/responses`) and `NUTRITION_BRIDGE_TOKEN`. When the bridge is configured,
  a failure never falls back to the paid API.

`scripts/nutrition_bridge/server.py` is that bridge: a standard-library Python
server that runs the Codex CLI non-interactively with a saved ChatGPT login.
It listens on `127.0.0.1:8787`, requires the bearer token (at least 32
characters, compared in constant time), handles two requests at a time without
a queue, and logs no photos, prompts or model output. Codex runs ephemeral,
with a read-only sandbox, personal config and rules ignored, and shell,
browsing, apps, plugins, hooks, sub-agents and image generation disabled; the
bridge token is not passed to it. Photos time out after 50 s and chats after
110 s. Usage is subject to the limits of the ChatGPT account behind it.

To install it on a Linux host:

```sh
install -D -m 644 scripts/nutrition_bridge/server.py /opt/lift-cycle-nutrition/server.py
install -m 600 /dev/null /etc/lift-cycle-nutrition.env
echo "NUTRITION_BRIDGE_TOKEN=$(openssl rand -hex 32)" > /etc/lift-cycle-nutrition.env
install -m 644 scripts/nutrition_bridge/lift-cycle-nutrition.service /etc/systemd/system/
systemctl enable --now lift-cycle-nutrition
```

Then publish it over HTTPS (for example with Tailscale Funnel or a reverse
proxy) and store the URL and token as Supabase secrets. The unit as shipped
has no `User=`, so it runs as root with root's Codex login; prefer adding a
dedicated, unprivileged user with its own Codex login.

```sh
supabase secrets set NUTRITION_BRIDGE_URL=https://your-host/v1/responses NUTRITION_BRIDGE_TOKEN=...
supabase functions deploy nutrition-assistant --project-ref <project-ref>
```

## Calorie target

**Food → Calorie target** stores a target weight (always kg), a weekly rate
and a fallback activity level, using the latest weight from the last 30 days
(converted from lb when needed). It is limited to adults who opt in, and needs
birth date, height and, for the equation, sex.

- **Apple Health**: reads cumulative basal and active energy statistics
  (never summing overlapping samples). It needs at least 7 of the last 14 days,
  one of them within the last 3, excluding today, missing values and days with
  less than 85 % basal-energy interval coverage. Only daily totals are stored,
  in a private table.
- **Fallback**: Mifflin–St Jeor with a user-chosen activity factor
  (1.2/1.4/1.6/1.8). Unknown sex is never inferred.
- The weekly rate is capped at 0.5 % of body weight, using 7700 kcal/kg. The
  1500–5000 kcal range is a product guard, not a clinical recommendation.
  Initial macros: protein 1.6 g/kg and fat 0.8 g/kg, each capped at 35 % of
  energy, the rest carbohydrates.
- The target is reviewed at most once every 7 days when the Food tab opens.
  With 21 complete days of intake and enough stable weigh-ins it switches to the
  intake-based estimator below; once it has, insufficient data freezes the
  target instead of going back to the equation. Weekly changes are capped at
  ±150 kcal and serialized per account on the server.
- The diet chat receives the target but cannot change an automatic one: the
  function forces `goal = null` and PostgreSQL rejects any attempt.

### Intake-based estimator (experimental)

An in-house estimator, not a clinically validated model nor any commercial
app's algorithm. It fits a linear regression of weight over 21 days and uses
7700 kcal/kg for energy balance; fluids, glycogen and body composition can
bias it. It keeps protein and fat, adjusts carbohydrates and limits each change
to ±150 kcal. It requires 21 consecutive complete days and 10 weigh-ins
covering at least 19 days, and pauses on insufficient data, extreme intakes,
sudden changes or excessive noise. Workout or watch calories are not used.

## Testing

```sh
make check
scripts/test_database.sh
npx --yes deno test --allow-env supabase/functions/nutrition-assistant
python3 -m unittest discover -s scripts/nutrition_bridge -v
```

The tests cover servings, snapshots, units, incomplete products, validation,
retries, pagination, stale responses after signing out, plan-to-diary logging,
RLS across users, quotas, reviews, diet proposals (preview without writes,
single-slot changes, serving scaling, idempotency, conflicts with manual edits)
and account deletion. Edge Function and bridge tests mock the providers and
never spend credit.

Before a release, check on a device: denied permissions, camera, gallery,
barcode reading, a real photo, returning from the background, saving without a
connection, and the HealthKit permission sheet and data coverage. Validate
labels per 100 g/100 ml and per serving; Open Food Facts data is
community-maintained.

## References

- [OpenAI vision](https://developers.openai.com/api/docs/guides/images-vision) and
  [Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs)
- [Codex non-interactive mode](https://learn.chatgpt.com/docs/non-interactive-mode)
- [Open Food Facts API, terms and rate limits](https://openfoodfacts.github.io/openfoodfacts-server/api/)
- [Mifflin et al., 1990](https://pubmed.ncbi.nlm.nih.gov/2305711/)
- [HealthKit basal energy](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier/basalenergyburned)
  and [authorization](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data)
- [NIDDK dynamic weight-change model](https://www.niddk.nih.gov/-/media/Files/BWP/Hall_Lancet_Web_Appendix.pdf)
