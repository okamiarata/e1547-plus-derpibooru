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
  There is no red state for FurAffinity. The dot only proves
  cookies are stored, not that the session is alive — see the
  availability bullet below.
- The add form hides the API key field and the Guest segment for
  FurAffinity (login-only) and requires only a username; the submit
  passes `apikey: null` so no Authorization header is stored (an
  empty string there would store a Basic header with an empty
  password — see `LoginLoadingDialog`).
- Availability proves the session, not just the host (round 24):
  `AccountClient.available` fetches the home page (`GET /`) and
  reads the logged-in user from its mobile navigation
  (`furAffinityLoggedInUser`). A signed-in identity with no user on
  the page — expired or revoked `a` + `b` cookies — throws
  `FurAffinitySessionExpiredException`, and the availability check
  offers the same Resolve flow as a Cloudflare challenge (sign in
  on the website again). Guest identities are unchanged: the host
  answering is enough, since there is no session to check. Only a
  missing user throws: a signed-in user with a different name than
  the identity does not, because the identity's username is typed
  by hand when the account is added and a typo must not block the
  app on every launch. The Resolve re-check
  (`HostUnavailablePage._isResolved`) re-runs `available()` instead
  of trusting stored `a` + `b` cookies, so leaving Resolve without
  actually signing in — or with an expired clearance and stale
  cookies — keeps the page up instead of returning to the same
  broken feed.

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
| Gallery home (empty search) | `GET /browse/` — global Recent Submissions, paged by page number, deduped by submission id |
| Gallery chips without keyword | `GET /browse/?cat=N&atype=0&species=0&per_page=72` — Image = All (cat=0, image figures kept; cat=1 is All in the select), Music cats 16+17, Reading cats 13+14+15, Web cats 7+40, Video animation cats 37+38+39 (type-video search only filters with a keyword; q=* is empty) |
| Hot | All: `GET /search/?q=*&order-by=popularity`; by category: Browse cats like the chips (q=* is empty, typed Hot showed "No posts" on phone 2026-12-11; Browse has no popularity sort, so recent within category) |
| Timeline / Feeds FA feed | `GET /msg/submissions/new@72` — the watched-users submissions feed, paged by sid window (`new~<sid>@72`) |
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
the highest cached page. Search pagination has two contracts, and
the dragon HARs (2026-12-10) only cover one of them: every FA HAR
received is a keyword search (`q=dragon`/`q=futanari`), where the
type checkboxes filter server-side and the target page submits
directly (`page=2`). Without a keyword that contract does not
apply: `q=*` comes back empty and the empty-`q` page is recent
uploads (`query-not-provided`) ignoring the type checkboxes, so
applying the HAR contract to Home/chips served the same grid under
every chip, slowly, through a sequential Next-form scan (phone
2026-12-11). Operator-free feeds therefore read Browse, which filters server-side by category, HAR-verified 2026-12-11 (54 HAR in hidden_files/furaffinity-har-2026-12-11/): the site's own request is `cat=0&atype=0&species=0&rating_general=1&rating_mature=1&rating_adult=1&per_page=72&page=N`; the cat select is 1=All, 2=Artwork (Digital), 3=Artwork (Traditional), 7=Flash, 11=Photography, 13=Story, 14=Poetry, 15=Prose, 16=Music, 17=Podcasts, 36=Pixel Art, 37/38/39=2D/3D/Pixel Animation, 40=Interactive Media. Image has no single category, so it reads All and keeps image figures; Reading merges 13+14+15, Music 16+17, Web 7+40, direct target pages, underscore rating params. The same HAR set proves: detail types page-content-type-image/music/text/flash/embed (embed = embedded video, no Download, opens as web), prev/next as span.parsed_nav_links with self PREV/FIRST on page 1, folders at /gallery/<user>/folder/<id>/<slug>/ listed in /controls/folders/submissions/ as "Name (Folder)", favorites paged by /favorites/<user>/<fav_id>/next, like as GET /fav/<id>/?key=... (302 to the view), tag search q=@keywords <tag>, story/poetry document_viewer?upload_id=, journals /journal/<id>/ and /journals/<user>/, scraps /scraps/<user>/, watches /controls/buddylist/, submissions /controls/submissions/1/, new submissions /msg/submissions/new~<sid>@72/. Video without a keyword
reads Browse animation cats 37+38+39: the type-video search only
filters with a keyword (dragon HAR) and `q=*` comes back empty,
so the chip showed "No posts" on phone 2026-12-11 while every
Browse chip loaded. Keyword Video searches keep type-video on
`/search/`; a typed chip never falls back to the empty-`q`
recent-uploads grid. Hot also stays on `/search/`
(popularity sort, Next-form); only there may the empty-`q`
fallback own the walk. A raw page that fully dedupes is scanned
past (bounded), never declared the end. Type checkboxes are the
server filter on keyword search: every figure returned is kept
with its real parsed type (embedded-video submissions arrive as
`t-image`); figures are never relabelled to the chip nor dropped
for class mismatch. Favorites/pools resolve the username from
the session navigation, not the stored identity name, which can
belong to another source.

