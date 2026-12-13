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
//   form      add an item, or change one (#73, section 11).
// Moving, archiving and restoring (#74) come next; until then Archived
// items says "Coming in the next issue".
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
  // The item form (#73)
  addTitle: "Add item",
  editTitle: "Edit item",
  saving: "Saving\u2026",                 // "Saving…"
  saved: "Saved",
  didntSave: "Didn't save. Check the Wi-Fi and try again.",
  cantChange: "This account can't make changes. Text Carlos.",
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
const formScreen = document.getElementById("form-screen");

// Shows one screen: "sign-in", "list", "form" or "busy" ("Loading...").
// The big title changes with it (the form sets its own: Add / Edit item).
function showScreen(name, busyText = "Loading...") {
  signInScreen.hidden = name !== "sign-in";
  listScreen.hidden = name !== "list";
  formScreen.hidden = name !== "form";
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
  if (event === "SIGNED_OUT" && !signingOut && (!listScreen.hidden || !formScreen.hidden)) {
    showSignIn(TEXT.signInAgain);
  }
});

// ---------------------------------------------------------------------
// 7. The item list
// ---------------------------------------------------------------------
// Every item of all three lists, loaded together; the tabs only choose
// which ones to show (no new load when switching tabs). Archived items
// (active = false) are loaded too but never listed here: the item form
// needs them, to refuse a name an archived item already has and to
// number new items after them (#73).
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
          .select("id, name, area, category, sort_order, unit, low_at, tracking, quantity, active")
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
  const items = allItems.filter((item) => item.active && item.area === currentArea);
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
// 9. Notes under a row or button; Archived items (not built yet)
// ---------------------------------------------------------------------
// A short note right under what it's about, so it's seen without
// scrolling: "Saved" under an item after the form saved it (#73), and
// "Coming in the next issue." under Archived items (#74 builds it).
function showNotice(text, afterEl) {
  listNotice.textContent = text;
  listNotice.hidden = false;
  afterEl.after(listNotice);
}

function hideNotice() {
  listNotice.hidden = true;
}

// "Add item" opens an empty form; tapping an item opens it filled in.
addItemButton.addEventListener("click", () => openForm(null));

listEl.addEventListener("click", (event) => {
  const row = event.target.closest(".manage-row");
  if (!row) return;
  const item = allItems.find((i) => String(i.id) === row.dataset.id);
  if (item) openForm(item);
});

archivedLink.addEventListener("click", (event) => {
  event.preventDefault();
  showNotice(TEXT.comingSoon, archivedLink);
});

// ---------------------------------------------------------------------
// 11. The item form: Add item and Edit item (#73)
// ---------------------------------------------------------------------
// One form for both. "Add item" opens it empty (on the open tab's
// list); tapping an item opens it filled in. Fields, in order:
//   Name, List (Kitchen / Front of house / Both), Category, Counted or
//   tapped, Unit (optional), Low line (counted items only).
// Save sends the item to the database FIRST and only then updates the
// page. It never sends status, quantity, updated_at or active: those
// change only through counts (and archiving, #74).
//
// The database (sql/14) only accepts these changes from a manager, and
// its triggers do the rest: switching an item to Tapped clears its
// count, and a new Low line works out Out / Low / Good again from the
// count without changing the time. Every add and change is logged in
// item_changes with the manager's id.

// The select's value for "Add new category…" (no real category is
// called this).
const NEW_CATEGORY = "__new__";
const MAX_NAME_LENGTH = 60;
const MAX_CATEGORY_LENGTH = 40;
const MAX_UNIT_LENGTH = 30;

// The columns the list needs, read back after every save.
const ITEM_COLUMNS = "id, name, area, category, sort_order, unit, low_at, tracking, quantity, active";

const itemForm = document.getElementById("item-form");
const itemFieldset = document.getElementById("item-fieldset");
const nameInput = document.getElementById("item-name");
const categorySelect = document.getElementById("item-category");
const newCategoryBox = document.getElementById("new-category-box");
const newCategoryInput = document.getElementById("item-new-category");
const newCategoryPreview = document.getElementById("new-category-preview");
const trackingWarning = document.getElementById("tracking-warning");
const unitInput = document.getElementById("item-unit");
const unitPreview = document.getElementById("unit-preview");
const lowAtField = document.getElementById("low-at-field");
const lowAtInput = document.getElementById("item-low-at");
const lowAtHelp = document.getElementById("low-at-help");
const lowAtEditHelp = document.getElementById("low-at-edit-help");
const formMessage = document.getElementById("form-message");
const saveButton = document.getElementById("save-button");
const cancelButton = document.getElementById("cancel-button");
const discardBox = document.getElementById("discard-box");

