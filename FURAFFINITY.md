# FurAffinity adapter

FurAffinity support in FluffyHoof, added in round 14 (2026-12-03).
FurAffinity has **no public API at all**, so the adapter scrapes the
site's HTML pages and parses them back into e1547 models — the same
design the community clients use. It is login-only: without a website
session nothing loads.

## Auth

- There is no API key and no password flow. Auth is the website
  session cookies **`a` + `b`** (plus `cf_clearance` when present),
  stored in the identity's `Cookie` header exactly like the
  Philomena website session.
- Capture: `furAffinityWebSessionCapturePage` (mobile,
  `CookieCapturePage` at `https://www.furaffinity.net/login/`,
  `captureAllCookies`, native browser user agent) or
  `FurAffinityDesktopSessionCapturePage` (desktop, a native browser
  window — the desktop capture page generalized for this). The user
  signs in on the website for real (username + password, "Remember
  me"), which is the only way past the Cloudflare bot check.
- Adding a FurAffinity account with a username offers the capture
  right away (mirrors the Philomena first-add offer);
  `FurAffinityWebSessionSection` on Edit account reconnects or
  disconnects it, and `FurAffinityWebSessionWarning` shows under the
  profile in the drawer while the session is missing.
- The captured browser user agent is stored under the same key as
  Philomena's (`philomenaBrowserUserAgentHeader`): one identity has
  one host, so one stored agent is enough, and Cloudflare binds its
  clearance to the agent it was solved under.
- Status dot: green = `a` + `b` present, yellow = anything else
  (guest included — a guest FurAffinity identity can do nothing).
  There is no red state for FurAffinity.
- The add form hides the API key field and the Guest segment for
  FurAffinity (login-only) and requires only a username; the submit
  passes `apikey: null` so no Authorization header is stored (an
  empty string there would store a Basic header with an empty
  password — see `LoginLoadingDialog`).
- `AccountClient.available()` fetches `/`: a challenge response is
  thrown so the resolver is offered; a 200 says nothing about the
  account (the home page is the login form without a session), so
  the read layer itself refuses unsigned requests with a plain
  "you are not signed in" message.

## Reads (Dio + HTML parsing)

All reads go through the identity's Dio (stored `Cookie` header +
captured browser UA) and are paced at **one request per second**
(`furAffinityRequestSlot`, awaited by an interceptor for requests
to the site host only — image downloads from the `t.`/`d.`/`a.`
CDN hosts and streamed file fetches are not paced). The Dio uses
dart:io's adapter on FurAffinity hosts, like on Philomena hosts:
Cronet regenerates the `Cookie` header from its own store instead
of sending the stored one.

| e1547 call | FurAffinity request |
|---|---|
| Home feed (empty search) | `GET /msg/submissions/new@72` — the watched-users submissions feed, paged by sid window (`new~<sid>@72`) |
| Search | `GET /search/?q=...&order-by=...&order-direction=...&range=all&mode=extended&page=&perpage=72` |
| Submission | `GET /view/:id` |
| Favorites | `GET /favorites/:user/` (+ `/:fav_id/next` pages) |
| Gallery / scraps | same list parser (not yet wired to a page — see Limitations) |
| Profile | `GET /user/:name/` |
| Journals | skipped in v1 (maps poorly onto e1547) |

List endpoints that paginate by URL (favorites, gallery, scraps,
feed) are fetched by a URL-chain walker (`_faPagedList`): each
page's "Next" form action (which carries a server-side id token)
is cached per page number, and a requested page walks forward from
the highest cached page. Search pages paginate by the `page`
parameter instead.

## Post mapping (`lib/post/data/furaffinity.dart`)

- `file` = full `d.furaffinity.net` URL (`data-fullview-src`, else
  the Download link); `preview`/`sample` = `t.furaffinity.net`
  thumb (`data-preview-src`). FurAffinity serves one full file +
  thumbs, no medium/large ladder.
