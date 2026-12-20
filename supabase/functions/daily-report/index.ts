// =====================================================================
// daily-report  (issue #89, Package 3)
// A Supabase Edge Function: emails the Out/Low shopping list to the
// managers at 6:30 am and 2:30 pm New York time, through Resend.
// =====================================================================
//
// Who calls it:
//   * The job `daily-report-hourly` (sql/16), at :30 every hour, with
//     body {}. The function itself decides whether it's 6:30 am or
//     2:30 pm in New York; every other hour it does nothing.
//   * Carlos by hand (curl, see README "Notifications"), with
//     {"mode":"test","to":"someone@example.com"} to send the current
//     report to one address.
// Every call must carry the cron secret in the `x-cron-secret` header;
// anything else gets 401. The function is deployed with --no-verify-jwt,
// so this secret is the only lock (the same as send-alerts).
//
// A normal run:
//   1. The time in New York. Goes on only between 6:25 and 6:59 am or
//      2:25 and 2:59 pm; otherwise answers {"skipped":"not a report
//      time"}. New York's clock is always a whole number of hours from
//      UTC (4 in summer, 5 in winter), so the :30 job always lands at
//      6:30 and 2:30 there, before and after the clocks change.
//   2. Emails switched off (notification_settings.email_enabled false):
//      stops, sends nothing.
//   3. Claims the slot, e.g. "2026-12-20 06:30", with a row in
//      report_runs. The slot is unique, so if the row is already there
//      (the job ran twice, or someone called by hand), it stops: the
//      same report is never sent twice.
//   4. Builds the report from the active items (see buildReport).
//   5. Sends one email to every active recipient with email_reports on
//      and an email address (one Resend call each), then writes how
//      many went out (sent_to) and any errors on the report_runs row.
//
// Test mode ({"mode":"test","to":"..."}): ignores the time, the switch
// and report_runs. Sends the current report to that one address only,
// with "[TEST]" in the subject. Nothing is written to the database.
// (Resend's test sender, onboarding@resend.dev, only delivers to the
// email of the Resend account's owner.)
//
// Secrets (Edge Functions -> Secrets; never in this repo, never logged):
//   RESEND_API_KEY   Resend -> API Keys (starts with re_)
//   REPORT_FROM      optional; the sender, by default
//                    "Montgomery Court Inventory <onboarding@resend.dev>"
//   CRON_SECRET      the same value as the Vault secret cron_secret
//   DASHBOARD_URL    optional; the Dashboard link at the bottom
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are given to every Edge
// Function by Supabase.

// The same supabase-js version as the web app (index.html, manage.html).
import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2.119.2";

// The database client's type, used by every helper below. The tables
// aren't described to TypeScript, so their rows are loosely typed.
// deno-lint-ignore no-explicit-any
type Db = SupabaseClient<any, "public", "public", any, any>;

// ---------------------------------------------------------------------
// Settings that don't change
// ---------------------------------------------------------------------

// The report's time zone: the cafe's.
const TIME_ZONE = "America/New_York";

// The two report times, as the hour in New York (24-hour clock), with
// their name in the slot and in the subject. A run counts for a report
// from 25 minutes past that hour to the end of the hour (6:25-6:59,
// 14:25-14:59), so a job that starts a few minutes late still sends.
const REPORT_TIMES = [
  { hour: 6, slot: "06:30", label: "6:30 am" },
  { hour: 14, slot: "14:30", label: "2:30 pm" },
];
const WINDOW_START_MINUTE = 25;

// The sections, in the email's order: an item's area -> its heading.
const SECTIONS = [
  { area: "kitchen", name: "Kitchen" },
  { area: "foh", name: "Front of house" },
  { area: "shared", name: "Shared" },
];

// The two lists staff walk. A Shared item is saved from one of these,
// so the missed-walk warning is only about these two.
const WALK_LISTS = [
  { area: "kitchen", name: "Kitchen" },
  { area: "foh", name: "Front of house" },
];

// A list with no save in this long gets a warning at the top.
const MISSED_WALK_HOURS = 12;