// The item being changed, or null while adding a new one.
let editing = null;
// The form exactly as it was opened, to tell whether anything changed
// (Cancel then asks before throwing changes away).
let startValues = null;
// Where the list was scrolled to, so Cancel goes back to the same place.
let listScrollY = 0;
let saving = false;

// --- Small helpers -----------------------------------------------------

// "  Whole   Milk " -> "Whole Milk"
function tidySpaces(text) {
  return text.trim().replace(/\s+/g, " ");
}

// A new category's name: tidy spaces, then a capital at the start of
// each word, keeping the rest as typed:
//   "frozen desserts" -> "Frozen Desserts", "BBQ sauce" -> "BBQ Sauce",
//   "dry goods / snacks" -> "Dry Goods / Snacks"
function capitalizeWords(text) {
  return tidySpaces(text)
    .split(" ")
    .map((word) => word.charAt(0).toUpperCase() + word.slice(1))
    .join(" ");
}

// A copy of unitLabel() from script.js (section 5c), the same rule, so
// the preview says exactly what the staff app will: the unit as typed
// for 1, otherwise its plural (+es after s, x, ch, sh; +s otherwise).
function unitLabel(unit, quantity) {
  if (!unit) return "";
  if (quantity === 1) return unit;
  return /(s|x|ch|sh)$/i.test(unit) ? `${unit}es` : `${unit}s`;
}

// The unit is saved for 1 ("quart"); the staff app adds the plural
// itself. So a unit typed as a plural is saved as its singular, or the
// staff app would show "3 quartses":
//   "quarts" -> "quart", "bags" -> "bag", "cases" -> "case",
//   "boxes" -> "box", "glasses" -> "glass", "inches" -> "inch",
//   "dishes" -> "dish"
// Left as typed: words ending in ss, us or is ("glass", "bus"), and
// anything of 2 letters or less ("lbs" -> "lb" still works).
function singularUnit(unit) {
  if (unit.length <= 2) return unit;
  if (/(ss|x|ch|sh)es$/i.test(unit)) return unit.slice(0, -2);
  if (/[^sui]s$/i.test(unit)) return unit.slice(0, -1);
  return unit;
}

function radioValue(name) {
  return itemForm.querySelector(`input[name="${name}"]:checked`)?.value ?? "";
}

function setRadio(name, value) {
  for (const input of itemForm.querySelectorAll(`input[name="${name}"]`)) {
    input.checked = input.value === value;
  }
}

// The categories offered for a list: those of its active items, in shelf
// order, with "Seasonal / Special" first (always offered, even with no
// items in it yet).
function categoriesFor(area) {
  const names = [...groupByCategory(allItems.filter((i) => i.active && i.area === area)).keys()];
  return names.includes(SEASONAL_CATEGORY)
    ? names
    : [SEASONAL_CATEGORY, ...names];
}

// Fills the Category dropdown for a list, keeping `keep` chosen if that
// list has it (otherwise nothing is chosen).
function fillCategories(area, keep) {
  const options = [new Option(area ? "Choose a category" : "Choose a list first", "")];
  if (area) {
    for (const category of categoriesFor(area)) options.push(new Option(category, category));
    options.push(new Option("Add new category…", NEW_CATEGORY));
  }
  categorySelect.replaceChildren(...options);
  const values = options.map((o) => o.value);
  categorySelect.value = keep && values.includes(keep) ? keep : "";
}

// The category the form would save, or "" if none is chosen / typed.
// A typed new name that matches a category already on that list
// (ignoring capitals) uses the existing name, so "dairy" can't make a
// second Dairy.
function chosenCategory() {
  if (categorySelect.value !== NEW_CATEGORY) return categorySelect.value;
  const typed = capitalizeWords(newCategoryInput.value);
  if (typed === "") return "";
  const existing = categoriesFor(radioValue("item-area"))
    .find((c) => c.toLowerCase() === typed.toLowerCase());
  return existing ?? typed;
}