- List figures carry no file URL: the thumb stands in for
  file/sample/preview, and the thumb's `data-width`/`data-height`
  keep the aspect ratio real (0/0 would be NaN). Opening a tile
  therefore pushes the loading page, which fetches the full
  submission first — swiping between submissions does not work for
  FurAffinity in v1.
- Rating: `r-general`/`r-mature`/`r-adult` figure class, or the
  submission page's `General`/`Mature`/`Adult` text → `s`/`q`/`e`.
- Tags: flat keywords, all `general` (no namespaces on the site).
  Each tag is a wrapper span holding an empty `.tag-block` anchor
  whose `data-tag-name` is the name; a legacy-format tag
  additionally renders its name as a `.tag-invalid` span — the same
  tag, not a second one (de-duplicated in order).
- Score = favorites count; `fav_count` = favorites;
  `is_favorited` = whether the `-Fav` (`/unfav/`) link is present.
- Created date from the `popup_date` `data-time` (Unix seconds),
  else the title string (`October 10, 2022 01:45:09 PM`).
- Dimensions from the content-stats `Resolution` row
  (`1217 x 1280`); size from `File Size` (`1.22 MB`).
- The submission author is the artist (there are no artist tags):
  the detail page shows the author name as plain text and navigates
  to the user page by name. `uploaderId` is 0 everywhere
  (FurAffinity user ids are UUIDs, not ints).
- Stories/music: the file is the Download link, the preview is the
  rendered page thumbnail (stories) or cover (music). e1547 has no
  audio post type, so the cover shows and the download action hands
  over the file.
- Video: the file is the Download link when it points at a video
  file; the grid tile shows the paused first frame (same
  `PostVideoThumbnail` path as Derpibooru webm previews).
- A figure that fails to parse is skipped (the grid shows the
  rest); a submission page that fails to parse throws a
  `FormatException` with a readable message.

## Search translation (`furAffinitySearchParams`)

e621-style tags → the site's search form:

- Tags become `@keywords` tokens; `uploader:<name>` becomes
  `@lower <name>` (author scope).
- `rating:s/q/e` → the `rating-general/mature/adult=1` checkboxes
  (default all three on; `-rating:x` drops one).
- `order:id`/`id_desc` → date asc/desc (default desc);
  `order:score`/`favcount` → popularity desc.
- `score:*` is dropped (no equivalent); other `name:value`
  metatags (`id:`, `pool:`, `fav:`, `status:`, `parent:`) are
  dropped (they would empty the search).
- `-tag` → `!tag` inside `@keywords`; `~tag` loses the `~`
  (the site has no per-token OR, and `@keywords` ANDs its tokens,
  so an OR search becomes an AND search — documented approximation).
- `range=all`, `mode=extended`, `perpage=72`.

## Fav toggle

The toggle is a plain `GET` to the `/fav/:id/?key=...` (or
`/unfav/:id/?key=...`) link scraped from the submission page —
that is what the site's own button does, and what Ceylo's and
Rehtt's apps do — followed by re-parsing the returned page for
the new state. The `fav_key` only exists on the submission page,
so it is cached when a submission is fetched (`_faFavUrls` /
`_faFavStates`); a stale cache (the scraped link disagrees with
the cached state) re-fetches the submission once. A redirect to
`/login` means the session expired.

When Dio is challenged, the same `GET` runs inside the hidden
WebView instead (`FurAffinityWebExecutor.toggleFavorite` — mobile:
the embedded WebView mounted by `PhilomenaWebViewHost`, which also
mounts for FurAffinity hosts; desktop: a hidden native browser
window via `PhilomenaDesktopWebExecutor.run` with a `readyScript`
probe, since FurAffinity pages have no csrf-token meta tag), and
the state is confirmed with a fresh submission fetch. Dio is never
the only path for writes.

## Upload

