// =====================================================================
// Cafe Inventory - manage.js  (Package 2, issue #72)
// The manager page: where Colin and JT manage the item list.
//
// It has its OWN sign-in, with an email and a password, kept apart from
// the staff app's anonymous sign-in (different storage key, section 1),
// so on one phone the staff app stays the same staff phone before and
// after a manager signs in and out. This page never signs in
// anonymously.
//
// Screens, one at a time:
//   sign-in   email + password. Also where anyone who isn't a manager
//             ends up (they're signed out at once).
//   list      the active items of one list (Kitchen, Front of house or
//             Shared), by category, in the staff app's order.
// Adding and editing items (#73), moving, archiving and restoring (#74)
// come next; until then those buttons say "Coming in the next issue".
// =====================================================================

// ---------------------------------------------------------------------
// 0. Settings
// ---------------------------------------------------------------------
// The same project and PUBLISHABLE key as script.js. Safe in front-end
// code: what anyone can do is limited by the database rules (sql/14:
// only managers can add or change items). NEVER put a secret key
// (sb_secret_...) here.
const SUPABASE_URL = "https://kcwyjigynawdaaxozlpx.supabase.co";
const SUPABASE_PUBLISHABLE_KEY = "sb_publishable_MHFAislgYRdCkLn1RyTRSA_KkVy0jUK";

// Where this page keeps its sign-in in the browser. The staff app uses
// Supabase's default key, so the two never share or overwrite a session.
const SESSION_STORAGE_KEY = "cafe-inventory-manager";

// Loads give up after 15 seconds, like the staff app, so a dead
// connection ends in a clear message instead of "Loading..." forever.
const LOAD_TIMEOUT_MS = 15 * 1000;

// The category that always comes first, as on the staff app (#71).
const SEASONAL_CATEGORY = "Seasonal / Special";

// The three lists, in tab order. `area` is the value in the database.
const AREAS = [
  { area: "kitchen", label: "Kitchen" },
  { area: "foh", label: "Front of house" },
  { area: "shared", label: "Shared" },
];

// The words on screen, in one place.
const TEXT = {
  signInTitle: "Manager sign in",
  listTitle: "Manage items",
  signingIn: "Signing in…",          // "Signing in…"
  signingOut: "Signing out…",
  emptyFields: "Enter your email and password.",
  wrongPassword: "That email and password don't match. Try again, or text Carlos.",
  noConnection: "Couldn't reach the server. Check the Wi-Fi and try again.",
  notManager: "This account isn't set up as a manager. Text Carlos.",
  signInAgain: "Please sign in again.",
  signInFailed: "Couldn't sign in. Try again, or text Carlos.",
  loadFailed: "Couldn't load the items.",
  noItems: "No items on this list yet.",
  comingSoon: "Coming in the next issue.",
};

// ---------------------------------------------------------------------
// 0b. The cafe's heading font (same as script.js, section 0b)
// ---------------------------------------------------------------------
// The title, the tabs and the category bands switch to Josefin Sans
// capitals only once the font has arrived; if Google Fonts is blocked,
// they simply keep the normal font.
if (document.fonts) {
  document.fonts
    .load('700 1em "Josefin Sans"')
    .then((faces) => {
      if (faces.length > 0) document.documentElement.classList.add("heading-font");
    })
    .catch(() => {});
}

// ---------------------------------------------------------------------
// 1. Connect to Supabase, with this page's own sign-in
// ---------------------------------------------------------------------
// persistSession: stay signed in after closing the page (until Sign out).
// autoRefreshToken: renew the sign-in quietly while the page is open.
const db = supabase.createClient(SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, {
  auth: {
    storageKey: SESSION_STORAGE_KEY,
    persistSession: true,
    autoRefreshToken: true,
  },
});

// ---------------------------------------------------------------------
// 2. The page's parts, and switching screens
// ---------------------------------------------------------------------
const titleEl = document.querySelector("h1");
const signInScreen = document.getElementById("sign-in-screen");
const listScreen = document.getElementById("list-screen");
const busyMessage = document.getElementById("busy-message");

const signInForm = document.getElementById("sign-in-form");
const emailInput = document.getElementById("email");
const passwordInput = document.getElementById("password");
const signInButton = document.getElementById("sign-in-button");
const signInMessage = document.getElementById("sign-in-message");

const signedInAs = document.getElementById("signed-in-as");
const addItemButton = document.getElementById("add-item-button");
const listNotice = document.getElementById("list-notice");
const listEl = document.getElementById("manage-list");
const archivedLink = document.getElementById("archived-link");
const signOutButton = document.getElementById("sign-out-button");