// The sender when REPORT_FROM isn't set: Resend's test address.
const DEFAULT_FROM = "Montgomery Court Inventory <onboarding@resend.dev>";

// Resend allows a few calls a second per account; this pause between
// two emails keeps a run well under that.
const PAUSE_BETWEEN_EMAILS_MS = 600;

// ---------------------------------------------------------------------
// Types: the rows this function reads, and the report it builds
// ---------------------------------------------------------------------
type Item = {
  name: string;
  area: string;
  sort_order: number;
  status: "out" | "low";
  tracking: string;
  quantity: number | null;
  unit: string | null;
  updated_at: string;
};

type EmailRecipient = {
  id: number;
  email: string;
};

// The report, ready to send: one subject, two versions of the body.
type Report = {
  subject: string;
  html: string;
  text: string;
  outCount: number;
  lowCount: number;
};

// The time in New York, as numbers and as text.
type LocalTime = {
  date: string; // "2026-12-20"
  hour: number; // 0-23
  minute: number; // 0-59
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

  // The body: {} for a normal run, {"mode":"test","to":"..."} for a
  // test. An empty body counts as {}.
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
      return await testRun(db, body.to);
    }
    if (body.mode !== undefined) {
      return json({ error: 'unknown mode (use "test" or leave it out)' }, 400);
    }
    return await normalRun(db);
  } catch (err) {
    // Anything unexpected (the database didn't answer, a secret is
    // missing). The message never contains a secret.
    const message = err instanceof Error ? err.message : String(err);
    console.error("daily-report failed:", message);
    return json({ error: message }, 500);
  }
});

// ---------------------------------------------------------------------
// Test mode: the current report to one address
// ---------------------------------------------------------------------
async function testRun(db: Db, to: unknown): Promise<Response> {
  if (typeof to !== "string" || !looksLikeEmail(to)) {
    return json({ error: 'test mode needs "to": an email address' }, 400);
  }

  // The time in the subject: the report time if it's one, otherwise
  // the time now (e.g. "11:05 am").
  const now = newYorkTime(new Date());
  const reportTime = reportTimeFor(now);
  const label = reportTime ? reportTime.label : clockLabel(now);

  const report = await buildReport(db, label);
  const result = await sendEmail(to.trim(), "[TEST] " + report.subject, report);

  return json({
    mode: "test",
    subject: "[TEST] " + report.subject,
    out: report.outCount,
    low: report.lowCount,
    sent: result.ok,
    error: result.error ?? null,
  });
}

// ---------------------------------------------------------------------
// A normal run (from the hourly job)
// ---------------------------------------------------------------------
async function normalRun(db: Db): Promise<Response> {
  // 1. Is it 6:30 am or 2:30 pm in New York?
  const now = newYorkTime(new Date());
  const reportTime = reportTimeFor(now);
  if (!reportTime) return json({ skipped: "not a report time" });

  // 2. The switch.
  const { data: settings, error: settingsError } = await db
    .from("notification_settings")
    .select("email_enabled")
    .eq("id", 1)
    .single();
  if (settingsError) throw new Error("reading notification_settings: " + settingsError.message);
  if (!settings.email_enabled) return json({ skipped: "emails switched off" });

  // 3. Claim the slot. The database refuses a second row with the same
  // slot (error 23505, "unique violation"): then this report was
  // already sent, or is being sent right now by another run.
  const slot = now.date + " " + reportTime.slot;
  const { data: run, error: claimError } = await db
    .from("report_runs")
    .insert({ slot })
    .select("id")
    .single();
  if (claimError) {
    if (claimError.code === "23505") return json({ skipped: "already sent", slot });
    throw new Error("writing report_runs: " + claimError.message);
  }

  // 4. The report. If building it fails, the error goes on the slot's
  // row (so query 9 shows it) before the function stops.
  let report: Report;
  try {
    report = await buildReport(db, reportTime.label);
  } catch (err) {
    const message = err instanceof Error ? err.message : String(err);
    await finishRun(db, run.id, 0, message);
    throw err;
  }

  // 5. One email per recipient. A failure for one person doesn't stop
  // the others. Errors name the recipient's id, never their address.
  const recipients = await emailRecipients(db);
  let sentTo = 0;
  const errors: string[] = [];
  for (let i = 0; i < recipients.length; i++) {
    if (i > 0) await pause(PAUSE_BETWEEN_EMAILS_MS);
    const r = recipients[i];
    const result = await sendEmail(r.email, report.subject, report);
    if (result.ok) sentTo++;
    else errors.push("recipient " + r.id + ": " + result.error);
  }
  if (recipients.length === 0) errors.push("no email recipients");

  await finishRun(db, run.id, sentTo, errors.length ? errors.join("; ") : null);

  return json({
    slot,
    subject: report.subject,
    recipients: recipients.length,
    sent_to: sentTo,
    errors,
  });
}

