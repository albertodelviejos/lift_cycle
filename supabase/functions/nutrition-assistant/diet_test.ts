import { dietChat, normalizeDiet, validateDiet, validateAdaptation } from "./diet.ts";
function assert(ok: unknown, message: string) {
  if (!ok) throw new Error(message);
}
const sample = {
  reply: "Cambio",
  recipes: [{
    name: "Arroz",
    instructions: "Cocer",
    ingredients: [{
      name: "Arroz",
      unit: "g",
      quantity: 100,
      calories: 360,
      protein: 7,
      carbs: 80,
      fat: 1,
    }],
  }],
  changes: [{ date: "2026-09-21", meal: "Cena", recipe: 0, servings: 1 }],
  goal: null,
};
Deno.test("reject invalid diet boundaries and references", () => {
  validateDiet(sample, "2026-09-21");
  for (
    const changes of [
      [{ ...sample.changes[0], date: "2026-09-28" }],
      [{ ...sample.changes[0], recipe: 9 }],
      [sample.changes[0], sample.changes[0]],
      [{ ...sample.changes[0], servings: NaN }],
    ]
  ) {
    let rejected = false;
    try {
      validateDiet({ ...sample, changes }, "2026-09-21");
    } catch {
      rejected = true;
    }
    assert(rejected, "invalid change accepted");
  }
});
Deno.test("diet context and proposal saved, never apply from model; retry reuses reply", async () => {
  Deno.env.set("NUTRITION_BRIDGE_URL", "https://bridge.test");
  Deno.env.set("NUTRITION_BRIDGE_TOKEN", "private");
  const original = globalThis.fetch;
  let lastRequest: string | null = null;
  let calls = 0;
  let saved = false;
  const requestId = "b0000000-0000-0000-0000-000000000001";
  globalThis.fetch =
    (async (input: string | URL | Request, init?: RequestInit) => {
      const url = String(input);
      if (url.endsWith("diet_context")) {
        return Response.json({
          thread: {
            revision: 0,
            last_request: lastRequest,
            messages: [],
            proposal: null,
          },
          snapshot: {
            preferences: { allergies: "frutos secos" },
            goals: [],
            plans: [],
          },
          fingerprint: "snapshot",
        });
      }
      if (url.endsWith("reserve_nutrition_scan")) return Response.json(null);
      if (url === "https://bridge.test") {
        calls++;
        const body = JSON.parse(init!.body as string);
        const context = JSON.parse(body.input[0].content[0].text);
        assert(
          context.preferences.allergies === "frutos secos",
          "profile lost",
        );
        assert(
          new Headers(init?.headers).get("Authorization") === "Bearer private",
          "wrong bridge auth",
        );
        return Response.json({
          status: "completed",
          output: [{
            content: [{ type: "output_text", text: JSON.stringify(sample) }],
          }],
        });
      }
      if (url.endsWith("save_diet_reply")) {
        saved = true;
        lastRequest = requestId;
        return Response.json({ saved: true });
      }
      throw new Error("Unexpected operation (must not apply the diet)");
    }) as typeof fetch;
  try {
    const body = {
      week: "2026-09-21",
      revision: 0,
      request_id: requestId,
      message: "Cambia mi cena",
    };
    assert(
      (await dietChat(body, "Bearer user", "http://test", "anon")).status ===
        200,
      "reply failed",
    );
    assert(saved, "proposal not persisted");
    assert(
      (await dietChat(body, "Bearer user", "http://test", "anon")).status ===
          200 && calls === 1,
      "retry reran model",
    );
    assert(
      (await dietChat(
        { ...body, week: "2026-09-22" },
        "Bearer user",
        "http://test",
        "anon",
      )).status === 400,
      "invalid week accepted",
    );
  } finally {
    globalThis.fetch = original;
    Deno.env.delete("NUTRITION_BRIDGE_URL");
    Deno.env.delete("NUTRITION_BRIDGE_TOKEN");
  }
});

Deno.test("full days are scaled to target; single-meal adjustments are not", () => {
  const p = structuredClone(sample) as any;
  p.complete_days = ["2026-09-21"];
  p.changes = ["Desayuno", "Comida", "Cena"].map((meal) => ({
    date: "2026-09-21",
    meal,
    recipe: 0,
    servings: 1,
  }));
  const corrected = normalizeDiet(p, {
    preferences: { calories: "2200" },
    plans: [],
  }, null);
  const kcal = corrected.changes.reduce(
    (n: number, c: any) => n + 360 * c.servings,
    0,
  );
  assert(Math.abs(kcal - 2200) < 2, "daily target not reached");
  assert(
    corrected.goal.calories === 2200,
    "initial explicit target not proposed",
  );
  const partial = structuredClone(sample) as any;
  partial.complete_days = [];
  normalizeDiet(partial, { preferences: { calories: "2200" }, plans: [] }, {
    calories: 2200,
  });
  assert(
    partial.changes[0].servings === 1 && partial.goal === null,
    "partial edit rescaled",
  );
  let rejected = false;
  try {
    normalizeDiet({ ...sample, complete_days: ["2026-09-21"] }, {
      preferences: { calories: "2200" },
      plans: [],
    }, null);
  } catch {
    rejected = true;
  }
  assert(rejected, "single meal marked full day must fail closed");
});