Manual upload from the app (round 21, third publish target
after Derpibooru and e621/blep): the same `UploadPage`, with an
FA-only form section (title, category, theme, species, gender,
scrap, lock comments, folders). The flow is PostyBirb's
three-step scraped form, re-verified against its
`fur-affinity.website.ts` (every field below matches its code):

1. `GET /submit/` → key from `#upload_form input[name="key"]`
   (fallback `#myform`).
2. `POST /submit/upload` multipart: `key`, `submission_type`
   `submission`, `submission` (the file). No `thumbnail` is
   sent — PostyBirb only sends one when the file has a
   generated thumbnail, and plain image uploads do not.
3. Scrape the second key from `#myform input[name="key"]`,
   then `POST /submit/finalize` urlencoded (built by hand so
   folder ids go out as repeated `folder_ids[]`, which Dio's
   map encoder does not do): `key`, `title`, `message`,
   `keywords`, `rating`, `atype` (= theme, default `1` — NOT
   the content type), `species`, `gender`, `cat` (always sent:
   FA uploads here are images only), `folder_ids[]`, `scrap`
   (`1`), `lock_comments` (`on`). Success is a redirect URL
   containing `?upload-successful`; the id comes from
   `/view/<id>/`. All three requests send
   `Referer: https://www.furaffinity.net/submit/`.

Auth is the `a` + `b` session cookies (a redirect to `/login`
at any step means the session expired). Caps: images only
(JPG/PNG/GIF), 10 MB max; title max 60 chars; keywords
space-joined, at least 3, max 500 chars total; rating
`0` general / `2` mature / `1` adult. Folders come from
`GET /controls/submissions` (`select[name=assign_folder_id]`,
optgroups kept); a failed fetch just means the root gallery.
Flood protection: FA uploads are at least 70 seconds apart
(PostyBirb's minimum interval), and the site's "Please wait N
seconds" answer is parsed and surfaced. A CAPTCHA answer means
the account has fewer than 11 gallery submissions.

**Dio only — no hidden-WebView fallback, deliberately.** This
deviates from the fav toggle's "Dio is never the only path for
writes" rule above: a file cannot cross the JS bridge (it would
have to travel as a ~13 MB base64 script string for a 10 MB
file), and a file input cannot be filled from JavaScript at
all. When a step is challenged, the error tells the user to
re-run the website sign-in (`furAffinityChallengeHelp`). The
three steps are covered by a scripted Dio-interceptor test
(`test/upload/data/client_test.dart`, faked redirect with
`?upload-successful`); no FA path is reachable from this VM
(Cloudflare 403s `/submit/`), so a real upload is only
provable on a real device.

## Cloudflare

- Detection: the `cf-mitigated: challenge` response header
  (primary, see `isCloudflareChallenge`) plus body markers
  (`challenge-platform`, `cf-chl`, `_cf_chl_opt`). The challenge
  title is localized (`Just a moment...` in English, `Un instant…`
  in the captured French fixture), so it is **never** matched on.
- A challenged read throws `UnsupportedError` with
  `furAffinityChallengeHelp`: re-run the website sign-in, which
  mints a fresh `cf_clearance` in a real browser.
- `cf_clearance` is bound to the byte-exact WebView user agent —
  every Dio request replays the agent captured from the WebView.
- The `cf_chl_rc_ni` cookie is a re-challenge counter: presenting
  a stale high count tells the edge how many passive challenges
  failed, so stale Cloudflare cookies are dropped before a
  challenge navigation (see `dropCloudflareCookies`).
- Resolve flow ("Host unavailable" page): the availability check
  pushes `HostUnavailablePage` when Dio is challenged, and its
  Resolve button opens the host's full-session capture page via
  `hostSessionCapturePage` — `furAffinityWebSessionCapturePage`
  (mobile) / `FurAffinityDesktopSessionCapturePage` (desktop) for
  FurAffinity, the Philomena equivalents for Philomena hosts, the
  generic Cloudflare-only `CookieCapturePage` for other hosts. The
  generic page was the bug (reported by Okami 2026-12-03: sign in,
  tap ✓, still unavailable): it only saves Cloudflare cookies, so
  no `a` + `b` were ever stored. After the sign-in page returns,
  the page re-checks — the stored `a` + `b` for FurAffinity
  (`available()` answers 200 even signed out, so it cannot prove a
  login there) — and closes itself when the host works again,
  landing the user back in the app.