// ---------------------------------------------------------------------
// The time in New York
// ---------------------------------------------------------------------

// Reads the date, hour and minute in New York from a moment in time.
// Intl does the daylight-saving changes, so there's no offset to keep
// up to date here.
function newYorkTime(moment: Date): LocalTime {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone: TIME_ZONE,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
    hourCycle: "h23",
  }).formatToParts(moment);
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  return {
    date: get("year") + "-" + get("month") + "-" + get("day"),
    hour: Number(get("hour")),
    minute: Number(get("minute")),
  };
}

// The report time this moment belongs to (6:25-6:59 -> 6:30 am,
// 14:25-14:59 -> 2:30 pm), or null for any other time.
function reportTimeFor(local: LocalTime): (typeof REPORT_TIMES)[number] | null {
  for (const t of REPORT_TIMES) {
    if (local.hour === t.hour && local.minute >= WINDOW_START_MINUTE) return t;
  }
  return null;
}

// "11:05 am", "2:40 pm": only used in a test's subject.
function clockLabel(local: LocalTime): string {
  const hour12 = local.hour % 12 === 0 ? 12 : local.hour % 12;
  const minutes = String(local.minute).padStart(2, "0");
  return hour12 + ":" + minutes + (local.hour < 12 ? " am" : " pm");
}

