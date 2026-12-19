// =====================================================================
// send-alerts  (issue #88, Package 3)
// A Supabase Edge Function: turns pending Out alerts into texts to the
// managers, through Twilio's "Cafe Inventory Alerts" Messaging Service.
// =====================================================================
//
// Who calls it:
//   * The job `send-alerts-every-minute` (sql/16), with body {}, only
//     when an alert has been pending for more than 60 seconds.
//   * Carlos by hand (curl, see README "Notifications"), with
//     {"mode":"test"} to send a test text.
// Every call must carry the cron secret in the `x-cron-secret` header;
// anything else gets 401. The function is deployed with --no-verify-jwt,
// so this secret is the only lock.
//
// A normal run:
//   1. Texts switched off (notification_settings.sms_enabled false):
//      every pending alert becomes 'skipped', nothing is sent. So
//      switching on later never sends a pile of old alerts.
//   2. Takes the alerts pending for more than 60 seconds, oldest first.
//   3. One text per list (Kitchen, Front of house, Shared), naming the
//      Out items, under 320 characters ("and N more" if they don't fit).
//   4. The hourly limit (sms_hourly_cap): if these texts would go over
//      it, ONE "many items were marked Out" text per person instead, at
//      most once an hour; after that, alerts are marked sent quietly.
//   5. Sends to every active recipient with sms_alerts on and a phone,
//      and logs each text in sms_log (each person's failure too).
//   6. An alert is 'sent' as soon as Twilio accepted its text for at
//      least one person. Only when nobody's text was accepted is it a
//      failed try: it stays 'pending' for the next run, and becomes
//      'failed' after 3 tries.
//   7. Answers with what it did, e.g.
//      {"texts_sent":2,"alerts_sent":3,"alerts_failed":0,"alerts_skipped":0}
//
// Secrets (Edge Functions -> Secrets; never in this repo, never logged):
//   TWILIO_ACCOUNT_SID, TWILIO_AUTH_TOKEN, TWILIO_MESSAGING_SERVICE_SID,
//   CRON_SECRET (the same value as the Vault secret cron_secret).
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are given to every Edge
// Function by Supabase. The service role can read and write the tables
// from sql/15, which app users can't.

// The same supabase-js version as the web app (index.html, manage.html).
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.119.2";

// The database client's type, used by every helper below. The tables
// aren't described to TypeScript, so their rows are loosely typed.
// deno-lint-ignore no-explicit-any
type Db = SupabaseClient<any, "public", "public", any, any>;

// ---------------------------------------------------------------------
// Settings that don't change
// ---------------------------------------------------------------------

// The list names used in the texts, in the order the texts go out.
const LIST_NAMES: Record<string, string> = {
  kitchen: "Kitchen",
  foh: "Front of house",
  shared: "Shared",
};
const LIST_ORDER = ["kitchen", "foh", "shared"];

// Every text starts and ends like this (the wording agreed with Twilio
// for the campaign: the brand name first, STOP at the end).
const TEXT_START = "On The Fly Systems: Montgomery Court inventory: ";
const TEXT_END = ". Reply STOP to stop alerts.";

// A text must be shorter than this (two SMS segments at most).
const MAX_TEXT_LENGTH = 320;

// The text sent instead of the lists when the hourly limit is reached.
const SUMMARY_TEXT =
  "On The Fly Systems: Montgomery Court inventory: many items were marked Out in the last hour. Check the Dashboard. Reply STOP to stop alerts.";

// The test text (test mode, when no message is given). Also the opt-in
// confirmation wording for the Twilio campaign.
const TEST_TEXT =
  "On The Fly Systems: You're signed up for Montgomery Court inventory alerts. Msg frequency varies. Msg & data rates may apply. Reply HELP for help, STOP to cancel.";

// An alert is sent only after it has waited this long, so the Outs of one
// walk end up in one text (the job in sql/16 waits the same 60 seconds).
const GROUPING_WAIT_MS = 60 * 1000;

// After this many failed tries, an alert is 'failed' and not tried again.
const MAX_ATTEMPTS = 3;

// The hourly limit looks back this far.
const HOUR_MS = 60 * 60 * 1000;

// ---------------------------------------------------------------------
// Types: the rows this function reads
// ---------------------------------------------------------------------
type Alert = {
  id: number;
  area: string;
  item_name: string;
  attempts: number;
};

type Recipient = {
  id: number;
  phone: string;
};

// One text to send: its words, and the alerts it covers.
type PlannedText = {
  body: string;
  alertIds: number[];
};