Pools come in both FA groupings, and both are detected: folder
pools (from the folder links on the submission page) and
prev/next series pools (from the Prev/Next/First links artists
put in the description, walked to the first page). A favorite
can be in a folder and in a series at once; gating the chain
walk on "no folders" hid every series pool once folder
detection worked (phone 2026-12-11), so the scan lists both,
skipping only a series whose root is already listed.

HAR coverage gaps (2026-12-11): no received HAR covers Home or
chips without a keyword, Browse categories, a `/view/`
submission detail (image file/preview, prev/next series links,
fav button), the favorites page, or a folder page. Concrete
captures that would pin those surfaces: Browse recent + one
category page with next-page click; an image submission detail;
a series submission detail showing its Prev/Next links;
favorites + one folder page. Until then those contracts rest on
fixtures, the public category listing, and phone evidence.

## Post mapping (`lib/post/data/furaffinity.dart`)

- `file` = full `d.furaffinity.net` URL (`data-fullview-src`, else
  the Download link); `preview`/`sample` = `t.furaffinity.net`
  thumb (`data-preview-src`, the `@600` preview on detail pages).
  FurAffinity serves one full file + thumbs, no medium/large
  ladder. The detail shows `sample`; if that URL will not load,
  the image widget falls back to the real `file` URL (and vice
  versa) after retries instead of leaving a dead warning
  (phone 2026-12-11, detail #67176439: warning in-app, image
  fine in the browser and in the pool cover).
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
so the submission is always re-read before toggling (a grid
partial carries no fav state, and a cached link can be stale).

When Dio is challenged, signed out, refused or answers a page
that cannot be parsed, the current state is confirmed first (so a
toggle that landed is never undone) and the hidden WebView then
navigates to the fav link itself, like the site's own button
(`FurAffinityWebExecutor.toggleFavorite` — mobile: the embedded
WebView mounted by `PhilomenaWebViewHost`, which also mounts for
FurAffinity hosts; desktop: a hidden native browser window via
`PhilomenaDesktopWebExecutor.navigateAndRun` with a `readyScript`
probe, since FurAffinity pages have no csrf-token meta tag). The
final state is confirmed with a fresh submission fetch, and
session/challenge/parse failures surface specifically. Dio is
never the only path for writes.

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
- Manual save only (phone batch A, 2026-12-07): no website
  session ever auto-saves or auto-closes, on any source. The
  check button stays opaque/disabled until the capture is
  complete (`a` + `b` values, captured `cf_clearance`, page
  naming the user), then full color; only the tap saves, after
  re-verifying. A stale stored clearance/session is never merged
  back into a fresh capture.
- Sequential transport (same build): one FA page request in
  flight at a time across every Dio, starts paced 1 s, gate held
  until the response cookies fold; the next queued request
  re-reads the live cookie/UA. Hidden-WebView operations queue
  in order instead of rejecting concurrent callers (Resolve +
  Favorites + Profile racing one fallback each surfaced the
  original DioException browser-check error). A failed
  availability probe never deletes the saved clearance. The
  hidden WebView sync also follows the live user agent, since
  the clearance is bound to the exact agent that solved it
  (behavior compared against Ceylo/FurAffinityApp `FALogin` /
  `FAWebSession` at `dd18255`; no code copied — the repo ships
  no license file).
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
- The Gallery home is global Recent Submissions (`/browse/`);
  watched submissions live in the viewer Timeline and the Feeds
  FurAffinity feed. The frontpage (`/`) itself is unparsed.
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
2. Gallery home loads global Recent Submissions and pages;
   Timeline loads watched submissions and scrolls to the next
   sid window.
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

## Round 24: systematic diff vs current Ceylo + repairs (2026-12-03)

Okami reported "No cargan los posts en furaffinity", while
Ceylo's FurAffinityApp loads them fine with the same account.
Fresh clone of Ceylo at `b060c5d` (2026-11-29) compared against
this adapter. All 9 original fixtures are byte-identical to
Ceylo's current ones — the HTML did not drift; the code did.

### Diff table (aspect | Ceylo | this adapter | verdict)

