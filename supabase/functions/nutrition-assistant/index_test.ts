import { handler } from "./index.ts";
function assert(ok: unknown, message: string) {
  if (!ok) throw new Error(message);
}
const request = (body: unknown, auth = true) =>
  new Request("http://localhost/nutrition-assistant", {
    method: "POST",
    headers: {
      "Content-Type": "application/json",
      ...(auth ? { Authorization: "Bearer test" } : {}),
    },
    body: JSON.stringify(body),
  });
Deno.test("authenticated photo, schema validation and no persistence request", async () => {
  Deno.env.set("SUPABASE_URL", "http://test");
  Deno.env.set("SUPABASE_ANON_KEY", "test");
  Deno.env.set("OPENAI_API_KEY", "test");
  const original = globalThis.fetch;
  let calls = 0;
  globalThis.fetch =
    (async (input: string | URL | Request, init?: RequestInit) => {
      calls++;
      const url = String(input);
      if (url.endsWith("/auth/v1/user")) return Response.json({ id: "user" });
      if (url.endsWith("/rpc/reserve_nutrition_scan")) {
        return Response.json(null);
      }
      if (url === "https://api.openai.com/v1/responses") {
        const body = JSON.parse(init!.body as string);
        assert(body.store === false, "must not persist API response");
        assert(body.text.format.strict === true, "must request a schema");
        return Response.json({
          status: "completed",
          output: [{
            content: [{
              type: "output_text",
              text: JSON.stringify({
                note: "Estimated",
                items: [{
                  name: "Rice",
                  unit: "g",
                  quantity: 100,
                  calories: 130,
                  protein: 2.7,
                  carbs: 28,
                  fat: .3,
                }],
              }),
            }],
          }],
        });
      }
      throw new Error(`Unexpected request ${url}`);
    }) as typeof fetch;
  try {
    const unauthorized = await handler(request({ mode: "plate" }, false));
    assert(
      unauthorized.status === 401 && calls === 0,
      "reject before upstream call",
    );
    const invalid = await handler(
      request({ mode: "plate", image: "https://private/image" }),
    );
    assert(
      invalid.status === 400,
      "reject URLs to prevent arbitrary server fetches",
    );
    const valid = await handler(
      request({ mode: "plate", image: "data:image/jpeg;base64,/9j/AA==" }),
    );
    assert(valid.status === 200, "valid analysis succeeds");
    assert(
      (await valid.json()).items[0].calories === 130,
      "nutrients returned",
    );
    Deno.env.delete("OPENAI_API_KEY");
    const missing = await handler(
      request({ mode: "label", image: "data:image/jpeg;base64,/9j/AA==" }),
    );
    assert(
      missing.status === 503,
      "missing key is a visible configuration error",
    );
  } finally {
    globalThis.fetch = original;
    Deno.env.delete("OPENAI_API_KEY");
  }
});
Deno.test("catalog lookup needs no AI key and rejects invalid barcode", async () => {
  Deno.env.set("SUPABASE_URL", "http://test");
  Deno.env.set("SUPABASE_ANON_KEY", "test");
  const original = globalThis.fetch;
  globalThis.fetch = (async (input: string | URL | Request) => {
    const url = String(input);
    if (url.endsWith("/auth/v1/user")) return Response.json({ id: "user" });
    if (url.includes("openfoodfacts.org/api/v2/product/")) {
      return Response.json({ status: 0 });
    }
    throw new Error("Unexpected upstream");
  }) as typeof fetch;
  try {
    assert(
      (await handler(request({ mode: "barcode", query: "../private" })))
        .status === 400,
      "invalid barcode rejected",
    );
    const response = await handler(
      request({ mode: "barcode", query: "12345678" }),
    );
    assert(
      response.status === 200 && (await response.json()).products.length === 0,
      "not found is an empty catalog result",
    );
  } finally {
    globalThis.fetch = original;
  }
});
Deno.test("OAuth bridge uses private credential and still validates nutrients", async () => {
  Deno.env.set("SUPABASE_URL", "http://test");
  Deno.env.set("SUPABASE_ANON_KEY", "test");
  Deno.env.set("NUTRITION_BRIDGE_URL", "https://bridge.test/v1/responses");
  Deno.env.set("NUTRITION_BRIDGE_TOKEN", "bridge-secret");
  const original = globalThis.fetch;
  let invalid = false;
  globalThis.fetch =
    (async (input: string | URL | Request, init?: RequestInit) => {
      const url = String(input);
      if (url.endsWith("/auth/v1/user")) return Response.json({ id: "user" });
      if (url.endsWith("/rpc/reserve_nutrition_scan")) {
        return Response.json(null);
      }
      assert(
        url === "https://bridge.test/v1/responses",
        "route to bridge only",
      );
      assert(
        new Headers(init?.headers).get("Authorization") ===
          "Bearer bridge-secret",
        "never forward user JWT",
      );
      return Response.json({
        status: "completed",
        output: [{
          content: [{
            type: "output_text",
            text: JSON.stringify({
              note: "test",
              items: [{
                name: "Yogur",
                unit: "g",
                quantity: 100,
                calories: invalid ? -1 : 63,
                protein: 3.8,
                carbs: 4.7,
                fat: 3.5,
              }],
            }),
          }],
        }],
      });
    }) as typeof fetch;
  try {
    const body = { mode: "label", image: "data:image/jpeg;base64,/9j/AA==" };
    assert(
      (await handler(request(body))).status === 200,
      "bridge works without API key",
    );
    invalid = true;
    assert(
      (await handler(request(body))).status === 502,
      "invalid bridge output rejected",
    );
    Deno.env.delete("NUTRITION_BRIDGE_TOKEN");
    assert(
      (await handler(request(body))).status === 503,
      "missing bridge secret fails closed",
    );
  } finally {
    globalThis.fetch = original;
    Deno.env.delete("NUTRITION_BRIDGE_URL");
    Deno.env.delete("NUTRITION_BRIDGE_TOKEN");
  }
});