// Shows one screen: "sign-in", "list" or "busy" ("Loading...").
// The big title changes with it.
function showScreen(name, busyText = "Loading...") {
  signInScreen.hidden = name !== "sign-in";
  listScreen.hidden = name !== "list";
  busyMessage.hidden = name !== "busy";
  busyMessage.textContent = busyText;
  if (name === "sign-in") titleEl.textContent = TEXT.signInTitle;
  if (name === "list") titleEl.textContent = TEXT.listTitle;
}

// The Sign in screen, with a message on it (or none).
function showSignIn(message = "") {
  setSignInMessage(message);
  signInButton.disabled = false;
  signInButton.textContent = "Sign in";
  showScreen("sign-in");
}

function setSignInMessage(text) {
  signInMessage.textContent = text;
  signInMessage.hidden = text === "";
}

// ---------------------------------------------------------------------
// 3. "Back to the inventory"
// ---------------------------------------------------------------------
// Goes back to the staff list this person came from (kitchen or front of
// house) when they came from this site, otherwise to index.html (the
// kitchen list).
function backAddress() {
  try {
    const from = new URL(document.referrer);
    if (from.origin === location.origin && !from.pathname.endsWith("manage.html")) {
      return from.pathname + from.search;
    }
  } catch {
    // No referrer (typed address, bookmark): use the default below.
  }
  return "index.html";
}

for (const link of document.querySelectorAll(".back-to-inventory")) {
  link.href = backAddress();
}

// ---------------------------------------------------------------------
// 4. Understanding errors
// ---------------------------------------------------------------------
// No answer at all: offline, a timeout, a dropped connection. (Safari
// says "Load failed", Chrome "Failed to fetch", Firefox
// "NetworkError..."; the sign-in library calls it
// AuthRetryableFetchError.)
function isNetworkError(err) {
  if (!err) return false;
  const name = String(err.name ?? "");
  const message = String(err.message ?? "");
  return (
    /^(TimeoutError|AbortError|TypeError|AuthRetryableFetchError)$/.test(name) ||
    /^(TimeoutError|AbortError|TypeError)\b|load failed|failed to fetch|networkerror/i.test(message)
  );
}

// The sign-in has expired or was refused (HTTP 401, or Supabase's
// "JWT expired" / "no session" codes).
function isSignedOutError(err) {
  if (!err) return false;
  return (
    err.status === 401 ||
    err.code === "PGRST301" ||
    err.code === "PGRST303" ||
    err.name === "AuthSessionMissingError"
  );
}

// Waits for `promise`, but fails with a "TimeoutError" after `ms`.
// (Used for sign-in, which can't be given a time limit directly.)
function withTimeout(promise, ms) {
  let timer;
  const timeout = new Promise((resolve, reject) => {
    timer = setTimeout(() => {
      const err = new Error(`Gave up waiting after ${ms / 1000}s`);
      err.name = "TimeoutError";
      reject(err);
    }, ms);
  });
  return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
}

// A database request: throws its error (with the HTTP status kept on
// it) or returns its data.
async function request(query) {
  const { data, error, status } = await query.abortSignal(AbortSignal.timeout(LOAD_TIMEOUT_MS));
  if (error) {
    error.status = status;
    throw error;
  }
  return data;
}

// ---------------------------------------------------------------------
// 5. Sign in
// ---------------------------------------------------------------------
signInForm.addEventListener("submit", async (event) => {
  event.preventDefault(); // the page handles it; no page reload

  const email = emailInput.value.trim();
  const password = passwordInput.value;
  if (email === "" || password === "") {
    setSignInMessage(TEXT.emptyFields);
    (email === "" ? emailInput : passwordInput).focus();
    return;
  }

  setSignInMessage("");
  signInButton.disabled = true;
  signInButton.textContent = TEXT.signingIn;

  try {
    const { error } = await withTimeout(
      db.auth.signInWithPassword({ email, password }),
      LOAD_TIMEOUT_MS,
    );
    if (error) throw error;

    // Signed in. Only managers may stay: anyone else is signed out at
    // once (a staff member who found the Manager link, a test account).
    const isManager = await request(db.rpc("is_manager"));
    if (isManager !== true) {
      await signOutQuietly();
      showSignIn(TEXT.notManager);
      return;
    }

    passwordInput.value = ""; // don't leave the password in the form
    setSignInMessage("");
    await openList({ alreadyChecked: true });
  } catch (err) {
    console.error("Sign-in failed:", err);
    // If it failed after the sign-in itself worked (e.g. the manager
    // check timed out), don't leave a half-finished sign-in behind.
    await signOutQuietly();
    showSignIn(signInErrorText(err));
  } finally {
    signInButton.disabled = false;
    signInButton.textContent = "Sign in";
  }
});

