// Löscht das Konto, dessen Zugang mitgeschickt wird, und nur dieses.
// Der geheime Schlüssel kommt aus der Umgebung von Supabase und steht nie im Repo.
// Hochladen: supabase functions deploy delete-account

type Env = (name: string) => string | undefined;

const answer = (status: number, code?: string) =>
  Response.json(code ? { error_code: code } : { deleted: true }, { status });

/** Neue Schlüssel liegen als JSON mit Namen vor, die alten als einfacher Text. */
function key(env: Env, names: string, legacy: string): string | undefined {
  try {
    const found = JSON.parse(env(names) ?? "{}")["default"];
    if (typeof found === "string" && found) return found;
  } catch { /* dann der alte Schlüssel */ }
  return env(legacy);
}

async function errorCode(response: Response): Promise<string | undefined> {
  try {
    return (await response.json()).error_code;
  } catch {
    return undefined;
  }
}

export async function handle(request: Request, env: Env, send: typeof fetch = fetch): Promise<Response> {
  if (request.method !== "POST") return answer(405, "method_not_allowed");
  const token = request.headers.get("Authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) return answer(401, "no_authorization");

  const url = env("SUPABASE_URL");
  const open = key(env, "SUPABASE_PUBLISHABLE_KEYS", "SUPABASE_ANON_KEY");
  const secret = key(env, "SUPABASE_SECRET_KEYS", "SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !open || !secret) return answer(500, "not_configured");

  try {
    // Wer fragt, sagt allein der Anmeldeserver. Angaben im Inhalt der Anfrage zählen nicht.
    const who = await send(`${url}/auth/v1/user`, { headers: { apikey: open, Authorization: `Bearer ${token}` } });
    if (!who.ok) {
      // Schon gelöscht, aber die erste Antwort kam nicht an.
      if (await errorCode(who) === "user_not_found") return answer(200);
      return who.status === 401 || who.status === 403 ? answer(401, "invalid_session") : answer(502, "auth_unavailable");
    }
    const id = (await who.json()).id;
    if (typeof id !== "string" || !/^[0-9a-f-]{36}$/i.test(id)) return answer(502, "auth_unavailable");

    // Sitzungen und verknüpfte Anmeldungen hängen am Nutzer und verschwinden mit ihm.
    const gone = await send(`${url}/auth/v1/admin/users/${id}`, {
      method: "DELETE",
      headers: { apikey: secret, Authorization: `Bearer ${secret}`, "Content-Type": "application/json" },
      body: JSON.stringify({ should_soft_delete: false }),
    });
    if (gone.ok || await errorCode(gone) === "user_not_found") return answer(200);
    console.error("delete-account", gone.status);
    return answer(502, "delete_failed");
  } catch {
    return answer(502, "auth_unavailable");
  }
}