// ---------------------------------------------------------------------
// The request: check it, then do a test or a normal run
// ---------------------------------------------------------------------
Deno.serve(async (req) => {
  // The lock: the cron secret must match exactly. Checked first, so a
  // stranger learns nothing else about the function.
  const cronSecret = Deno.env.get("CRON_SECRET");
  if (!cronSecret || req.headers.get("x-cron-secret") !== cronSecret) {
    return json({ error: "unauthorized" }, 401);
  }

  if (req.method !== "POST") {
    return json({ error: "only POST" }, 405);
  }

  // The body: {} for a normal run, {"mode":"test"} for a test. An empty
  // body counts as {}.
  let body: Record<string, unknown> = {};
  try {
    const text = await req.text();
    if (text.trim() !== "") body = JSON.parse(text);
  } catch {
    return json({ error: "body is not JSON" }, 400);
  }
  if (body === null || typeof body !== "object" || Array.isArray(body)) {
    return json({ error: "body must be a JSON object" }, 400);
  }

  try {
    // The database, with the service role (see the header).
    const db = createClient(
      requireEnv("SUPABASE_URL"),
      requireEnv("SUPABASE_SERVICE_ROLE_KEY"),
      { auth: { persistSession: false } },
    );

    if (body.mode === "test") {
      return await testRun(db, body.message);
    }
    if (body.mode !== undefined) {
      return json({ error: 'unknown mode (use "test" or leave it out)' }, 400);
    }
    return await normalRun(db);
  } catch (err) {
    // Anything unexpected (the database didn't answer, a secret is
    // missing). The message never contains a secret.
    const message = err instanceof Error ? err.message : String(err);
    console.error("send-alerts failed:", message);
    return json({ error: message }, 500);
  }
});

// ---------------------------------------------------------------------
// Test mode: one text to every recipient, whatever the switch says
// ---------------------------------------------------------------------
// Works even with texts switched off, so Carlos can test before launch.
// Doesn't touch alerts. Logged as kind 'test' (which the hourly limit
// doesn't count).
async function testRun(
  db: Db,
  message: unknown,
): Promise<Response> {
  if (message !== undefined && (typeof message !== "string" || message.trim() === "")) {
    return json({ error: "message must be a non-empty string" }, 400);
  }
  const text = message === undefined ? TEST_TEXT : (message as string);

  const recipients = await textRecipients(db);
  const results = [];
  for (const r of recipients) {
    const result = await sendAndLog(db, r, text, "test");
    // Recipient ids only, never phone numbers.
    results.push({ recipient_id: r.id, sent: result.ok, error: result.error ?? null });
  }

  return json({
    mode: "test",
    message: text,
    recipients: recipients.length,
    texts_sent: results.filter((r) => r.sent).length,
    results,
  });
}