- Cookie domain: FA's `a`/`b` are domain cookies
  (`.furaffinity.net`, verified against Ceylo's `faAuthCookies`
  domain filter and the cookie-manager implementations on both
  platforms), so reading them under the stored bare host
  (`https://furaffinity.net`) works on Android and iOS — no
  host/www fix was needed.

## robots.txt stance

FurAffinity's `robots.txt` (archived snapshot 2026-11-09) sets
`Crawl-delay: 1` and disallows `/search`, `/fav/`, `/unfav/`,
`/watch/`, `/unwatch/` (and more) for `User-agent: *`. faapi
itself enforces this, so the app does **not** use faapi: it
implements the requests directly (Dio + HTML parsing), paced at
one request per second, and only ever as user-initiated actions
through the user's own session — search and fav toggle included,
per Okami's decision (2026-12-03: "Con búsqueda y favs"). This is
the same stance as the Philomena hidden-WebView writes and the
established community practice (Ceylo, Rehtt, ModdingFox all do
user-initiated requests with the user's cookies).

## What each reference repo contributed

- **Ceylo/FurAffinityApp** (Swift, actively maintained) — the bulk:
  search URL + params (`order-by`, `range`, `rating-*`/`type-*`
  checkboxes, `@lower`, `@keywords`, `!` exclusions, `perpage=72`),
  list-figure selectors (`figure[id^='sid-']`, `b u a img` with
  `data-width`/`data-height`, caption links, `r-general/mature/adult`
  classes), submission selectors (fav button text, `data-preview-src`/
  `data-fullview-src`, stats divs, content-stats, tags), the
  fav-toggle-as-plain-GET design (re-parse the returned page),
  gallery/favorites "Next" form action, feed URL
  (`/msg/submissions/new@72`) + sid-window pagination, logged-in
  user from the mobile nav, avatar construction, watch button
  (`/watch/` vs `/unwatch/`), Cloudflare detection via the
  `cf-mitigated: challenge` header and the two-stage
  hidden-then-visible WebView resolution, `cf_chl_rc_ni` as a
  re-challenge counter, and the real captured test fixtures used
  here (see below).
- **ModdingFox/OpenFuraffinityClient** (Java, older) — fallbacks and
  confirmations: the older submission layout selectors
  (`.submission-id-container`, `section.stats-container`,
  `section.info`, `section.tags-row`), the System Error page check
  (title / `div.section-header` / `div.redirect-message` starting
  "Error encountered"), search/browse params (underscore
  `rating_general` on `/browse`), and the programmatic-login
  history (POST `action=login` + captcha — unusable since
  Turnstile, which is why the WebView login is the right call).
- **faapi 3.13.0** (FurryCoders/FAAPI, Python) — selector
  cross-checks (its `parse.py` agrees with Ceylo on the classic
  layout; its tag selector
  `.submission-tags a[data-tag-name] + a[href^="/search/"]` showed
  why the invalid-span fallback matters) and the negative results:
  no search method, no guest mode (`FAAPI([])` raises
  `Unauthorized` without cookies), and robots.txt enforcement in
  `FAAPI.get()` — which is why the app does not use it.
- **Rehtt/furaffinity_app** (Flutter, MIT) — the design precedent
  for doing exactly this in Flutter: unified WebView cookie sync,
  `a`/`b` as the login, fav toggle not following `/fav/`
  redirects.
- **faexport** (Deer-Spangle, Ruby) — reference spec only for the
  site's request shapes (`/submission/{id}` with `fav_status` +
  `fav_key`, `POST /submission/{id}/favorite`, search
  `order_by`/`order_direction`/`range`/`mode`); traffic is never
  routed through it.