// The help line under the Low line, for the number typed:
//   2 -> "0 = Out. 1 to 2 = Low. 3 or more = Good."
//   1 -> "0 = Out. 1 = Low. 2 or more = Good."
//   0 -> "0 = Out. 1 or more = Good."
function lowAtHelpText(value) {
  if (!/^\d+$/.test(value.trim())) return "A whole number, 0 or more.";
  const n = Number(value);
  if (n === 0) return "0 = Out. 1 or more = Good.";
  if (n === 1) return "0 = Out. 1 = Low. 2 or more = Good.";
  return `0 = Out. 1 to ${n} = Low. ${n + 1} or more = Good.`;
}

// --- Showing the parts that depend on other fields -----------------------

function updateFormParts() {
  const tracking = radioValue("item-tracking");
  const counted = tracking === "count";

  // New category: the text box, and "Saves as: …".
  const addingCategory = categorySelect.value === NEW_CATEGORY;
  newCategoryBox.hidden = !addingCategory;
  const savesAs = addingCategory ? chosenCategory() : "";
  newCategoryPreview.hidden = savesAs === "";
  const alreadyThere = savesAs !== "" &&
    categoriesFor(radioValue("item-area")).includes(savesAs);
  newCategoryPreview.textContent = alreadyThere
    ? `Saves as: ${savesAs} (already on this list)`
    : `Saves as: ${savesAs}`;

  // Switching a counted item that has a count to Tapped clears the count.
  trackingWarning.hidden = !(
    editing &&
    editing.tracking === "count" &&
    editing.quantity !== null &&
    editing.quantity !== undefined &&
    tracking === "tap"
  );

  // Unit preview, as the staff app will show 3 of it (counted items).
  // A plural typed by mistake also says what will be saved.
  const typedUnit = tidySpaces(unitInput.value);
  const unit = singularUnit(typedUnit);
  unitPreview.hidden = !counted && unit === typedUnit;
  unitPreview.textContent = [
    unit !== typedUnit ? `Saves as: ${unit} (the unit for 1).` : "",
    counted ? `On the staff app: ${unit ? `3 ${unitLabel(unit, 3)}` : "3"}` : "",
  ].filter(Boolean).join(" ");

  // Low line: only for counted items.
  lowAtField.hidden = !counted;
  lowAtHelp.textContent = lowAtHelpText(lowAtInput.value);
  lowAtEditHelp.hidden = !editing;
}

// --- Messages next to fields --------------------------------------------

const FIELD_ERRORS = {
  name: { el: document.getElementById("item-name-error"), focus: () => nameInput },
  area: { el: document.getElementById("item-area-error"), focus: () => itemForm.querySelector('input[name="item-area"]') },
  category: {
    el: document.getElementById("item-category-error"),
    focus: () => (categorySelect.value === NEW_CATEGORY ? newCategoryInput : categorySelect),
  },
  tracking: { el: document.getElementById("item-tracking-error"), focus: () => itemForm.querySelector('input[name="item-tracking"]') },
  unit: { el: document.getElementById("item-unit-error"), focus: () => unitInput },
  lowAt: { el: document.getElementById("item-low-at-error"), focus: () => lowAtInput },
};

function setFieldError(field, text) {
  FIELD_ERRORS[field].el.textContent = text;
  FIELD_ERRORS[field].el.hidden = text === "";
}

function clearFormMessages() {
  for (const field of Object.keys(FIELD_ERRORS)) setFieldError(field, "");
  formMessage.hidden = true;
  formMessage.textContent = "";
  discardBox.hidden = true;
}

function showFormMessage(text) {
  formMessage.textContent = text;
  formMessage.hidden = false;
}

// --- Opening and closing the form ---------------------------------------

// The raw form, for "did anything change?".
function readForm() {
  return JSON.stringify([
    nameInput.value, radioValue("item-area"), categorySelect.value,
    newCategoryInput.value, radioValue("item-tracking"), unitInput.value, lowAtInput.value,
  ]);
}