// ---------------------------------------------------------------------
// A normal run (from the every-minute job)
// ---------------------------------------------------------------------
async function normalRun(db: Db): Promise<Response> {
  const counts = { texts_sent: 0, alerts_sent: 0, alerts_failed: 0, alerts_skipped: 0 };

  // 1. The switches.
  const { data: settings, error: settingsError } = await db
    .from("notification_settings")
    .select("sms_enabled, sms_hourly_cap")
    .eq("id", 1)
    .single();
  if (settingsError) throw new Error("reading notification_settings: " + settingsError.message);

  if (!settings.sms_enabled) {
    // Texts off: every pending alert (old or new) is skipped.
    const { data: skipped, error } = await db
      .from("alerts")
      .update({ status: "skipped", last_error: "texts switched off" })
      .eq("status", "pending")
      .select("id");
    if (error) throw new Error("skipping alerts: " + error.message);
    counts.alerts_skipped = skipped?.length ?? 0;
    return json(counts);
  }

  // 2. The alerts that have waited long enough, oldest first.
  const waitedSince = new Date(Date.now() - GROUPING_WAIT_MS).toISOString();
  const { data: alertRows, error: alertsError } = await db
    .from("alerts")
    .select("id, area, item_name, attempts")
    .eq("status", "pending")
    .lt("created_at", waitedSince)
    .order("created_at", { ascending: true })
    .order("id", { ascending: true });
  if (alertsError) throw new Error("reading alerts: " + alertsError.message);
  const alerts = (alertRows ?? []) as Alert[];
  if (alerts.length === 0) return json(counts);

  // Who gets texts. With nobody to text, the alerts are skipped (they
  // would otherwise wait forever and the job would call every minute).
  const recipients = await textRecipients(db);
  if (recipients.length === 0) {
    await markSkipped(db, alerts.map((a) => a.id), "no text recipients");
    counts.alerts_skipped = alerts.length;
    return json(counts);
  }

  // 3. One text per list.
  const texts = planTexts(alerts);

  // 4. The hourly limit. Only texts that Twilio accepted count (a text
  // that failed wasn't delivered or billed); test texts don't count.
  const hourAgo = new Date(Date.now() - HOUR_MS).toISOString();
  const { count: usedThisHour, error: capError } = await db
    .from("sms_log")
    .select("id", { count: "exact", head: true })
    .in("kind", ["alert", "summary"])
    .is("error", null)
    .gte("created_at", hourAgo);
  if (capError) throw new Error("reading sms_log: " + capError.message);

  const wouldSend = texts.length * recipients.length;
  if ((usedThisHour ?? 0) + wouldSend > settings.sms_hourly_cap) {
    // Over the limit: one summary text per person, at most once an hour.
    const { count: summariesThisHour, error: summaryError } = await db
      .from("sms_log")
      .select("id", { count: "exact", head: true })
      .eq("kind", "summary")
      .is("error", null)
      .gte("created_at", hourAgo);
    if (summaryError) throw new Error("reading sms_log: " + summaryError.message);

    if ((summariesThisHour ?? 0) === 0) {
      for (const r of recipients) {
        const result = await sendAndLog(db, r, SUMMARY_TEXT, "summary");
        if (result.ok) counts.texts_sent++;
      }
    }
    // Either way, these alerts are done: the summary (now or earlier
    // this hour) told everyone to check the Dashboard.
    await markSent(db, alerts.map((a) => a.id));
    counts.alerts_sent = alerts.length;
    return json(counts);
  }

  // 5. Send each list's text to every recipient. A failure for one
  // person doesn't stop the others (it's in sms_log either way).
  // A list's alerts count as failed only if NOBODY's text was accepted.
  const failedAlertErrors = new Map<number, string>();
  for (const t of texts) {
    let accepted = 0;
    let lastError: string | null = null;
    for (const r of recipients) {
      const result = await sendAndLog(db, r, t.body, "alert");
      if (result.ok) {
        counts.texts_sent++;
        accepted++;
      } else {
        lastError = result.error ?? "unknown error";
      }
    }
    if (accepted === 0) {
      for (const id of t.alertIds) failedAlertErrors.set(id, lastError ?? "unknown error");
    }
  }

  // 6. Update the alerts.
  const sentIds = alerts.filter((a) => !failedAlertErrors.has(a.id)).map((a) => a.id);
  await markSent(db, sentIds);
  counts.alerts_sent = sentIds.length;

  // A failed alert (nobody's text was accepted): one more try counted.
  // Back to the next run, or 'failed' after the third. Someone whose
  // text failed while another person's went through isn't texted again.
  for (const a of alerts) {
    const error = failedAlertErrors.get(a.id);
    if (error === undefined) continue;
    const attempts = a.attempts + 1;
    const status = attempts >= MAX_ATTEMPTS ? "failed" : "pending";
    const { error: updateError } = await db
      .from("alerts")
      .update({ attempts, status, last_error: error })
      .eq("id", a.id);
    if (updateError) throw new Error("updating alert " + a.id + ": " + updateError.message);
    if (status === "failed") counts.alerts_failed++;
  }

  // 7. What happened.
  return json(counts);
}

// ---------------------------------------------------------------------
// Building the texts
// ---------------------------------------------------------------------

// Groups the alerts by list (Kitchen, Front of house, Shared), one text
// each. An item that went Out twice in the same minute is named once.
function planTexts(alerts: Alert[]): PlannedText[] {
  const texts: PlannedText[] = [];
  for (const area of LIST_ORDER) {
    const onThisList = alerts.filter((a) => a.area === area);
    if (onThisList.length === 0) continue;
    const names = [...new Set(onThisList.map((a) => a.item_name))];
    texts.push({
      body: buildText(LIST_NAMES[area], names),
      alertIds: onThisList.map((a) => a.id),
    });
  }
  // An area this function doesn't know (shouldn't happen: the items
  // table only allows the three) still gets a text, under its own name.
  const others = alerts.filter((a) => !LIST_ORDER.includes(a.area));
  for (const area of [...new Set(others.map((a) => a.area))]) {
    const onThisList = others.filter((a) => a.area === area);
    texts.push({
      body: buildText(area, [...new Set(onThisList.map((a) => a.item_name))]),
      alertIds: onThisList.map((a) => a.id),
    });
  }
  return texts;
}