| Aspect | Ceylo (current) | This adapter | Verdict |
|---|---|---|---|
| Home feed endpoint | `GET /msg/submissions/new@72`, sid windows `new~<sid>@72` (`FAURLs.latest72SubmissionsUrl`) | Same URL | Match |
| Home feed pagination | Prev/Next `<a>` buttons in `div.aligncenter`, picked by text (`starts with "Prev"` / `"Next"`) | First `a[href*="/msg/submissions/new~"]` in document order | **BUG — repaired.** The Prev link (`"Prev. 72"`, `new~60097041@72`) sorts before Next, so page 3 re-fetched page 1's window and the last page never ended: the feed cycled 1 → 2 → 1 → 2. Now picked by text `startsWith('Next')`, like Ceylo. |
| Search figures | `section#gallery-search-results figure` (`FASearchPage`, June 2026) | Every `figure[id^="sid-"]` on the page | Diverged — repaired: scoped selector first, global fallback. Same 72 on the fixture; the scope guards against non-result figures. |
| Search params | `q`, `order-by=relevancy`, `range=5years`, `rating-*=1` ×3, **`type-*=1` ×6** (art/music/flash/story/photo/poetry), `mode=extended`, `page`, `perpage=72` | `q`, `order-by=date`, `range=all`, `rating-*=1` ×3, `mode=extended`, `page`, `perpage` — **no `type-*` at all** | **Diverged — fix pending in a file this round may not touch (see below).** The site's form always submits all six type checkboxes checked; a search with none sent is not a request the site's own form ever makes. |
| Search page info | `displayingRecentUploads` (`#search-results.query-not-provided`), `allowedRatings` from disabled `rating-*` inputs | Not parsed | Parity added: `furAffinitySearchPageInfo` (parser + tests; the client does not surface it yet). |
| Submission figure | `figure b u a img`, `data-width`/`data-height` required, caption links, `r-*` class | Same selectors, 400 fallback dimensions | Match |
| Submission page | `data-preview-src`/`data-fullview-src`, fav button text `+Fav`/`-Fav`, stats divs, content-stats, tags via `.tag-block[data-tag-name]` / `.tag-invalid`, audio stream from `audio#c-musicPlayer_inner` | Same, except no audio stream URL (no audio post type) and no title field (no title on the model) | Match (documented gaps only) |
| System Error/Message | `FASystemErrorPage` (`body > section > div.section-header` == "System Error", message = `div.section-body`) + `FASystemMessagePage` (`section.notice-message`, message = `div.redirect-message` or `p.link-override`) | Only "System Error" header text, and only a redirect starting "Error encountered" | **BUG — repaired.** Disabled/pending-deletion users returned `null` (parsed as empty users) and unknown users reported just "System Error". Now mirrors Ceylo's two parsers. The user client also checks it now (it didn't before). |
| 400 with a body | Accepted on both transports: `(200...299) \|\| (400 && !body.isEmpty)` | Dio throws on any non-2xx | **Diverged — repaired** in `_faGetDocument` and the fav toggle: a 400 with a body is parsed like a 200. |
| Request headers | Full browser set per page request: `Accept: text/html,…`, `Accept-Language`, `sec-fetch-dest: document`, `sec-fetch-mode: navigate`, `sec-fetch-site: none`, `sec-fetch-user: ?1`, `Upgrade-Insecure-Requests: 1`; no `sec-ch-ua*` hints | Only UA + Cookie (bare Dio request) | **Diverged — repaired** in the FA Dio interceptor (page requests only, same scope as the pacing). |
| Cookies | Live jar re-read per request (`cf_clearance` rotates on every re-solve); auth (`a`/`b`) kept apart from transport (`cf_clearance`) | Stored `Cookie` header frozen at capture; `Set-Cookie` never read | **Diverged — repaired in part:** FA responses now fold `Set-Cookie` `a`/`b`/`cf_clearance`/`__cf_bm` into the Dio header in memory (guard: only when a session is already stored), and persist via `onHeadersChanged` only when `a`/`b`/`cf_clearance` changed — `__cf_bm` rotates constantly and persisting it would rebuild the client on every page. |
| Challenge handling | `cf-mitigated: challenge` → await resolution (WebView solve) → retry once → WebView-fetch fallback for pages | Throws `furAffinityChallengeHelp` (manual re-sign-in via Resolve) | Diverged, **not repaired**: transparent retry needs the challenge coordinator + WebView fallback, which is a bigger build. If the stored clearance is stale, our loads still fail where Ceylo's self-heal. |
| Session establishment | Session from the feed/homepage, first feed call served from the prefetch | `available()` fetches `/`; feed is a separate request | Minor divergence (extra request only). |
| Host | Always `https://www.furaffinity.net` | Preset/bare `https://furaffinity.net` (redirects to www) | Cosmetic divergence; FA redirects bare → www. |
| Images | Pages and images share one transport (same UA + cookies) | Thumbs load through the image cache, not the FA Dio | Not compared in depth this round; thumbs are public CDN URLs. |