// The plain-words message for a failed sign-in.
function signInErrorText(err) {
  if (isNetworkError(err)) return TEXT.noConnection;
  // Supabase answers a wrong email or password with
  // "invalid_credentials" (HTTP 400, "Invalid login credentials").
  if (err?.code === "invalid_credentials" || /invalid login credentials/i.test(String(err?.message))) {
    return TEXT.wrongPassword;
  }
  return TEXT.signInFailed;
}

// While this page signs out on purpose, the "signed out" event (section
// 6) shouldn't show "Please sign in again": the code that signed out
// shows its own message.
let signingOut = false;

// Signs out; if the server can't be reached, at least forgets the
// sign-in on this phone. Never fails.
async function signOutQuietly() {
  signingOut = true;
  try {
    const { error } = await db.auth.signOut();
    if (error) await db.auth.signOut({ scope: "local" });
  } catch {
    try {
      await db.auth.signOut({ scope: "local" });
    } catch {
      // Nothing more to do.
    }
  } finally {
    signingOut = false;
  }
}

// ---------------------------------------------------------------------
// 6. Sign out
// ---------------------------------------------------------------------
signOutButton.addEventListener("click", async () => {
  showScreen("busy", TEXT.signingOut);
  await signOutQuietly();
  allItems = [];
  listEl.replaceChildren();
  emailInput.value = "";
  showSignIn();
});

// If the sign-in ends some other way (it expired and couldn't be
// renewed, or Sign out was tapped in another tab), go back to Sign in.
db.auth.onAuthStateChange((event) => {
  if (event === "SIGNED_OUT" && !signingOut && !listScreen.hidden) {
    showSignIn(TEXT.signInAgain);
  }
});

// ---------------------------------------------------------------------
// 7. The item list
// ---------------------------------------------------------------------
// All active items of all three lists, loaded together; the tabs only
// choose which ones to show (no new load when switching tabs).
let allItems = [];

// The tab that's open. A manager who came from the front-of-house list
// starts on Front of house; everyone else on Kitchen.
let currentArea = /[?&]area=foh\b/i.test(document.referrer) ? "foh" : "kitchen";

// Shows the list screen and loads it: checks the account is still a
// manager (unless sign-in just did), reads the manager's name and the
// items. A failed load shows "Couldn't load the items." and Try again.
//   alreadyChecked: sign-in just ran is_manager, skip it here.
let listLoadNumber = 0;

async function openList({ alreadyChecked = false } = {}) {
  const thisLoad = ++listLoadNumber;
  showScreen("list");
  hideNotice();
  selectTab(currentArea);
  showMessage(listEl, "Loading...");

  try {
    const { data: sessionData } = await db.auth.getSession();
    const user = sessionData.session?.user;
    if (!user) {
      showSignIn(TEXT.signInAgain);
      return;
    }

    const [isManager, managerRow, items] = await Promise.all([
      alreadyChecked ? true : request(db.rpc("is_manager")),
      request(db.from("managers").select("name").eq("user_id", user.id).maybeSingle()),
      request(
        db
          .from("items")
          .select("id, name, area, category, sort_order, unit, low_at, tracking")
          .eq("active", true)
          .order("sort_order", { ascending: true })
          .order("id", { ascending: true }),
      ),
    ]);
    if (thisLoad !== listLoadNumber) return; // a newer load is coming

    if (isManager !== true) {
      // No longer a manager (Carlos removed the row): out.
      await signOutQuietly();
      showSignIn(TEXT.notManager);
      return;
    }

    signedInAs.textContent = `Signed in as ${managerRow?.name ?? user.email}`;
    allItems = items;
    renderList();
  } catch (err) {
    console.error("Could not load the items:", err);
    if (thisLoad !== listLoadNumber) return;
    if (isSignedOutError(err)) {
      await signOutQuietly();
      showSignIn(TEXT.signInAgain);
      return;
    }
    showLoadError();
  }
}

// "Couldn't load the items." and a Try again button, in place of the list.
function showLoadError() {
  const box = document.createElement("div");
  box.className = "load-error";
  const p = document.createElement("p");
  p.className = "message";
  p.textContent = TEXT.loadFailed;
  const button = document.createElement("button");
  button.type = "button";
  button.className = "retry-button";
  button.textContent = "Try again";
  button.addEventListener("click", () => openList());
  box.append(p, button);
  listEl.replaceChildren(box);
}

function showMessage(container, text) {
  const p = document.createElement("p");
  p.className = "message";
  p.textContent = text;
  container.replaceChildren(p);
}