// ---------------------------------------------------------------------
// Building the report
// ---------------------------------------------------------------------
// What's in it:
//   * At the top, one warning per list (Kitchen, Front of house) that
//     has no save in `counts` in the last 12 hours.
//   * Sections Kitchen, Front of house, Shared, in that order. Each
//     shows its Out items, then its Low items, in shelf order, one line
//     each: "Whole Milk · 1 gallon · updated 3 h ago". The count is only
//     there for counted items ("Not counted yet" if never counted).
//     A section with nothing shows "Nothing Out or Low".
//   * The subject: "Inventory 6:30 am: 3 Out, 7 Low".
//   * At the bottom, the Dashboard link (if DASHBOARD_URL is set) and
//     "Sent by On The Fly Systems".
async function buildReport(db: Db, timeLabel: string): Promise<Report> {
  const items = await outAndLowItems(db);
  const warnings = await missedWalkWarnings(db);
  const now = Date.now();

  const outCount = items.filter((i) => i.status === "out").length;
  const lowCount = items.filter((i) => i.status === "low").length;
  const subject = "Inventory " + timeLabel + ": " + outCount + " Out, " + lowCount + " Low";

  // The sections: each with its Out and Low lines (plain text; the HTML
  // version escapes them below). An area this function doesn't know
  // (shouldn't happen: items only allow the three) gets its own section.
  const known = SECTIONS.map((s) => s.area);
  const otherAreas = [...new Set(items.map((i) => i.area).filter((a) => !known.includes(a)))];
  const sections = [...SECTIONS, ...otherAreas.map((a) => ({ area: a, name: a }))].map((s) => {
    const inSection = items.filter((i) => i.area === s.area);
    return {
      name: s.name,
      out: inSection.filter((i) => i.status === "out").map((i) => itemLine(i, now)),
      low: inSection.filter((i) => i.status === "low").map((i) => itemLine(i, now)),
    };
  });

  const dashboardUrl = Deno.env.get("DASHBOARD_URL")?.trim() || null;

  // The plain-text version.
  const text: string[] = [subject, ""];
  for (const w of warnings) text.push("! " + w);
  if (warnings.length) text.push("");
  for (const s of sections) {
    text.push(s.name.toUpperCase());
    if (s.out.length === 0 && s.low.length === 0) {
      text.push("Nothing Out or Low");
    } else {
      if (s.out.length) text.push("Out:", ...s.out.map((l) => "- " + l));
      if (s.low.length) text.push("Low:", ...s.low.map((l) => "- " + l));
    }
    text.push("");
  }
  if (dashboardUrl) text.push("Dashboard: " + dashboardUrl);
  text.push("Sent by On The Fly Systems");

  // The HTML version: black on white, one column, large enough to read
  // on a phone. Styles are inline because many email apps drop <style>.
  const font = "font-family: Arial, Helvetica, sans-serif; color: #000;";
  const html: string[] = [
    '<!DOCTYPE html><html><head><meta charset="utf-8">',
    '<meta name="viewport" content="width=device-width, initial-scale=1">',
    "<title>" + escapeHtml(subject) + "</title></head>",
    '<body style="margin: 0; padding: 16px; background: #fff; ' + font + '">',
    '<div style="max-width: 600px; margin: 0 auto; font-size: 16px; line-height: 1.5;">',
    '<h1 style="font-size: 22px; margin: 0 0 12px;">' + escapeHtml(subject) + "</h1>",
  ];
  for (const w of warnings) {
    html.push(
      '<p style="margin: 0 0 12px; padding: 8px 12px; border: 2px solid #000; font-weight: bold;">' +
        escapeHtml(w) + "</p>",
    );
  }
  for (const s of sections) {
    html.push(
      '<h2 style="font-size: 19px; margin: 24px 0 4px; border-bottom: 1px solid #000;">' +
        escapeHtml(s.name) + "</h2>",
    );
    if (s.out.length === 0 && s.low.length === 0) {
      html.push('<p style="margin: 4px 0;">Nothing Out or Low</p>');
      continue;
    }
    if (s.out.length) html.push(htmlGroup("Out", s.out));
    if (s.low.length) html.push(htmlGroup("Low", s.low));
  }
  html.push('<p style="margin: 32px 0 0; font-size: 14px;">');
  if (dashboardUrl) {
    html.push(
      '<a href="' + escapeHtml(dashboardUrl) + '" style="color: #000;">Open the Dashboard</a><br>',
    );
  }
  html.push("Sent by On The Fly Systems</p></div></body></html>");

  return { subject, html: html.join("\n"), text: text.join("\n"), outCount, lowCount };
}

// One "Out" or "Low" group in the HTML: a small heading and a list.
function htmlGroup(title: string, lines: string[]): string {
  return '<h3 style="font-size: 16px; margin: 12px 0 4px;">' + title + "</h3>" +
    '<ul style="margin: 0; padding-left: 20px;">' +
    lines.map((l) => '<li style="margin: 0 0 4px;">' + escapeHtml(l) + "</li>").join("") +
    "</ul>";
}

// One item's line: "Whole Milk · 1 gallon · updated 3 h ago", or for a
// tapped item "Napkins · updated 3 h ago".
function itemLine(item: Item, now: number): string {
  const parts = [item.name];
  if (item.tracking === "count") parts.push(countText(item));
  parts.push("updated " + ageText(item.updated_at, now));
  return parts.join(" · ");
}

// A counted item's count, with the same unit rule as the app (unitLabel
// in script.js): the unit as stored for 1 ("1 gallon"), otherwise the
// plural, "es" after s, x, ch or sh ("0 boxes"), "s" otherwise
// ("3 gallons"). No unit: just the number. Never counted: "Not counted
// yet".
function countText(item: Item): string {
  if (item.quantity === null || item.quantity === undefined) return "Not counted yet";
  const unit = item.unit?.trim();
  if (!unit) return String(item.quantity);
  if (item.quantity === 1) return "1 " + unit;
  const plural = /(s|x|ch|sh)$/i.test(unit) ? unit + "es" : unit + "s";
  return item.quantity + " " + plural;
}