// "On The Fly Systems: Montgomery Court inventory: OUT (Front of house):
// Whole Milk, Napkins. Reply STOP to stop alerts."
// If the names don't all fit under 320 characters, as many as fit, then
// "and N more (see the Dashboard)".
function buildText(listName: string, names: string[]): string {
  const start = TEXT_START + "OUT (" + listName + "): ";

  // Everything fits.
  const full = start + names.join(", ") + TEXT_END;
  if (full.length < MAX_TEXT_LENGTH) return full;

  // The most names that fit, with "and N more" after them.
  for (let shown = names.length - 1; shown >= 1; shown--) {
    const text = start + names.slice(0, shown).join(", ") +
      " and " + (names.length - shown) + " more (see the Dashboard)" + TEXT_END;
    if (text.length < MAX_TEXT_LENGTH) return text;
  }

  // Not even one name fits (a very long name): just the number.
  return start + names.length + " items (see the Dashboard)" + TEXT_END;
}

// ---------------------------------------------------------------------
// Database helpers
// ---------------------------------------------------------------------

// Everyone who gets texts: active, sms_alerts on, and a phone number.
async function textRecipients(db: Db): Promise<Recipient[]> {
  const { data, error } = await db
    .from("notification_recipients")
    .select("id, phone")
    .eq("active", true)
    .eq("sms_alerts", true)
    .not("phone", "is", null)
    .order("id", { ascending: true });
  if (error) throw new Error("reading notification_recipients: " + error.message);
  return (data ?? []) as Recipient[];
}

async function markSent(db: Db, ids: number[]): Promise<void> {
  if (ids.length === 0) return;
  const { error } = await db
    .from("alerts")
    .update({ status: "sent", sent_at: new Date().toISOString(), last_error: null })
    .in("id", ids);
  if (error) throw new Error("marking alerts sent: " + error.message);
}

async function markSkipped(
  db: Db,
  ids: number[],
  reason: string,
): Promise<void> {
  if (ids.length === 0) return;
  const { error } = await db
    .from("alerts")
    .update({ status: "skipped", last_error: reason })
    .in("id", ids);
  if (error) throw new Error("skipping alerts: " + error.message);
}

// Sends one text and writes it in sms_log: Twilio's id if it was
// accepted, the error if not. A failed log write is reported in the
// function's logs but doesn't undo the text.
async function sendAndLog(
  db: Db,
  recipient: Recipient,
  body: string,
  kind: "alert" | "summary" | "test",
): Promise<{ ok: boolean; error?: string }> {
  const result = await sendText(recipient.phone, body);
  const { error } = await db.from("sms_log").insert({
    recipient_id: recipient.id,
    body,
    kind,
    twilio_sid: result.sid ?? null,
    error: result.error ?? null,
  });
  if (error) console.error("writing sms_log for recipient " + recipient.id + ":", error.message);
  return { ok: result.sid !== undefined, error: result.error };
}

// ---------------------------------------------------------------------
// Twilio
// ---------------------------------------------------------------------
// One text through the Messaging Service, with Twilio's REST API (plain
// fetch, no library). Twilio answers 201 with the message's id ("sid")
// when it has accepted the text; delivery happens after that. Any other
// answer has an error code and message (e.g. "21211: invalid 'To' phone
// number"), which goes in sms_log.error.
//
// A text that is accepted but then not delivered (for example 30034,
// "unregistered number", before the Twilio campaign is approved) still
// gets a sid here and no error: Twilio only reports that later, in its
// Console (Monitor -> Messaging logs).
async function sendText(to: string, body: string): Promise<{ sid?: string; error?: string }> {
  const accountSid = requireEnv("TWILIO_ACCOUNT_SID");
  const authToken = requireEnv("TWILIO_AUTH_TOKEN");
  const serviceSid = requireEnv("TWILIO_MESSAGING_SERVICE_SID");

  try {
    const res = await fetch(
      "https://api.twilio.com/2010-04-01/Accounts/" + encodeURIComponent(accountSid) + "/Messages.json",
      {
        method: "POST",
        headers: {
          "Authorization": "Basic " + btoa(accountSid + ":" + authToken),
          "Content-Type": "application/x-www-form-urlencoded",
        },
        body: new URLSearchParams({ To: to, MessagingServiceSid: serviceSid, Body: body }),
      },
    );
    const data = await res.json().catch(() => ({}));
    if (res.ok && typeof data.sid === "string") return { sid: data.sid };
    return {
      error: "Twilio " + res.status + (data.code ? " " + data.code : "") + ": " +
        (data.message ?? "no message"),
    };
  } catch (err) {
    // Couldn't reach Twilio at all.
    return { error: "Twilio unreachable: " + (err instanceof Error ? err.message : String(err)) };
  }
}

// ---------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------

// A secret that must be set. The error names the secret, never its value.
function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error("secret " + name + " is not set");
  return value;
}

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