### What was repaired this round (allowed files)

- `lib/post/data/furaffinity.dart`: feed Next-link by text
  (the paging bug); search figure scoping +
  `furAffinitySearchPageInfo`; system error/message parsers
  mirroring Ceylo's two pages.
- `lib/post/data/client.dart`: 400-with-body accepted in
  `_faGetDocument` and in the fav toggle.
- `lib/client/data/dio.dart`: browser navigation headers on FA
  page requests; `Set-Cookie` folding for FA (`a`/`b`/
  `cf_clearance`/`__cf_bm`, persist only on session/clearance
  change).
- `lib/user/data/client.dart`: user fetch now throws the
  System Error/Message instead of returning an empty user.
- Tests: 13 new fixtures copied byte-for-byte from Ceylo's
  current suite (feed middle/last pages, scraps, empty gallery,
  audio/story-text/story-pdf/comments/disabled-comments/
  hidden-comment views, disabled/pending-deletion/system-error
  users); `furaffinity_test.dart` +11 tests;
  `furaffinity_client_test.dart` (new: 400 paths, disabled-user
  throw, browser headers, cookie folding/persistence rules).
  Verification: `flutter test test/post/data/
  test/post/data/furaffinity_client_test.dart` 38/38 green;
  `flutter test test/post/data/ test/user/
  test/upload/data/client_test.dart` 222/222 green;
  `flutter analyze` clean on touched files (1 pre-existing info:
  dangling doc comment at `furaffinity.dart:1`);
  `dart format` clean on changed Dart files. Note for tests:
  Dio 5.9.2 runs `onResponse` interceptors only for
  `resolve(..., true)` / adapter responses — a plain
  `handler.resolve()` in a test interceptor skips them.

### What is left to apply (prohibited files this round)

Exact fix for `furAffinitySearchParams` in
`lib/shared/data/furaffinity.dart` — add the six content-type
checkboxes the site's form always sends (all on by default),
so a search is the request the site itself makes:

```dart
return {
  'q': operators.join(' '),
  'order-by': orderBy,
  'order-direction': orderDirection,
  'range': 'all',
  'mode': 'extended',
  for (final String rating in ratings) 'rating-$rating': '1',
  // NEW: the site's search form always submits all six type
  // checkboxes checked; without them the search is not what the
  // form produces (Ceylo emits type-art/music/flash/story/photo/
  // poetry=1 for the default query — see FAURLs.searchUrl).
  for (final String type in [
    'art', 'music', 'flash', 'story', 'photo', 'poetry',
  ])
    'type-$type': '1',
};
```

(Deliberately NOT changed: `range=all` instead of Ceylo's
`5years` — `all` is a valid form value and hides nothing — and
`order-by=date` instead of `relevancy`, also valid. Only the
missing `type-*` params are a request the form never makes.)
After applying, update the `furAffinitySearchParams` tests in
`test/post/data/furaffinity_test.dart` to expect the six
`type-*` keys (they currently assert the old map, which has
none). Nothing else in the prohibited files was found to need
a change: `lib/account/data/client.dart`'s FA `available()`
already checks the logged-in user on `/` (round 24, parallel
worker), and `lib/shared/data/furaffinity.dart`'s session,
rating, date and challenge helpers all match Ceylo.

### What Okami must test on the phone (round-24 build)

1. Home feed: scroll past the first 72 — page 2 must show
   *new* posts (not the first page again), and scrolling to
   the end must stop instead of cycling. This is the bug most
   likely behind "no cargan los posts".
2. Search (Explore): a tag search must return results (the
   missing `type-*` params need the fix above applied first —
   if search still returns nothing after it, say so: it means
   the site treats the params differently than Ceylo's form).
3. Open a submission: full image, tags, fav count, author;
   open an audio submission and a story — file + cover show.
4. Favorites: heart on/off, and the favorites list pages past
   72.
5. Profile: own profile and another user's; a disabled user's
   page must now show the site's message instead of an empty
   profile.
6. If anything still fails to load, check Settings → Logs in
   the app and report the exact error: if this diff does not
   explain the failure, the log has the exact error (challenge
   vs signed-out vs HTTP status), and that decides the next
   step — most likely the transparent challenge retry Ceylo has
   and this adapter still lacks.