// How long ago an item was last saved: "just now", "25 min ago",
// "3 h ago", "2 d ago" (like the app's "15m ago", with spaces).
function ageText(isoTime: string, now: number): string {
  const minutes = Math.floor((now - new Date(isoTime).getTime()) / 60000);
  if (minutes < 1) return "just now";
  if (minutes < 60) return minutes + " min ago";
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return hours + " h ago";
  return Math.floor(hours / 24) + " d ago";
}

// ---------------------------------------------------------------------
// Database helpers
// ---------------------------------------------------------------------

// Every active item that's Out or Low, by list and shelf order.
async function outAndLowItems(db: Db): Promise<Item[]> {
  const { data, error } = await db
    .from("items")
    .select("name, area, sort_order, status, tracking, quantity, unit, updated_at")
    .eq("active", true)
    .in("status", ["out", "low"])
    .order("area", { ascending: true })
    .order("sort_order", { ascending: true });
  if (error) throw new Error("reading items: " + error.message);
  return (data ?? []) as Item[];
}

// "No walk saved on the Kitchen list in the last 12 hours." for each
// list with no row in `counts` (a count or a tap from that list) in the
// last 12 hours.
async function missedWalkWarnings(db: Db): Promise<string[]> {
  const since = new Date(Date.now() - MISSED_WALK_HOURS * 60 * 60 * 1000).toISOString();
  const warnings: string[] = [];
  for (const list of WALK_LISTS) {
    const { count, error } = await db
      .from("counts")
      .select("id", { count: "exact", head: true })
      .eq("area", list.area)
      .gte("created_at", since);
    if (error) throw new Error("reading counts: " + error.message);
    if ((count ?? 0) === 0) {
      warnings.push(
        "No walk saved on the " + list.name + " list in the last " + MISSED_WALK_HOURS + " hours.",
      );
    }
  }
  return warnings;
}

// Everyone who gets the report: active, email_reports on, and an email.
async function emailRecipients(db: Db): Promise<EmailRecipient[]> {
  const { data, error } = await db
    .from("notification_recipients")
    .select("id, email")
    .eq("active", true)
    .eq("email_reports", true)
    .not("email", "is", null)
    .order("id", { ascending: true });
  if (error) throw new Error("reading notification_recipients: " + error.message);
  // An empty email ('') is skipped too.
  return ((data ?? []) as EmailRecipient[]).filter((r) => r.email.trim() !== "");
}

// Writes how the run went on its report_runs row. A failed write is
// reported in the function's logs; the emails have gone out either way.
async function finishRun(
  db: Db,
  runId: number,
  sentTo: number,
  error: string | null,
): Promise<void> {
  const { error: updateError } = await db
    .from("report_runs")
    .update({ sent_to: sentTo, error })
    .eq("id", runId);
  if (updateError) console.error("updating report_runs " + runId + ":", updateError.message);
}

// ---------------------------------------------------------------------
// Resend
// ---------------------------------------------------------------------
// One email, with Resend's REST API (plain fetch, no library). Resend
// answers 200 with the email's id when it has accepted it; anything
// else has a message (e.g. "422: The `to` field is invalid"). Delivery
// itself shows in Resend -> Emails.
async function sendEmail(
  to: string,
  subject: string,
  report: Report,
): Promise<{ ok: boolean; error?: string }> {
  const apiKey = requireEnv("RESEND_API_KEY");
  const from = Deno.env.get("REPORT_FROM")?.trim() || DEFAULT_FROM;

  try {
    const res = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        "Authorization": "Bearer " + apiKey,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({ from, to: [to], subject, html: report.html, text: report.text }),
    });
    const data = await res.json().catch(() => ({}));
    if (res.ok && typeof data.id === "string") return { ok: true };
    return { ok: false, error: "Resend " + res.status + ": " + (data.message ?? "no message") };
  } catch (err) {
    // Couldn't reach Resend at all.
    return {
      ok: false,
      error: "Resend unreachable: " + (err instanceof Error ? err.message : String(err)),
    };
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

// A rough check: something@something.something, no spaces.
function looksLikeEmail(value: string): boolean {
  return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value.trim());
}

// Item names go into the HTML as text, never as tags.
function escapeHtml(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

function pause(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

function json(data: unknown, status = 200): Response {
  return new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}