## Fixtures

`test/post/data/fixtures/fa/` holds 9 real captured pages from
Ceylo's test suite (view, search, feed, favorites, gallery, user,
logged-in, logged-out, challenge) — fixtures are never
generated/fabricated. They are FurAffinity's own page HTML, used
here for interoperability parser tests with attribution to
Ceylo/FurAffinityApp. `test/post/data/furaffinity_test.dart`
(18 tests) asserts the parsed fields against them.

## Limitations (v1)

- No live reads are possible from a datacenter IP: Cloudflare
  blocks every request from this VM (verified 2026-12-03 — direct,
  faapi and faexport all fail), so the parser is verified against
  fixtures only. Real-device testing on a phone is required (see
  below).
- The home feed is the watched-submissions feed, not the global
  frontpage (`/` is unparsed in v1).
- No swipe gallery on the detail page (list items carry only the
  thumb; the detail fetches the full submission).
- `byIds` fetches one submission per id, sequentially (1 s pacing
  each) — the usual caller fetches a single id for the detail page.
- User gallery/scraps pages are not wired to any UI in v1 (the
  list parser handles them; no client method fetches them yet).
- No votes (the site has none), no pools, no tag lists/autocomplete,
  no user lists/search, no journals, no watch toggle (the watch URL
  is available for a later follow feature).
- Users with no uploads cannot be resolved by name on Philomena;
  on FurAffinity any user page works, but the profile comes only
  from the page (no API).
- The fav toggle uses the website executors, which reject
  concurrent runs (a fav tapped while another website write runs
  can fail that one operation).
- The desktop hidden window must solve Cloudflare on a real
  machine (residential IP, real display/GPU); in CI it never
  completes — same caveat as the Philomena desktop executor.

## What Okami must test on a real device

Nothing below is verifiable from this VM; each item needs his
phone (and, for desktop, his computer):

1. Add a FurAffinity source (preset) with his username → the
   website sign-in opens right away; sign in (username + password,
   "Remember me") → status dot turns green.
2. Home feed loads (watched-submissions feed) and scrolls to the
   next sid window.
3. A search (e.g. a tag he knows) returns results; a second page
   loads.
4. Open a submission: full image, real size, tags, fav count,
   author name; tap the author → profile with avatar and stats.
5. Fav toggle: heart on → the site shows it faved (check on the
   website); heart off → unfaved. If Dio is challenged, the
   WebView fallback runs instead — the toggle should still work.
6. Profile + avatar in the drawer (from his own user page).
7. Sign out on the website, then reopen the app: reads must say
   plainly "you are not signed in" (not an empty feed), and the
   drawer warning must point back to the sign-in.
8. Desktop (if he tries it): sign-in window, then a fav toggle in
   the AppImage/EXE.
9. Resolve flow: sign out on the website (or wait for a Cloudflare
   challenge), reopen the app → "Host unavailable" with Resolve →
   tap it, sign in with "Remember me", tap ✓ → the page closes
   itself and FA loads. If the page stays after ✓, or FA still
   does not load, that is the bug to report back.
10. Upload (round 21): creator mode → Submit → pick a real image
    with an FA account selected → the "FurAffinity details"
    section appears (title prefilled from the file name; category,
    theme, species, gender; scrap and lock-comments switches;
    folders if the account has any) → upload with a title,
    keywords and a rating → success card → View opens the new
    submission on the site, with the right title, keywords,
    rating, category and description. Then the caps: keywords
    over 500 chars total → form error; a file over 10 MB, or a
    WebP/SVG → file error; fewer than 3 keywords → form error.
    Mixed targets in one tap (Derpibooru + e621 + FA) → all three
    post in sequence, FA last if it is not first (70 s spacing
    after the previous FA upload). Cancel mid-upload and Retry
    on a failed target. If a flood or CAPTCHA error shows up,
    report its exact wording.