// Items of one category stay together; categories come in shelf order
// (the order of their first item), with "Seasonal / Special" moved to
// the front. The same rule as the staff app's groupByCategory (#71).
function groupByCategory(items) {
  const groups = new Map();
  for (const item of items) {
    if (!groups.has(item.category)) groups.set(item.category, []);
    groups.get(item.category).push(item);
  }
  if (!groups.has(SEASONAL_CATEGORY)) return groups;
  const seasonalFirst = new Map([[SEASONAL_CATEGORY, groups.get(SEASONAL_CATEGORY)]]);
  for (const [category, categoryItems] of groups) {
    if (category !== SEASONAL_CATEGORY) seasonalFirst.set(category, categoryItems);
  }
  return seasonalFirst;
}

// Draws the open tab's items: a black band per category, then one
// button per item. Built with createElement + textContent (never
// innerHTML), so an item name can't be treated as HTML.
//   <section class="category manage-category">
//     <h2>Dairy (6)</h2>
//     <ul><li><button class="manage-row" data-id="...">
//       <span class="manage-row-name">Whole Milk</span>
//       <span class="manage-row-details">gallon · Low at 1 · Counted</span>
//     </button></li>...</ul>
//   </section>
function renderList() {
  const items = allItems.filter((item) => item.area === currentArea);
  if (items.length === 0) {
    showMessage(listEl, TEXT.noItems);
    return;
  }

  const sections = [];
  for (const [category, categoryItems] of groupByCategory(items)) {
    const section = document.createElement("section");
    section.className = "category manage-category";

    const heading = document.createElement("h2");
    heading.textContent = `${category} (${categoryItems.length})`;
    section.appendChild(heading);

    const ul = document.createElement("ul");
    for (const item of categoryItems) {
      const li = document.createElement("li");
      const button = document.createElement("button");
      button.type = "button";
      button.className = "manage-row";
      button.dataset.id = String(item.id);

      const name = document.createElement("span");
      name.className = "manage-row-name";
      name.textContent = item.name;

      const details = document.createElement("span");
      details.className = "manage-row-details";
      details.textContent = rowDetails(item);

      button.append(name, details);
      li.appendChild(button);
      ul.appendChild(li);
    }
    section.appendChild(ul);
    sections.push(section);
  }
  listEl.replaceChildren(...sections);
}

// The second line of a row: the unit (or "No unit"), the Low line for a
// counted item, and Counted / Tapped. E.g.
//   "gallon · Low at 1 · Counted"     "No unit · Tapped"
function rowDetails(item) {
  const parts = [item.unit ? item.unit : "No unit"];
  if (item.tracking === "count") {
    parts.push(`Low at ${item.low_at}`);
    parts.push("Counted");
  } else {
    parts.push("Tapped");
  }
  return parts.join(" · "); // " · " (middle dot)
}

// ---------------------------------------------------------------------
// 8. Tabs: Kitchen, Front of house, Shared
// ---------------------------------------------------------------------
const tabButtons = document.querySelectorAll(".tabs .tab");

function selectTab(area) {
  currentArea = area;
  for (const tab of tabButtons) {
    tab.setAttribute("aria-selected", String(tab.dataset.area === area));
  }
}

for (const tab of tabButtons) {
  tab.addEventListener("click", () => {
    if (tab.dataset.area === currentArea) return;
    selectTab(tab.dataset.area);
    hideNotice();
    if (allItems.length > 0) renderList();
  });
}

// ---------------------------------------------------------------------
// 9. Not built yet: Add item, editing a row, Archived items
// ---------------------------------------------------------------------
// Each says "Coming in the next issue." right under what was tapped, so
// it's seen without scrolling. (#73 builds Add / Edit, #74 Archived.)
function showNotice(text, afterEl) {
  listNotice.textContent = text;
  listNotice.hidden = false;
  afterEl.after(listNotice);
}

function hideNotice() {
  listNotice.hidden = true;
}

addItemButton.addEventListener("click", () => showNotice(TEXT.comingSoon, addItemButton));

listEl.addEventListener("click", (event) => {
  const row = event.target.closest(".manage-row");
  if (row) showNotice(TEXT.comingSoon, row);
});

archivedLink.addEventListener("click", (event) => {
  event.preventDefault();
  showNotice(TEXT.comingSoon, archivedLink);
});

// ---------------------------------------------------------------------
// 10. Start
// ---------------------------------------------------------------------
// A saved sign-in goes straight to the list (openList checks it's still
// a manager); no saved sign-in shows Sign in.
async function start() {
  showScreen("busy");
  try {
    const { data } = await db.auth.getSession();
    if (data.session) {
      await openList();
    } else {
      showSignIn();
    }
  } catch (err) {
    console.error("Could not read the saved sign-in:", err);
    showSignIn();
  }
}

start();
