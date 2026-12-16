// deno test supabase/functions
import { handle } from "./handler.ts";

const id = "11111111-2222-4333-8444-555555555555";
const env = (name: string) =>
  ({ SUPABASE_URL: "https://x.test", SUPABASE_PUBLISHABLE_KEYS: '{"default":"offen"}', SUPABASE_SECRET_KEYS: '{"default":"geheim"}' } as Record<string, string>)[name];
const equal = (a: unknown, b: unknown) => {
  if (JSON.stringify(a) !== JSON.stringify(b)) throw new Error(`${JSON.stringify(a)} statt ${JSON.stringify(b)}`);
};

function server(...answers: [number, unknown][]) {
  const calls: { url: string; method: string; headers: Headers }[] = [];
  const send = ((url: string, init: RequestInit = {}) => {
    calls.push({ url, method: init.method ?? "GET", headers: new Headers(init.headers) });
    const [status, body] = answers.shift()!;
    return Promise.resolve(Response.json(body, { status }));
  }) as unknown as typeof fetch;
  return { calls, send };
}
const ask = (headers: HeadersInit = { Authorization: "Bearer nutzer" }, method = "POST", body?: string) =>
  new Request("https://x.test/functions/v1/delete-account", { method, headers, body });

Deno.test("löscht nur das Konto, zu dem der Zugang gehört", async () => {
  const { calls, send } = server([200, { id }], [200, {}]);
  const other = JSON.stringify({ id: "99999999-2222-4333-8444-555555555555" });
  equal((await handle(ask(undefined, "POST", other), env, send)).status, 200);
  equal(calls.map((c) => `${c.method} ${c.url}`), ["GET https://x.test/auth/v1/user", `DELETE https://x.test/auth/v1/admin/users/${id}`]);
  equal(calls[0].headers.get("apikey"), "offen");
  equal(calls[0].headers.get("Authorization"), "Bearer nutzer");
  equal(calls[1].headers.get("apikey"), "geheim");
});

Deno.test("ohne gültigen Zugang wird nichts gelöscht", async () => {
  const none = server();
  equal((await handle(ask({}), env, none.send)).status, 401);
  equal((await handle(ask(undefined, "GET"), env, none.send)).status, 405);
  equal(none.calls.length, 0);
  for (const status of [401, 403]) {
    const { calls, send } = server([status, { error_code: "bad_jwt" }]);
    equal((await handle(ask(), env, send)).status, 401);
    equal(calls.length, 1);
  }
});

Deno.test("ein zweiter Versuch nach dem Löschen gilt als gelöscht", async () => {
  equal((await handle(ask(), env, server([403, { error_code: "user_not_found" }]).send)).status, 200);
  equal((await handle(ask(), env, server([200, { id }], [404, { error_code: "user_not_found" }]).send)).status, 200);
});

Deno.test("Störungen melden keinen Erfolg und verraten nichts", async () => {
  equal((await handle(ask(), env, server([500, {}]).send)).status, 502);
  equal((await handle(ask(), env, server([200, {}]).send)).status, 502);
  const failed = await handle(ask(), env, server([200, { id }], [500, { msg: "geheim" }]).send);
  equal(failed.status, 502);
  equal(await failed.json(), { error_code: "delete_failed" });
  equal((await handle(ask(), () => undefined, server().send)).status, 500);
});