// item: the item to change, or null to add a new one.
function openForm(item) {
  editing = item;
  listScrollY = window.scrollY;
  hideNotice();
  clearFormMessages();
  itemFieldset.disabled = false;
  saveButton.textContent = "Save";

  if (item) {
    nameInput.value = item.name;
    setRadio("item-area", item.area);
    fillCategories(item.area, item.category);
    setRadio("item-tracking", item.tracking);
    unitInput.value = item.unit ?? "";
    lowAtInput.value = String(item.low_at ?? 1);
  } else {
    // A new item starts on the open tab's list, with a Low line of 1.
    nameInput.value = "";
    setRadio("item-area", currentArea);
    fillCategories(currentArea, "");
    setRadio("item-tracking", "");
    unitInput.value = "";
    lowAtInput.value = "1";
  }
  newCategoryInput.value = "";
  updateFormParts();
  startValues = readForm();

  showScreen("form");
  titleEl.textContent = item ? TEXT.editTitle : TEXT.addTitle;
  window.scrollTo(0, 0);
  if (!item) nameInput.focus();
}

// Back to the list without saving, where it was.
function closeForm() {
  discardBox.hidden = true;
  showScreen("list");
  selectTab(currentArea);
  window.scrollTo(0, listScrollY);
}

// --- Reacting to the fields ---------------------------------------------

// A different list: its categories; the chosen one stays only if that
// list has it too (a typed new category stays as typed).
for (const input of itemForm.querySelectorAll('input[name="item-area"]')) {
  input.addEventListener("change", () => {
    const keep = categorySelect.value;
    fillCategories(input.value, keep);
    setFieldError("area", "");
    updateFormParts();
  });
}

for (const input of itemForm.querySelectorAll('input[name="item-tracking"]')) {
  input.addEventListener("change", () => {
    setFieldError("tracking", "");
    updateFormParts();
  });
}

categorySelect.addEventListener("change", () => {
  setFieldError("category", "");
  updateFormParts();
  if (categorySelect.value === NEW_CATEGORY) newCategoryInput.focus();
});

nameInput.addEventListener("input", () => setFieldError("name", ""));
newCategoryInput.addEventListener("input", () => {
  setFieldError("category", "");
  updateFormParts();
});
unitInput.addEventListener("input", () => {
  setFieldError("unit", "");
  updateFormParts();
});
lowAtInput.addEventListener("input", () => {
  setFieldError("lowAt", "");
  updateFormParts();
});

// --- Checking the form --------------------------------------------------

// Returns the values to save, or null after showing what's missing or
// wrong next to each field (and moving to the first one).
function checkForm() {
  clearFormMessages();
  const errors = {};

  const name = tidySpaces(nameInput.value);
  if (name === "") {
    errors.name = "Enter a name.";
  } else if (name.length > MAX_NAME_LENGTH) {
    errors.name = `${MAX_NAME_LENGTH} characters at most (this one has ${name.length}).`;
  } else {
    // No two items with the same name, ignoring capitals, on any list,
    // archived ones included.
    const other = allItems.find((i) =>
      (!editing || i.id !== editing.id) && i.name.toLowerCase() === name.toLowerCase());
    if (other) {
      errors.name = other.active
        ? `There's already an item called ${other.name}.`
        : `An archived item is called ${other.name}. Restore it from Archived items instead.`;
    }
  }

  const area = radioValue("item-area");
  if (area === "") errors.area = "Choose a list.";

  const category = chosenCategory();
  if (category === "") {
    errors.category = categorySelect.value === NEW_CATEGORY
      ? "Type the new category's name."
      : "Choose a category.";
  } else if (category.length > MAX_CATEGORY_LENGTH) {
    errors.category = `${MAX_CATEGORY_LENGTH} characters at most.`;
  }

  const tracking = radioValue("item-tracking");
  if (tracking === "") errors.tracking = "Choose Counted or Tapped.";

  const unit = singularUnit(tidySpaces(unitInput.value));
  if (unit.length > MAX_UNIT_LENGTH) errors.unit = `${MAX_UNIT_LENGTH} characters at most.`;

  let lowAt = null;
  if (tracking === "count") {
    if (!/^\d+$/.test(lowAtInput.value.trim())) {
      errors.lowAt = "Enter the Low line: a whole number, 0 or more.";
    } else {
      lowAt = Number(lowAtInput.value.trim());
    }
  }

  const fields = Object.keys(errors);
  if (fields.length > 0) {
    for (const field of fields) setFieldError(field, errors[field]);
    FIELD_ERRORS[fields[0]].focus().focus();
    return null;
  }
  return { name, area, category, tracking, unit: unit === "" ? null : unit, lowAt };
}