Deno.test("meal chat sends the conversation and validates the food list", async () => {
  Deno.env.set("SUPABASE_URL", "http://test");
  Deno.env.set("SUPABASE_ANON_KEY", "test");
  Deno.env.set("NUTRITION_BRIDGE_URL", "https://bridge.test/v1/responses");
  Deno.env.set("NUTRITION_BRIDGE_TOKEN", "bridge-secret");
  const original = globalThis.fetch;
  let invalid = false;
  let sent: any = null;
  let quotaCalls = 0;
  globalThis.fetch =
    (async (input: string | URL | Request, init?: RequestInit) => {
      const url = String(input);
      if (url.endsWith("/auth/v1/user")) return Response.json({ id: "user" });
      if (url.endsWith("/rpc/reserve_nutrition_scan")) {
        quotaCalls++;
        return Response.json(null);
      }
      sent = JSON.parse(String(init?.body));
      return Response.json({
        status: "completed",
        output: [{
          content: [{
            type: "output_text",
            text: JSON.stringify({
              reply: "Anoto 2 huevos fritos y una tostada.",
              meal: "Desayuno",
              items: [{
                name: "Huevo frito",
                unit: "porción",
                quantity: invalid ? 0 : 2,
                calories: 180,
                protein: 12,
                carbs: 1,
                fat: 14,
              }],
            }),
          }],
        }],
      });
    }) as typeof fetch;
  try {
    const messages = [
      { role: "user", text: "He desayunado 2 huevos fritos" },
      { role: "assistant", text: "¿Algo más?" },
      { role: "user", text: "Una tostada" },
    ];
    const ok = await handler(request({ mode: "meal_chat", messages }));
    assert(ok.status === 200, "meal chat works");
    const data = await ok.json();
    assert(data.items.length === 1 && data.note === data.reply, "returns reviewable list");
    assert(data.meal === "Desayuno", "keeps the inferred meal");
    assert(sent.text.format.schema.required.includes("reply"), "bridge text path needs reply");
    assert(JSON.parse(sent.input[0].content[0].text).conversation.length === 3, "full conversation sent");
    assert(quotaCalls === 1, "counts toward the daily AI quota");
    invalid = true;
    assert((await handler(request({ mode: "meal_chat", messages }))).status === 502, "invalid quantity rejected");
    for (const bad of [[], [{ role: "assistant", text: "hola" }], [{ role: "user", text: "x".repeat(2001) }], [{ role: "system", text: "hi" }]]) {
      assert((await handler(request({ mode: "meal_chat", messages: bad }))).status === 400, "bad conversation rejected");
    }
  } finally {
    globalThis.fetch = original;
    Deno.env.delete("NUTRITION_BRIDGE_URL");
    Deno.env.delete("NUTRITION_BRIDGE_TOKEN");
  }
});
