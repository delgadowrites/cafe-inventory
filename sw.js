// =====================================================================
// Cafe Inventory - sw.js (the "service worker", issue #95)
// A small helper the browser keeps running beside the staff app. It
// saves a copy of the app's own files on the phone, so the app can still
// open when the connection drops. index.html is the only page that turns
// it on.
//
// NETWORK FIRST, ON PURPOSE. Every time the app opens, its files are
// asked for from the website, and the saved copy is used only when the
// website can't be reached. The other way round (saved copy first) would
// open a little faster, but staff could be stuck on old code after an
// update, and nobody would notice. Never change this to "cache first".
//
// COUNTS NEVER COME THROUGH HERE. This file only handles the app's own
// files, listed below. Supabase, the supabase-js library and the fonts
// are left to the browser, exactly as if this file didn't exist, so a
// save always goes to the network and "Didn't save, tap again" works as
// it always has.
// =====================================================================

// The name of the saved copies. The files inside are refreshed on every
// load, so a normal update to the app doesn't need a new name. Raise the
// number to throw away everything saved on every phone (for example when
// a file is renamed or removed).
const CACHE_PREFIX = "cafe-inventory-";
const CACHE_NAME = CACHE_PREFIX + "v1";

// Turns a name like "script.js" into its full address, next to this file.
const fullAddress = (path) => new URL(path, self.location).href;

// The page itself. Both lists are this one page (?area only tells it
// which list to show), so one saved copy opens either list.
const PAGE = fullAddress("./");

// What the app needs to open. Saved as soon as this file is installed.
const SHELL = [PAGE, fullAddress("script.js"), fullAddress("style.css")];

// Everything this file may handle: the shell, the two manifests and the
// icons. Any other address (manage.html, qr.html...) is left alone.
const APP_FILES = [
  ...SHELL,
  fullAddress("manifest-kitchen.webmanifest"),
  fullAddress("manifest-foh.webmanifest"),
];
const ICONS = fullAddress("icons/");

// The address a file is saved under, or null if it isn't an app file.
// The part after "?" is dropped, and "index.html" is the same as "./".
function savedAddress(address) {
  const url = new URL(address);
  url.search = "";
  url.hash = "";
  if (url.href === fullAddress("index.html")) return PAGE;
  if (APP_FILES.includes(url.href) || url.href.startsWith(ICONS)) return url.href;
  return null;
}

// First visit, or a new version of this file: save the shell, then take
// over at once. That's safe because files come from the network first, so
// taking over never changes which code an open page is running.
self.addEventListener("install", (event) => {
  event.waitUntil(
    caches
      .open(CACHE_NAME)
      .then((cache) => cache.addAll(SHELL.map((url) => new Request(url, { cache: "no-cache" }))))
      .then(() => self.skipWaiting())
  );
});

// Delete this app's older saved copies. Only names starting with
// CACHE_PREFIX: other sites on the same github.io address share this
// storage, and theirs aren't ours to delete.
self.addEventListener("activate", (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((names) =>
        Promise.all(
          names
            .filter((name) => name.startsWith(CACHE_PREFIX) && name !== CACHE_NAME)
            .map((name) => caches.delete(name))
        )
      )
      .then(() => self.clients.claim())
  );
});

// Each time the page asks for something. Returning without calling
// respondWith() means "not mine": the browser does what it always does.
self.addEventListener("fetch", (event) => {
  if (event.request.method !== "GET") return;
  const saveAs = savedAddress(event.request.url);
  if (saveAs === null) return;
  event.respondWith(networkFirst(event, saveAs));
});

async function networkFirst(event, saveAs) {
  let response;
  try {
    // "no-cache" = check with the website even if the browser kept a
    // recent copy of its own. GitHub Pages lets browsers reuse files for
    // 10 minutes, which would hide a new deploy for that long.
    response = await fetch(event.request, { cache: "no-cache" });
  } catch (err) {
    // No connection: use the saved copy. If there isn't one, fail the
    // way the browser would have.
    const saved = await caches.match(saveAs, { cacheName: CACHE_NAME });
    if (saved) return saved;
    throw err;
  }

  // Save a copy for next time, but only of a good answer (not a "404" or
  // "server error" page). Saving happens in the background, and if it
  // fails (phone storage full) the app still gets its file.
  if (response.ok) {
    const copy = response.clone();
    event.waitUntil(
      caches
        .open(CACHE_NAME)
        .then((cache) => cache.put(saveAs, copy))
        .catch(() => {})
    );
  }
  return response;
}