// Where a new item goes: the bottom of its category on that list (the
// highest sort_order there + 10). A new category goes after everything
// on the list (the list's highest + 10), so it shows as the last
// category. Archived items count too, so a restored item never shares a
// number. The item being changed doesn't count.
function bottomSortOrder(area, category) {
  const onList = allItems.filter((i) => i.area === area && (!editing || i.id !== editing.id));
  const inCategory = onList.filter((i) => i.category === category);
  const from = inCategory.length > 0 ? inCategory : onList;
  if (from.length === 0) return 10;
  return Math.max(...from.map((i) => i.sort_order)) + 10;
}

// What to send: every field for a new item; only what changed for an
// edit. Never status, quantity, updated_at or active.
function changesToSave(v) {
  if (!editing) {
    const row = {
      name: v.name,
      area: v.area,
      category: v.category,
      sort_order: bottomSortOrder(v.area, v.category),
      unit: v.unit,
      tracking: v.tracking,
    };
    if (v.tracking === "count") row.low_at = v.lowAt; // tapped: the default
    return row;
  }

  const changes = {};
  if (v.name !== editing.name) changes.name = v.name;
  if (v.area !== editing.area) changes.area = v.area;
  if (v.category !== editing.category) changes.category = v.category;
  // A new list or category moves the item to the bottom of its new
  // category.
  if ("area" in changes || "category" in changes) {
    changes.sort_order = bottomSortOrder(v.area, v.category);
  }
  if (v.unit !== (editing.unit ?? null)) changes.unit = v.unit;
  if (v.tracking !== editing.tracking) changes.tracking = v.tracking;
  if (v.tracking === "count" && v.lowAt !== editing.low_at) changes.low_at = v.lowAt;
  return changes;
}

// The database refused (not a manager, or the rule found no row to
// change), as opposed to a connection problem.
function isRefusedError(err) {
  return err?.code === "42501" || err?.code === "PGRST116" || err?.status === 403;
}

// --- Save -----------------------------------------------------------------

itemForm.addEventListener("submit", async (event) => {
  event.preventDefault();
  if (saving) return;

  const values = checkForm();
  if (!values) return;

  const changes = changesToSave(values);
  if (editing && Object.keys(changes).length === 0) {
    closeForm(); // nothing changed: nothing to save
    return;
  }

  saving = true;
  itemFieldset.disabled = true;
  saveButton.textContent = TEXT.saving;

  try {
    const query = editing
      ? db.from("items").update(changes).eq("id", editing.id)
      : db.from("items").insert(changes);
    const row = await request(query.select(ITEM_COLUMNS).single());

    // Saved. Now update the page: the item in its new state, on its
    // list's tab, with "Saved" under it.
    const at = allItems.findIndex((i) => i.id === row.id);
    if (at >= 0) allItems[at] = row;
    else allItems.push(row);
    // Back in shelf order (sort_order, then id), as loaded, so a moved
    // or new item shows where the staff app will put it.
    allItems.sort((a, b) =>
      a.sort_order - b.sort_order || (String(a.id) < String(b.id) ? -1 : String(a.id) > String(b.id) ? 1 : 0));

    currentArea = row.area;
    showScreen("list");
    selectTab(currentArea);
    renderList();
    const rowButton = listEl.querySelector(`.manage-row[data-id="${CSS.escape(String(row.id))}"]`);
    if (rowButton) {
      showNotice(TEXT.saved, rowButton);
      rowButton.scrollIntoView({ block: "center" });
    }
  } catch (err) {
    console.error("Could not save the item:", err);
    if (isSignedOutError(err)) {
      await signOutQuietly();
      showSignIn(TEXT.signInAgain);
      return;
    }
    // Stay on the form with everything kept.
    showFormMessage(isRefusedError(err) ? TEXT.cantChange : TEXT.didntSave);
  } finally {
    saving = false;
    itemFieldset.disabled = false;
    saveButton.textContent = "Save";
  }
});

// --- Cancel ---------------------------------------------------------------

// Nothing changed: straight back to the list. Something changed: ask
// first, right here ("Discard your changes?").
cancelButton.addEventListener("click", () => {
  if (saving) return;
  if (readForm() === startValues) {
    closeForm();
    return;
  }
  discardBox.hidden = false;
  discardBox.scrollIntoView({ block: "nearest" });
  document.getElementById("discard-button").focus();
});

document.getElementById("discard-button").addEventListener("click", closeForm);

document.getElementById("keep-editing-button").addEventListener("click", () => {
  discardBox.hidden = true;
  cancelButton.focus();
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