Deno.test("automatic calorie target cannot be overridden by the model", () => {
  const proposal = {
    ...structuredClone(sample),
    complete_days: ["2026-09-21"],
    changes: [
      { ...sample.changes[0], meal: "Comida", servings: 3 },
      { ...sample.changes[0], meal: "Cena", servings: 3 },
    ],
    goal: { calories: 3000, protein: 150, carbs: 400, fat: 80 },
  };
  const normalized = normalizeDiet(proposal, {
    plans: [],
    coaching: { automatic: true },
  }, { calories: 2200 });
  assert(normalized.goal === null, "model changed calculated goal");
  const calories = normalized.changes.reduce(
    (sum: number, c: any) => sum + 360 * c.servings,
    0,
  );
  assert(Math.abs(calories - 2200) < 1, "portions ignore automatic target");
});

Deno.test("clarification without meal changes is not normalized as a complete diet", () => {
  const p = {
    ...structuredClone(sample),
    reply: "No hay más alergias.",
    recipes: [],
    changes: [],
    complete_days: ["2026-09-21"],
  };
  const result = normalizeDiet(validateDiet(p, "2026-09-21"), {
    plans: [],
    coaching: { automatic: true },
  }, { calories: 2970 });
  assert(
    result.complete_days.length === 0,
    "question was treated as a daily plan",
  );
  assert(
    result.changes.length === 0 && result.goal === null,
    "clarification changed diet",
  );
});

Deno.test("invalid model output returns a diet validation error, not a connection exception", async () => {
  Deno.env.set("NUTRITION_BRIDGE_URL", "https://bridge.test");
  Deno.env.set("NUTRITION_BRIDGE_TOKEN", "private");
  const original = globalThis.fetch;
  let pending: unknown = "not checked";
  globalThis.fetch =
    (async (input: string | URL | Request, init?: RequestInit) => {
      const url = String(input);
      if (url.endsWith("diet_context")) {
        return Response.json({
          thread: {
            revision: 0,
            messages: [],
            base_fingerprint: "same",
            proposal: {
              reply: "¿Alguna alergia más?",
              recipes: [],
              changes: [],
              goal: null,
            },
          },
          fingerprint: "same",
          snapshot: { preferences: {}, goals: [], plans: [] },
        });
      }
      if (url.endsWith("reserve_nutrition_scan")) return Response.json(null);
      if (url === "https://bridge.test") {
        pending =
          JSON.parse(JSON.parse(String(init?.body)).input[0].content[0].text)
            .pending_proposal;
        return Response.json({
          status: "completed",
          output: [{
            content: [{
              type: "output_text",
              text: JSON.stringify({
                ...sample,
                changes: [{ ...sample.changes[0], recipe: 50 }],
              }),
            }],
          }],
        });
      }
      throw new Error("Invalid proposal must never be saved");
    }) as typeof fetch;
  try {
    const result = await dietChat(
      {
        message: "No",
        week: "2026-09-21",
        revision: 0,
        request_id: "c0000000-0000-0000-0000-000000000001",
      },
      "Bearer user",
      "https://db.test",
      "anon",
    );
    assert(result.status === 422, "invalid output escaped to generic handler");
    assert(
      pending === null,
      "previous question sent as an outstanding diet proposal",
    );
    assert(
      JSON.stringify(result.body).includes("validar"),
      "misleading connection error",
    );
  } finally {
    globalThis.fetch = original;
    Deno.env.delete("NUTRITION_BRIDGE_URL");
    Deno.env.delete("NUTRITION_BRIDGE_TOKEN");
  }
});

Deno.test("progress adaptation only covers future unlogged complete days", () => {
  const p = { ...structuredClone(sample), complete_days: ["2026-09-21"] };
  assert(validateAdaptation(p, "2026-09-20", []).adapt_to_progress, "missing expiry marker");
  for (const [today, logged] of [["2026-09-21", []], ["2026-09-22", []], ["2026-09-20", ["2026-09-21"]]] as [string, string[]][]) {
    let rejected = false;
    try { validateAdaptation(structuredClone(p), today, logged); } catch { rejected = true; }
    assert(rejected, "historical or consumed day accepted");
  }
  for (const bad of [{...p, complete_days: []}, {...p, changes: []}, {...p, goal: {calories: 2000}}]) {
    let rejected = false;
    try { validateAdaptation(bad, "2026-09-20", []); } catch { rejected = true; }
    assert(rejected, "partial or target-changing adaptation accepted");
  }
});
