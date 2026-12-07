# Philomena (Derpibooru) support — fork notes

This fork of [e1547](https://github.com/clragon/e1547) (commit `a7e9c5d`)
adds **read-only, anonymous** browsing of Philomena sites — Derpibooru,
Furbooru, Ponybooru and Tantabus — alongside the existing e621/Danbooru
hosts (e621, e926, blep.art, e6ai.net, …). Since 2026-11-29 it also
supports **signing in with a Derpibooru API key**, which syncs the
favorites list and the fave/vote state shown on posts. Since 2026-11-30,
likes and votes themselves work too, through a **website session**
captured from the site's website (see "Website session (likes &
votes)" below) — the JSON API has no fave/vote endpoints, so the app
uses the website's own endpoints, like a browser would. Since
2026-12-01 the same support covers **Tantabus** (tantabus.ai), where
Derpibooru's AI-generated art moved — see "Tantabus" below.

Philomena exposes a different API (`/api/v1/json/...`), so it is **not**
a matter of adding a host URL: the app has a separate code path for
Philomena hosts. The Danbooru path is untouched.

FurAffinity is a third family again — no API at all, HTML scraping
with a website session — and is documented separately in
[FURAFFINITY.md](FURAFFINITY.md). It reuses the website-write
infrastructure below (hidden WebView / desktop hidden window) for
its fav toggle.

Twitter / X is a fourth family — read-only and guest-only, search
through a Nitter instance and profiles/tweets through the FxTwitter
proxy — documented separately in [TWITTER.md](TWITTER.md).

## How to use it

1. Build and install the APK (see below).
2. In the app, add an account with host `https://derpibooru.org`
   (or `https://furbooru.org` / `https://ponybooru.org` /
   `https://tantabus.ai`) and **no username / API key** — Guest /
   anonymous.
3. Browse and search as usual. Local features (history, local
   favourites, downloads, denylist) keep working; anything that needs a
   server-side account does not (see below).

## Login with an API key (2026-11-29)

Philomena has **no password login for its API**: authentication is a
token from the account settings on the website
(`https://derpibooru.org/registrations/edit`, or
`https://tantabus.ai/registrations/edit` for Tantabus), sent as the
`key` query parameter on every request (`ApiTokenPlug` reads
`conn.params["key"]`). The app's login form already asks for
"username + API key" like e621, so for a Philomena host the key field
is that token (the "Where do I find my API key?" link opens the
account settings page; "Don't have an account?" opens
`/registrations/new`).

How it is stored and sent:

- The key is stored in the identity's `headers` map under
  `X-Philomena-Api-Key` (same storage e621 uses for its Basic Auth
  header — no new identity fields, no database migration). Editing
  the account keeps the stored key when the field is left as the
  omitted-password placeholder, like e621.
- **Key shape:** Derpibooru keys are 15 random bytes, Base64
  URL-safe encoded (`put_api_key` in Philomena's
  `lib/philomena/users/user.ex`) — exactly 20 characters of
  `{A..z}`, `{0..9}`, `-` and `_`. e1547's upstream API-key
  validator only accepts 24–32 alphanumerics (e621's shape), so a
  correct Derpibooru key was rejected by the login form with
  "API key is a 24 or 32-character sequence". The form now uses a
  Philomena validator for Philomena hosts
  (`^[A-Za-z0-9_-]{20}$` in `lib/identity/widget/input.dart`).
- `createDefaultDio` strips that header, so the key is **never sent
  as an HTTP header** — Philomena would ignore it there. The post
  and account clients add it as `?key=...` on Philomena requests.
- Request paths are logged by `LoggingDioInterceptor`, so its
  `describePath` redacts the key (`key=***`).

What a signed-in identity gets (verified against Philomena's source,
`lib/philomena/interactions.ex`, router and OpenAPI `Interaction`
schema):

- **Favorites page** searches `my:faves` (also `my:upvotes`,
  `my:uploads`, `my:watched` work as search terms). Anonymous
  `my:faves` is a 400 (verified live).
- **Fave/vote state on posts** — search and single-image responses
  carry a top-level `interactions` array
  (`{"image_id": 42, "interaction_type": "faved", "value": ""}` /
  `{"interaction_type": "voted", "value": "up"|"down"}`), parsed by
  `parsePhilomenaInteractions` and applied by
  `PhilomenaPost.applyInteractions`. Anonymous responses carry `[]`.
- **Availability check** — with a key, `available()` proves the key
  itself with a `my:faves` search (a wrong key silently falls back
  to anonymous on Philomena, so a plain search would pass with a
  bad key).

**Adding/removing favorites and voting go through the website, not
the JSON API — and the first attempt got this wrong (2026-11-30,
Okami's report "Failed to add Post #3925394 to favorites").** The
fave/vote routes (`POST /images/:id/fave`, `POST /images/:id/vote`)
live in Philomena's *browser* scope (`pipe_through [:browser,
:ensure_totp, :require_authenticated_user]`), i.e. they need a
website session (cookie), not an API key. The JSON API scope
(`/api/v1/json`) has no fave/vote routes at all — verified in the
router (`lib/philomena_web/router.ex`) and live: `POST
/api/v1/json/images/3925394/fave` and `.../vote` both return 404,
with or without a `key` parameter. The first implementation assumed
the routes were under the JSON API scope because a grep showed them
in the router; the scope was not checked. The fix is the website
session below.

Still not synced: the account profile/avatar (`AccountClient.get`
returns `null` on Philomena — profiles are looked up by numeric
user id, not username) and the denylist is kept local only
(`push()` skips the e621 `/users/:name.json` endpoint on Philomena
hosts).

Guest identities keep working exactly as before; favorite/vote
actions without a key throw `UnsupportedError` with a message
telling the user to sign in with an API key.

## Website session (likes & votes) (2026-11-30)

Why a session is needed: the fave/vote endpoints run in Philomena's
browser pipeline (`:protect_from_forgery`,
`:require_authenticated_user`), so a request needs a signed-in
website session (cookies) and a CSRF token — the same two things
the site's own JavaScript sends (`assets/js/utils/requests.ts`:
`x-csrf-token: window.booru.csrfToken`,
`x-requested-with: xmlhttprequest`, cookies via `same-origin`).
An API key cannot provide either.

How it works, end to end:

1. **Capture (once):** on the account's Edit page, "Website
   session" → "Sign in on the website" opens an in-app WebView at
   `/sessions/new`. The same sign-in is also offered right after a
   new Philomena account is added (2026-11-30): the section used to
   live only on the Edit page, so on first setup the option did not
   appear at all — now adding a signed-in Philomena account opens
   the website sign-in straight away (it can be closed without
   signing in; the session can still be connected later from Edit
   account). The user signs in there for real — email +
   password, the Anubis bot challenge and the hCaptcha on the login
   form (`CheckCaptchaPlug` requires a valid
   `h-captcha-response`, so a programmatic login with just a
   password cannot work; the WebView is the only honest way).
   Ticking "Remember me" is recommended: it sets the
   `user_remember_me` cookie (signed, 365 days), which restores
   the session when the session cookie is gone
   (`PhilomenaWeb.UserAuth`). Tapping the check button saves every
   cookie the WebView holds for the host into the identity's
   headers as a `Cookie` header — the session cookie
   `_philomena_key`, `user_remember_me`, `user_totp_auth` for
   2FA accounts, and the bot-check cookies the WebView solved
   (needed because the HTML endpoints sit behind Anubis too).
   This reuses the app's existing `CookieCapturePage` (previously
   Cloudflare-only); the Philomena mode captures all cookies
   instead of only Cloudflare ones. The stored API key is kept:
   it lives under its own header name, not in the `Cookie` header.
   **User agent:** the capture WebView keeps its native default
   agent (real Chrome on the device) instead of the app's agent:
   Anubis denies the app's agent outright on HTML pages — the
   "Oh noes! Access denied" page (verified live with curl:
   `e1547/21.2.1 (clragon)` is denied, a generic browser-like
   agent gets the JavaScript challenge instead, which the WebView
   solves). The agent is read back from the WebView
   (`navigator.userAgent`) when the session is captured and
   stored under `X-Philomena-User-Agent`, and Dio presents the
   same agent for Philomena hosts, because the Anubis challenge
   is bound to the agent it was solved under (a hardcoded Chrome
   agent is denied too — verified live: Chrome/131 via curl).
2. **Writes (via a hidden WebView, not Dio):** Dio cannot pass
   Anubis at all — it is a plain HTTP client, and Anubis exists to
   tell real browsers from HTTP clients. Both adapters were tried
   and each failed a different way: Cronet regenerates the `Cookie`
   header from its own store, which for Derpibooru only ever
   learned the anonymous `_philomena_key` mints the JSON API hands
   out on every search, so the captured session never reached the
   server; dart:io sends the right cookies but its TLS fingerprint
   is not a browser's, so Anubis answers the deny page ("Oh noes!")
   even with a valid session and the captured Chrome user agent
   (verified in the app's own log: `CSRF fetch answered — bot deny
   page`, with the correct agent and cookies). So the writes run
   inside a hidden WebView mounted at the app root
   (`PhilomenaWebViewHost`, offstage, only for Philomena hosts),
   which is a real browser: it loads the site's home page once,
   shares the capture WebView's cookies, and the fave/vote
   `fetch` runs there exactly as the site's own JavaScript does
   it (`PhilomenaWebExecutor.write` in
   `lib/post/data/philomena_web.dart`): `POST /images/:id/fave`
   (DELETE to remove), `POST /images/:id/vote` with JSON
   `{"up": true|false}` (DELETE to remove), CSRF token read fresh
   from the page's own `<meta name="csrf-token">` on every write,
   `x-csrf-token` and `x-requested-with` headers, `redirect:
   'manual'` so a redirect (expired session → login page) is
   reported instead of followed. The result comes back through a
   JavaScript channel (`PhilomenaWebResult`). The response is the
   interaction data JSON (`Image.interaction_data`); the UI's
   optimistic update handles the state, as on e621.
3. **Rotation:** the server rotates the session token when it is
   older than 7 days (`@session_reissue_age_in_days`) and sends
   the new one as `Set-Cookie`. The hidden WebView's shared
   cookie jar picks the rotation up by itself, so writes keep
   working; the stored `Cookie` header in the identity is only
   the "session connected" indicator now, not what the writes
   send. (A Dio interceptor on Philomena hosts still folds
   rotated session cookies from any browser-pipeline Dio response
   back into the stored header — in memory immediately, and
   persisted by updating the identity.) Two guards keep the
   interceptor from doing harm: API responses are never used to
   refresh the session — the API hands out a fresh anonymous
   `_philomena_key` on every search (verified live: two searches
   mint two different values), and persisting those rebuilt the
   whole client on every search, which showed as the home grid
   flickering with framework errors right after login — and a
   response can never bootstrap a session the app does not
   already hold: when the stored header has no session cookie,
   any incoming one is an anonymous mint and is ignored.
   Rotations only arrive on browser-pipeline responses, where
   the session is actually used.
4. **Expiry:** if the session is gone (302/401 on a write, or no
   CSRF token on the home page), the action throws
   `UnsupportedError` telling the user to reconnect the session
   from the account's Edit page. Reconnecting is one tap when the
   WebView is still logged in.

Verified against Philomena's source: router pipelines and scopes,
`lib/philomena_web/endpoint.ex` (`Plug.Session`, key
`_philomena_key`), `lib/philomena_web/user_auth.ex` (remember-me
and TOTP cookies, 7-day reissue), `CheckCaptchaPlug`,
`lib/philomena_web/controllers/session_controller.ex`
(`POST /sessions` takes `user[email]` + `user[password]`),
`lib/philomena_web/controllers/image/fave_controller.ex` and
`vote_controller.ex`, and the layout's `csrf_meta_tag()`. Live:
`GET /api/v1/json/images/3925394/fave` and `.../vote` are 404;
`POST /api/v1/json/images/3925394/fave` is 404 with and without
a `key` parameter.

## What works

- Post search and browsing (`GET /api/v1/json/search/images`)
- Opening a post by id (`GET /api/v1/json/images/{id}`)
- Tag autocomplete (`GET /api/v1/json/search/tags`)
- Images, GIFs and WebM video (exposed as a variant, like e621 video)
- **Favorites and votes** — via the website session (see above):
  `POST /images/:id/fave` and `POST /images/:id/vote`; the
  favorites page reads `my:faves` with the API key.
- **User profiles and avatars** — `GET /api/v1/json/profiles/:id`
  (see below); the account avatar in the drawer and accounts list
  comes from the same profile.
- **Pools for comics and series** — Philomena has no pools, so a
  `comic:<name>` or `series:<name>` tag on a post is shown as a
  pool (see below); tapping it opens the comic's images oldest
  first.
- **Pools page** — the drawer's Pools page lists `comic:` and
  `series:` tags as pools, biggest first, with covers (see below).
- **Forums** — the drawer's Topics page shows each site's forums,
  each forum's topics, and each topic's posts, read-only, rendered
  like e621's forum posts (see below).
- **Tag info** — tapping a tag shows its description, image count,
  linked user, associated links and aliases instead of e621's wiki
  entry (see below).
- The startup availability check (uses a Philomena search instead of
  e621's `HEAD /posts.json`)

## Field mapping (Derpibooru image → e1547 `Post`)

Verified against the live API (`tool/philomena_mapping_check.py`,
246/246 checks).

| e1547 `Post` | Philomena image |
| --- | --- |
| `file` | `representations.full` |
| `sample` | `representations.medium` (fallback `representations.large`) |
| `preview` | `representations.thumb` |
| `width`, `height` | `width`, `height` |
| `ext` | `format` (fallback: last part of `mime_type`) |
| `size` | `size`, fallback `orig_size`, fallback `0` |
| `tags` | grouped by namespace category (see "Tag categories") |
| `uploaderId`, `uploaderName` | `uploader_id`, `uploader` |
| `createdAt`, `updatedAt` | `created_at`, `updated_at` |
| `score` | `score` |
| `favCount` | `faves` |
| `commentCount` | `comment_count` |
| `description` | `description` (or `""`) |
| `sources` | `source_urls` if non-empty, else `[source_url]`, else `[]` |
| `pools` | `[]` — Philomena has no pools; the Pools section is built
  from the post's `comic:`/`series:` tags instead (see "Pools") |
| `relationships.parentId` | `duplicate_of` |
| `isDeleted` | `deletion_reason != null` |
| `isFavorited`, `vote` | `false`, `null` (anonymous) |
| `variants` | `{"WxH": full}` only for video (`mime_type` starting with `video/` or format `webm`/`mp4`/`mov`) |

Videos need one extra step in the grid: Derpibooru serves
*every* representation of a video as `.webm`, including the
thumbnails (`thumb.webm` is a small looping video — the site
shows it as a `<video>` element), so there is no static poster
frame anywhere in the API response. The image widget cannot
decode a `.webm`, so video tiles in the grid stayed black (the
detail page was fine: it plays the file). Grid tiles now show a
paused video player on the small thumbnail file instead
(`PostVideoThumbnail`): a paused player shows the first frame,
the same still the website shows, without streaming the full
video. It only applies when the preview URL itself is a video
file, so posts with a static preview (e621's) keep the image
path.
| `rating` | inferred from tags: `explicit` → `e`, `questionable`/`suggestive` → `q`, otherwise `s` (Philomena has no rating field) |

Tag autocomplete maps Philomena tags as: `id` → `id`, `name` → `name`,
`images` → `count`, `category` (string) → e621 category id via
`TagCategory.byName`, falling back to `general` for categories e621 does
not know (e.g. `rating`). If the tag endpoint fails or returns an
unexpected shape, autocomplete returns `[]` instead of breaking search.

## Query translation

e1547 builds e621-style queries (space-separated tokens). They are
translated to a Philomena `q` value in
`lib/shared/data/philomena.dart`:

- Tokens are joined with `,` — Philomena separates tags with commas,
  and spaces are part of a tag name (a multi-word tag like
  `twilight sparkle` is one comma-term; `twilight sparkle safe` with
  no comma is read as one tag name and matches nothing).
- `rating:s` → `safe`, `rating:q` → `questionable`, `rating:e` →
  `explicit` (verified: `rating:s` returns nothing).
- `score:>=N` → `score.gte:N`, `score:<=N` → `score.lte:N`,
  `score:>N` → `score.gt:N`, `score:<N` → `score.lt:N`
  (verified: `score:>=100` is a 400 error, `score.gte:100` works).
  Plain `score:N` is left as-is. A leading `-` is preserved.
- e621 `order:` metatags are dropped from `q` and sent as Philomena
  sort parameters (`sf`/`sd`): `order:id` → `sf=created_at&sd=asc`,
  `order:id_desc` → `sf=created_at&sd=desc`, `order:score` →
  `sf=score&sd=desc`, `order:favcount` → `sf=faves&sd=desc`,
  `order:commentcount` → `sf=comment_count&sd=desc`, plus the
  `_asc` variants (verified live).
- Everything else passes through unchanged. Underscores in tag names
  work as-is (`twilight_sparkle` and `twilight sparkle` return the same
  results). Searches built from a tag chip or a suggestion use
  underscores for the same reason: Philomena tag names hold spaces,
  and the app's searches split on whitespace, so a raw name would be
  split into separate tokens.
- Post lookup by ids uses Philomena-native OR: `id:1 || id:2` (verified:
  the e621 form `id:1,2` matches nothing).

Pagination sends `page` and `per_page`; when no limit is given,
`per_page` defaults to 75, like e621.

## Content filter (`filter_id`) — "Everything", per host

Each Philomena site has its own filters, so the "Everything"
filter id is looked up per host (`philomenaFilterIds` /
`philomenaFilterIdForHost` in `lib/shared/data/philomena.dart`):
Derpibooru's is `56027`, Tantabus's and Furbooru's are `2`. Every
search and image request sends that host's id. Verified live: a
search for `explicit` with the right id returns **558,746
results** on Derpibooru, **45,766** on Tantabus and **103,227**
on Furbooru (2026-12-07; its /filters page names id `2`
"Everything" and id `1` "Default") vs **0** with each site's
default filter for anonymous users — Derpibooru's is id `100073`,
"Default"; Tantabus's and Furbooru's are id `1`, "Default".
Hosts with no verified filter id in the map send no `filter_id`
and use the site default filter; Ponybooru has no entry and no
preset or wiki source since 2026-12-07 (the site fails and
Derpibooru covers that place), while an identity or link the
user already has stays recognized and keeps its site default. "Everything" is
each site's system filter of that name, verified on its /filters
page — name "Everything", "This filter won't filter anything out
at all", no hidden or spoilered tags.

Enabled at the user's request (2026-11-28). This is not a bypass:
it is the same system filter you can pick on the website. Content
deleted by moderation (`deletion_reason` set) or marked
`hidden_from_users` is still not returned.

With "Everything", explicit content appears in searches with no
denylist in front of it (the fork's default traits for Philomena
hosts are empty). To hide specific things, use the app's per-identity
denylist/traits. To go back to a site's default filter, remove its
entry from `philomenaFilterIds` and rebuild.

## User profiles & avatars (2026-11-30)

The user page (`User okamiarata`) used to fail with "Failed to load
user", and the account avatar in the drawer/accounts list stayed the
placeholder: `UserClient` called e621's `/users/:name.json`, which
does not exist on Derpibooru.

- `GET /api/v1/json/profiles/:id` returns the profile
  (`PhilomenaWeb.Api.Json.ProfileView`): `id`, `name`, `slug`,
  `role`, `description`, `avatar_url` (a direct derpicdn.net URL —
  Philomena avatars are NOT posts, unlike e621), `created_at`,
  `comments_count`, `uploads_count`, `posts_count`, `topics_count`,
  plus `links` and `awards`. `PhilomenaUser.fromJson`
  (`lib/user/data/json.dart`) maps it to e1547's `User`: bio from
  `description`, upload count from `uploads_count`, comment count
  from `comments_count`, topics from `topics_count`, and the role
  string ("user", "moderator", "admin") in place of e621's level
  string. Stats with no Philomena equivalent (favorites, post
  updates, pools, karma, feedback) stay null.
- The profile endpoint only takes a **numeric id**, and the JSON API
  has **no user search**, so a name is resolved through the image
  search: the first upload by that user carries its `uploader_id`
  (`philomenaUserIdByName`, `lib/shared/data/philomena.dart`). A
  user with no uploads cannot be resolved, and loading their profile
  fails with a clear message.
- The avatar URL rides on the `User` model itself: a new nullable
  `avatarUrl` field on `User`/`PartialUser` (and a default `null`
  getter on `UserSummary`; the generated `.freezed.dart`/`.g.dart`
  were updated by hand to match, in the exact pattern the generator
  produces — do NOT run `build_runner` on this repo, see the
  formatting notes in `tool/philomena_mapping_check.py`).
  `UserAvatar` shows a direct URL as-is, with no avatar post to load
  or open.
- `AccountClient.get` uses the same resolution for the signed-in
  account and stores the avatar URL in the traits, which is what the
  drawer and the accounts list display. The server-side denylist is
  still not synced.
- User lists (`UserClient.page/search/byIds`) throw a clear
  `UnsupportedError` on Philomena hosts — there is no list/search
  endpoint to call. (Comment avatars no longer depend on this:
  since round 13 they render from the comment's own `avatar`
  field.)

## Tag categories (2026-12-01)

Philomena tags carry a `category` string of their own (`origin`,
`oc`, `character`, `species`, `body-type`, `content-fanmade`,
`content-official`, `spoiler`, `rating`, `error` — see
`Philomena.Tags.Tag.categories/0`), and namespaced tags get theirs
from the namespace (`@namespace_categories` in the same module).
They are mapped to e621 categories (`philomenaCategoryId` in
`lib/shared/data/philomena.dart`): `origin` -> artist, `oc` and
`character` -> character, `species` -> species,
`content-official` and `content-fanmade` -> copyright, `error` ->
invalid, everything else -> general. The old code mapped the
category string through `TagCategory.byName`, which only knows
e621 names, so `artist:` tags ("origin") silently fell back to
general.

The image JSON only carries tag *names*, not their categories,
and the tag search takes a single query (comma-separated names
match nothing — verified live), so there is no bulk lookup. Post
tags are therefore grouped by namespace, the same rule Philomena
itself applies (`philomenaTagCategoryName`): `artist:`,
`colorist:`, `editor:` and `photographer:` -> artist; `oc:` ->
character; `series:`, `comic:`, `fanfic:`, `video:` and
`art pack:` -> copyright; everything else -> general. The post
detail page then shows an **Artist** section (yellow chips, like
on e621) and tapping an artist tag searches `artist:<name>`,
which returns that artist's works (verified live:
`artist:hyflin` -> 22 images). Limitation: plain character and
species names stay under General, because their category is not
in the image JSON.

## Pools (comics & series) (2026-12-01)

Philomena has no pools. A comic on Derpibooru is a set of images
sharing a `comic:<name>` tag (a series, `series:<name>`), so the
Pools section on a post's detail page is built from those tags
(`philomenaPoolTags` in `lib/shared/data/philomena.dart`): each
`comic:`/`series:` tag on the post gets a tile like an e621 pool,
with its name, how many images it holds, and a preview of its
first image. Tapping a tile opens the comic's images oldest
first — the reading order — via a search for the tag with
`order:id`, which the translator turns into
`sf=created_at&sd=asc` (see "Query translation").

The tile's count and preview come from one search
(`PostClient.philomenaPool`, `per_page: 1`, sorted by creation
date ascending), because the app's search never surfaces the
`total`. Verified live: `comic:rogue diamond` -> 660 images,
first 318553 (2013-05-07); `comic:friendship is dragons` ->
1858 images. The default search order is newest first, so
without the sort a comic would read backwards.

Multi-word tag names need underscores in searches (see "Query
translation"): the tile and the tag chips send
`comic:friendship_is_dragons`, which Philomena reads the same as
`comic:friendship is dragons`.

## Pools page (2026-12-01)

The drawer's Pools page also lists comics and series: `PoolClient`
on a Philomena host searches tags instead of e621's `/pools.json`
— one search per namespace (`comic:*` and `series:*`, or
`comic:*<name>*` / `series:*<name>*` when the page's search box
has text), merged by image count descending (the tag search
already sorts that way). Each tag becomes a `Pool`
(`PhilomenaPool.fromTag`: the tag's numeric id, its name, its
image count; no post ids, no dates — tags carry none).

A tile's cover is the tag's first image, fetched lazily per tile
(`PhilomenaPoolCover`, one `per_page: 1` search per visible tile,
cached), because a page of pools cannot afford a search per pool
up front. Tapping a tile opens the tag's images oldest first
(`PostsPage` with `<tag> order:id`); there is no pool page to
open on Philomena. A pool can also be loaded by its tag id
(`PoolClient.get`, via the tag search `q=id:<id>`, verified live:
`id:321850` -> `comic:rogue diamond`, 660 images).

The page's Sort by menu works too, with one caveat: tags carry
no dates — the tag JSON has no `created_at`/`updated_at` and the
tag search ignores `sf=created_at` (both verified live) — so the
**Updated** and **Created** orders come from the pools' images
instead (`philomenaTagImageDate`): the newest image is when the
pool was last updated, the oldest is when it started. That used
to cost one small `per_page: 1` search per pool on the page (in
batches of 25) before the page could be ordered at all — with
~100 pools that burst also tripped the API's rate limit and
stalled searches (see round 6 below). A pool whose date cannot
be read sorts last instead of failing the whole page. The tag searches that open the page, the
post searches, and the per-tile cover fetches all retry a failed
request: the tag searches up to 3 times, the post searches and
cover fetches up to 5 times with a growing backoff (1s, 2s, 4s,
8s), so one tap rides out a failure that lasts half a minute
instead of needing six manual "Try again" taps. The retries
only run when a request *fails*, though: Dio was configured
with a send and a connect timeout but no receive timeout, so a
search that connected and then stalled waited forever — the
pool covers' searches stalled in the page's burst of ~100 date
lookups and their tiles stayed black until opening a pool and
coming back rebuilt them. `createDefaultDio` now sets a 30s
receive timeout too, so a stalled search errors and the retries
can run. **Covers load the thumbnail, not the sample:**
Derpibooru's `large` representation is the original at full
resolution (for a jpg it is literally the `full.jpg` file), so
with `sample` mapped to `large` every pool cover downloaded
megabytes — the cover of series:nnaly's daily luna is a 2000x2090
PNG whose `large` is 1.4 MB while its `medium` is 574x600 and
462 KB, and eight such covers on LTE never arrived. The sample is
therefore `medium` (fallback `large` when a medium is missing),
which also makes the image view lighter when a post is opened;
pool covers themselves now use `preview` (the `thumb`
representation, ~16 KB) instead of `sample`, and a video cover
shows the paused player's first frame instead of a black tile (a
video's thumbnail is a webm, which the image widget cannot
decode). **Name** sorts alphabetically with no
extra cost. **Default** is the most recently updated order on
Philomena hosts, not the size order — pools should surface what
is active, not just what is biggest; **Post count** keeps the
size order for when that is what is wanted. A Philomena pool
tile shows its tag name as-is ("comic:adorkable twilight and
friends"); the shared `tagToName` helper would split it on
spaces and join it with commas, which is only right for a list
of tags.

### Round 6 — two-phase dates, pacing, galleries (2026-12-02)

The date orders used to fire ~100 lookups before the page could
open at all — 5x the API's documented limit (20 searches per
10 seconds), which is why covers never loaded on first open and
pools needed repeated "Try again" taps. The page now opens in
two phases:

- **Phase 1 — instant, by size.** The page opens after the two
  tag searches only, in image-count order, and the covers load
  right away. One extra search (`philomenaTagDatesOr`) dates the
  most active pools exactly: `||` mixes the tags in global
  creation order, so the first image carrying a tag IS that
  tag's newest (or oldest, with `sd: asc`) image (verified live:
  one OR search over `comic:friendship is dragons` and
  `series:springshadowdrops diary` returned the comic's newest
  image, 2023-10-02T23:54:50Z, exactly matching its per-tag
  lookup). Pools the OR search does not cover (their newest
  image is not in the first 50) keep their size order for now.
- **Phase 2 — background fill.** The pools the OR search missed
  are dated one small search each (`_fillPhilomenaPoolDates`,
  batches of 10, only dates that were actually read are cached —
  a failed lookup stays missing and is retried on the next load).
  When new dates arrive, the page re-sorts in place
  (`philomenaPoolDatesVersion` notifies, the pools query builder
  invalidates the loaded pages; the sort is per loaded page, so
  the global date order is approximate across pages). The page
  query itself is cached, so revisiting the page re-sorts from
  the cache without new lookups.

Two more guards keep the burst from ever coming back. **Pacing:**
every Philomena search request waits for a slot
(`philomenaSearchSlot`, in `createDefaultDio`'s interceptor), at
most one search every 500 ms across all Philomena hosts — the
first slot is immediate, later ones wait until 500 ms after the
previous search was sent — so the app can never exceed 20
searches per 10 seconds no matter how many lookups queue up.
**501 backoff:** a 501 from the API is the site's anti-bot
challenge (the docs: back off at least 5 seconds and send
nothing from that IP, or the IP is blocked for 15 minutes), so
every retry loop now waits 10 seconds on a 501 instead of
retrying immediately (`philomenaRetryDelay`: 10s for a 501, the
usual 1s/2s/4s/8s growing backoff otherwise). The tag searches,
post searches, cover fetches, gallery searches and the OR
search all use it.

**Galleries** live on the same page now (Philomena hosts only):
a Pools/Galleries switch above the grid, and the Galleries tab
has its own search sheet with the website's fields (see
"Round 7" below — it no longer reuses the pools search box).
A gallery tile shows its thumbnail image (or a skeleton while
it loads), its title and its creator; tapping it opens the
gallery's images oldest first (`PostsPage` with
`gallery_id:<id> order:id`). The gallery search returns no image
count and no dates, and there is no fetch-by-id endpoint (a show
request is a 404), so a gallery's images are listed with the
`gallery_id:<id>` search field (verified live: gallery 29595
has 224 images). Galleries are cached like pools
(`PhilomenaGallery` + `galleryCache`, same ID-list query
pattern); the per-id loader never runs, since tiles only ever
read galleries the page already saved.

**Sort chips:** the order is no longer buried in the filter
sheet ("Sort by") — a row of chips sits above the grid
(Updated / Created / Size / Name), driven by the same
`PoolParamsController`. Updated is the default (an explicit
"updated" and no order selected are the same).

**Web-session warning:** when the active Philomena identity has
an API key but no website session, an amber row appears under
the profile in the drawer — "No website session — likes won't
sync. Tap to sign in on <host>." — and tapping it opens the
website sign-in (`PhilomenaWebSessionWarning`, in the drawer
header; hidden on other hosts, for Guest identities, and once
the session is connected). It reuses the existing session check
(`hasPhilomenaWebSession`) and capture pages.

### Round 7 — Galleries search sheet mirrors the site (2026-12-02)

The Galleries tab used to show the e621 pool filters (Pool
title, Is active, Category, Sort by with pool values) — only
the title field did anything. It now has its own search sheet
(`GalleriesPageFab`) with the same fields as Derpibooru's
"Search Galleries" form: Title, Description, Creator, Include
image, Sort by. The Pools tab keeps the pool sheet; the FAB
switches with the tab.

The field syntax comes from `Philomena.Galleries.Query` in the
Philomena source, verified live against the JSON search
(`GET /api/v1/json/search/galleries`, one `q` string, clauses
joined with commas):

- **Title** — `title:*<name>*`, a wildcard, spaces included
  (verified: `title:*princess luna*` finds "Princess Luna 🌑").
- **Description** — `description:<text>`, a plain phrase, no
  wildcards: the wildcard form fails on multi-word text
  (`description:*moon butt*` finds nothing, `description:moon
  butt` finds gallery 31571).
- **Creator** — `user:<name>`, lowercase, exact match. The
  field is `user:`, not `creator:` — that name does not exist
  in the query language (`creator:the_k_man` finds nothing,
  `user:the_k_man` finds 11 galleries). A name with a space
  works unquoted (`user:red ranger3142` finds that creator's
  galleries); quotes do NOT work (`user:"red ranger3142"`
  finds nothing).
- **Include image** — `image_ids:<id>` (verified: `image_ids:435`
  finds gallery 29595, whose thumbnail is image 435).
- **Sort by** — only Creation date (newest first, the server
  default) and Name work. The JSON search hardcodes its sort
  to creation date descending in `query_galleries` — the `sf`
  and `sd` parameters the website form sends are ignored
  there (verified live: the same ten titles come back for
  `sf=title`, `sf=created_at` and either direction), and the
  response carries no dates and no counts. So the sheet offers
  Creation date, Creation date oldest first, and Name (A–Z /
  Z–A); the last three are applied to the loaded page in
  `searchGalleries` (per page, like the pools re-sort). The
  website's Modification date, Image count, Subscriber count
  and Relevance sorts cannot be offered through the JSON API.

**Tantabus galleries:** Tantabus runs an older Philomena
(before the June 2025 creator rename) and still answers
`user`/`user_id` where Derpibooru answers
`creator`/`creator_id` — its galleries showed a blank creator
in the app. `PhilomenaGallery.fromJson` now falls back to the
old keys (verified live on Tantabus gallery 495, "Luna" by
MeMeMe).

**Blank Galleries page (found 2026-12-02, fixed same night):**
the first round-7 build went completely blank the moment the
Galleries tab was selected. The cause was the galleries query
key: it held the `GalleryParams` object itself, and
cached_query stringifies keys with `jsonEncode` — a plain
class with no `toJson` throws synchronously inside
`InfiniteQuery`'s factory, during the page's build, so the
whole route went grey. The key now carries the sorted query
map (`params?.toQuery()`), which holds the same values and is
JSON-encodable; every other query key in the app already used
strings, ints or query maps. There is a regression check for
it in the mapping script.

### Round 8 — source switcher, status dots, pins, presets (2026-12-02)

Switching sources used to mean opening the drawer, tapping the
swap icon, and picking an account on a separate page. The
switcher now lives in the app bar itself:

- **The button.** On the Home page it replaces the app icon in
  the title: the current source's favicon with its status dot
  and a chevron. On every other page it is the last app-bar
  action (`DefaultAppBar`/`DefaultSliverAppBar` append it unless
  a page opts out with `showIdentitySwitcher: false` — the
  add/edit account pages, the accounts list, the selection-mode
  app bar and the text editor do). Tapping it opens a bottom
  sheet with the saved identities.
- **The sheet.** Each row shows the site favicon with its status
  dot, the username (or Guest) and the host; tapping a row
  switches immediately (`IdentityClient.activate`, the same call
  the accounts page uses). The footer has "Add source" and
  "Manage accounts".
- **Status dots** (`identityStatus`, local state only — the
  switcher never asks the site anything): green means fully set
  up (on Philomena: API key + website session; on e621/e926:
  signed in), yellow means it works but a step is missing (a
  Philomena account with a key but no website session, so likes
  won't sync; a guest identity — Okami's call, 2026-12-02),
  red means broken (an account with a username but no API key
  stored). The same amber as the drawer warning is used for
  yellow.
- **Pins.** A pin button on each row pins the source to the top
  of the sheet. Pins are a `List<String>` of identity ids in
  `Settings` (`pinnedIdentities`), not a field on the identity —
  no database change, and an id left behind by a removed
  account is simply ignored.
- **Source icons.** The app bundles favicons in
  `assets/icon/favicons/<host>.png` (`SiteFavicon`); Tantabus
  and Ponybooru had none, so theirs were added from the sites'
  own favicons. `SiteFavicon` now falls back to the globe icon
  when an asset is missing instead of showing a broken image.
- **Presets.** The add-account form starts with a Source picker
  instead of a bare URL field: e621, e926, Derpibooru, Tantabus,
  Furbooru, Ponybooru, blep.art, plus "Custom host..." for any other URL.
  Picking a preset fills the host field (the picker also follows
  a host typed by hand when it matches a preset), so the form
  knows from the start whether the site needs an API key and a
  website session. When the host is Philomena, a "Two steps to
  connect" card appears before submitting: sign in with the API
  key, then sign in on the website right after adding — the
  sign-in itself is the existing post-submit step, this only
  makes it visible while adding instead of discovering it later
  while editing.

### Round 9 — FluffyHoof rename, About page, fork version check (2026-12-03)

The project outgrew the "Derpibooru fork" name (more sources are
planned, all furry and brony), so it is now **FluffyHoof** —
fluffy + hoof, both fandoms in one word, verified free as a
project name (no app, repo or page with that name; the discarded
names and why are in the project's notes: Omnibooru too general,
Furmark is the GPU benchmark, Rainbooru was a real pony booru,
Hoofur a registered phone-case trademark, Molestia621 reads as
"molest" outside the fandom joke, Clopiffy carries the NSFW
"clop" slang, PawPal sounds like PayPal, Pawrfect Gallery is a
live pet-photo gallery, and Tails+ drowns in the crowded "Tails"
app name).

- **Visible rename.** The app label is FluffyHoof (Android
  `android:label`, the Linux desktop file `Name=`, the Windows
  window title and the FileDescription/ProductName in
  `Runner.rc`). There is no macOS target in this repo, so no
  macOS name to change. Deliberately unchanged: the Dart package
  name (`pubspec.yaml` `name: e1547` — every import is
  `package:e1547/...`), the Android package and Linux application
  id (`net.e1547`), the Linux binary name (`e1547`) and the
  Windows `OriginalFilename` (`e1547.exe`) — changing any of
  those would force everyone to uninstall and reinstall. The
  launcher icon files are unchanged too; the new icon is a
  separate step. The README is retitled FluffyHoof with the
  credit to the original e1547 project kept, and the release
  workflow's release name and notes say FluffyHoof.
- **Version and tags.** The fork's version is now the prerelease
  series `21.2.1-fluffyhoof.1`, and release tags follow it:
  `v21.2.1-fluffyhoof.N` from N=1 (replacing
  `v21.2.1-derpibooru.N`). The pubspec version keeps its build
  number (`21.2.1-fluffyhoof.1+109`): dropping the `+109` would
  crash the Windows fastlane build (`split("+")[1]` on a version
  with no `+`) and drop Android's version code, so the new APK
  would not install over the previous releases. The build number
  is ignored for version precedence, so the installed version and
  the tags still compare in the same series. One packaging
  consequence: RPM versions and releases may not contain `-`, so
  both workflows now derive the RPM version as `21.2.1` with
  release `109.fluffyhoof.1` instead of passing the pubspec
  version straight through (which rpmbuild would reject).
- **About page.** Under the title it now says, in Okami's words:
  "Fork of e1547 project with more fun, enjoy it and support the
  original project". The original project's links (GitHub,
  Discord, forum thread, website, Ko-fi, email, Play Store) moved
  into an expandable "Original Project" section, unchanged
  otherwise. Above it, a GitHub tile for the fork itself
  (`okamiarata/e1547-plus-derpibooru`) opens the fork repo and
  carries the same red dot as the Version tile when a newer fork
  release is available.
- **Fork version check.** The Version tile and the drawer's
  update icon used to check upstream's releases — which the fork
  never matches — so they now check the fork's releases
  (`AppInfo.forkGithub`, set in `initializeAppInfo`;
  `getForkVersions` / `getForkNewVersions` /
  `latestForkReleaseUrl` on `AppInfoClient`, `useNewForkVersions`
  in the query extension). Two traps, both handled: release tags
  carry a leading `v`, which `Version.parse` rejects, so tags are
  normalized first (`normalizeReleaseTag`); and the tags are
  semver prereleases, which sort below a stable `21.2.1` — that
  is exactly why the installed version moved into the same
  prerelease series, so `.2` compares above `.1`, numeric
  prerelease identifiers order numerically (`.10` > `.9`), and
  the old `-derpibooru.N` tags sort below the `-fluffyhoof.N`
  series and are never offered. The binary filter is unchanged
  (APK on Android, nothing filtered on Linux/macOS, the Windows
  `.exe` filter still commented out), and the donors section
  still reads upstream's donors.
- **blep.art preset.** blep.art joined the source presets — it
  answers the e621 v2 API exactly like e621
  (`GET /posts.json?v2=true&mode=extended` returns a bare list
  whose posts carry `files` (meta/original/preview/sample),
  `stats` (score/fav count/is_favorited/vote/comment count),
  `tags` as a category map, `flags`, `relationships`, `has` and
  `pools`: the identical shape to e621's v2 response, which
  `E621Post.fromJson` already parses), so no adapter is needed.
  It is a Danbooru-family host: `isPhilomena` is false for it
  automatically, the login is the existing Danbooru Basic Auth
  with username + API key, and its favicon is bundled
  (`assets/icon/favicons/blep.art.png`). Verified live
  2026-12-03: Okami's own blep.art account loads the home feed
  in the current build. Favorites, votes and tag autocomplete on
  blep.art are untested so far and will be checked by Okami with
  his own account after the build.

### Round 10 — Derpibooru pool reader page (2026-12-03)

Philomena pools are `comic:`/`series:` tags, so until now opening
one showed a plain search page: the raw query as the title
(`series:nnaly's daily luna, order:id`), a "Posts" drawer with
only the blacklist and tag counter, and no way to switch to the
large-image reader. Danbooru pools have always had a dedicated
pool page with exactly that switch. They now match:
`PhilomenaPoolPage` (`lib/pool/widget/pool.dart`) mirrors e621's
`PoolPage` — the pool's display name as the title, a
`PostDisplayController` starting in comic (reader) mode, and a
"Pool" drawer with `PoolReaderSwitch` (reader / normal grid),
`PhilomenaPoolOrderSwitch`, the blacklist switch and the tag
counter. The order switch is Philomena-specific because e621's
`order:pool` / `order:newest` tokens do not exist on Philomena:
oldest first is `order:id`, newest first is `order:id_desc`
(both in `philomenaSortOrders`). The pool tile opens this page
instead of the raw `PostsPage`. Galleries still open as a plain
search — the same treatment applies if wanted. No pool-history
or seen-tracking connectors: those need a pool object with an id,
which Philomena does not have.

### Round 11 — no donors section (2026-12-03)

The fork takes no money, so the About page no longer shows the
donors section: `AboutDonations`, its hooks (`useDonors`,
`useBundledDonors`) and its fetchers (`getDonors`,
`getBundledDonors`) are removed from the About page, the query
helpers and the client. The donors belong to the original
project, whose links stay inside the "Original Project" section
(including its Ko-fi). The `Donor` model
(`lib/settings/data/donations.dart`) and the `Donors` widget
(`lib/settings/widget/donations.dart`) stay in the repo as dead
code — the push helper cannot delete files — and the bundled
`assets/static/donations.json` stays too.

### Round 12 — theme palettes (2026-12-03)

Settings → Theme now offers 39 palettes in 11 sections, next to
the four built-in ones (dark, amoled, light, blue — unchanged):
Sites (e621, Derpibooru, DeviantArt, FurAffinity), Mane 6
(Twilight Sparkle, Rainbow Dash, Pinkie Pie, Applejack, Rarity,
Fluttershy), Eeveelutions (Eevee, Vaporeon, Jolteon, Flareon,
Espeon, Umbreon, Leafeon, Glaceon, Sylveon), Cult of the Lamb
(The Lamb, Narinder), Beastars (Legoshi, Haru, Louis, Juno,
Jack), Zootopia (Judy Hopps, Nick Wilde), Helluva Boss (Loona),
The Amazing Digital Circus (Jax), Undertale (Toriel) and More
ponies (Derpy Hooves, Sunset Shimmer, Starlight Glimmer,
Discord). Jack (sandy tan on dark gothic purple-black) and Juno
(warm grey, paired with Jack) are the app's own mascots.

How it works: every palette is one `AppTheme` enum value in
`lib/app/data/theme.dart`, with a display `label`, a picker
`category` and a `palette` record (primary swatch, card and
background colors, brightness). The swatch is built from the
primary color; the four built-in themes keep the original gold
swatch and colors exactly. The picker
(`lib/settings/widget/settings.dart`) lists them grouped by
category (SimpleDialog scrolls), and the onboarding theme step
shows the same labels in a scrollable wrap. Themes are stored by
enum name, so adding values never moves a saved theme. To add a
palette: one enum value + one line in each of `label`,
`category` and `palette`. Community members' original
characters are deliberately not included — add them the same
way when Okami names them.

### Round 13 — Derpibooru comments (2026-12-03)

Post comments on a Philomena host used to fail outright
("Failed to load comments"): the comment client had no
Philomena branch and called the Danbooru endpoints
(`/comments.json`, `/comments/<id>.json`,
`/comments/<id>/votes.json`), which do not exist on
Philomena. They now read from the JSON API:

- Listing: `GET /api/v1/json/search/comments` with
  `q=image_id:<id>`, paginated with `page`/`per_page`
  (Philomena caps `per_page` at 50), the API key and the
  host's filter id, with the same 5-attempt retry and
  growing backoff (501 → 10 s) as the post search — so a
  transient failure no longer fails the whole page until
  "Try again" is tapped. The response can hold `null`
  entries (destroyed comments) and comments with a `null`
  body (hidden from the user); both are skipped or mapped.
- Single comment: `GET /api/v1/json/comments/<id>` (the
  per-image path `/api/v1/json/images/<id>/comments` is
  404 HTML — do not use it).
- Mapping (`PhilomenaComment.fromJson`): `image_id` →
  post id, `author` → creator name, `body` → body,
  `created_at`/`updated_at` → dates, `user_id` → creator
  id, `avatar` → a direct avatar URL (this fixes the old
  "avatars next to comments stay the placeholder"
  limitation — the tile renders the URL as-is, no user
  lookup). Anonymous comments (`user_id` null) get creator
  id 0 — there is no user to open, so the avatar and the
  name have no tap target — and hidden ones (`body` null)
  get an empty body with `hidden` set. Score, vote and
  warning are always 0/null: Derpibooru comments have no
  votes, on any endpoint.
- Order: the search is always newest-first
  (`comment_search_definition` hardcodes
  `sort: %{created_at: :desc}`), so when the page asks for
  oldest first the fetched page is reversed client-side —
  exact while one page holds every comment, approximate
  across pages, like the galleries sort.
- Rendering: comment bodies use the Philomena markup
  renderer (`PhilomenaMarkup`), not DText, so quotes,
  mentions, `>>123` embeds, spoilers and links render as
  on the site.
- Posting works, through the website's own form: the JSON
  API has no comment endpoints, so `POST
  /images/<id>/comments` with a JSON body
  (`{"comment": {"body": "..."}}`) runs inside the hidden
  embedded WebView on mobile (the same `write` helper the
  fave/vote flow uses) or the native browser window on
  desktop. It needs a website session, not just an API key:
  the editor refuses to open without one and points at
  Edit account → "Website session", and the helper's own
  wording (session expired, rate limit — one comment every
  15 seconds) is shown in the editor instead of the generic
  failure. Replies quote with `> ` lines on Philomena
  hosts, not e621's `[quote]...[/quote]` block.
- Deliberately unavailable on Philomena hosts: comment
  votes (no endpoint in either scope — the tile's vote
  buttons stay disabled), editing (the website's update
  action answers a redirect on success, which the
  website-write helper reads as an expired session — the
  Edit menu item is hidden), and reporting (the tickets
  API is Danbooru-only — the Report menu item is hidden).
  The comment editor's toolbar and preview still insert
  and render DText, so on Philomena hosts type plain text
  or Markdown-style formatting (`**bold**`, `*italic*`,
  `> quote`, `||spoiler||`) by hand.

### Round 15 — manual upload to Philomena sites (2026-12-03)

The app can now publish an image to Derpibooru, Tantabus,
Furbooru and Ponybooru, by hand, one file at a time. This is
round 1 of the publish feature (Derpibooru family first, then
e621/blep, then FurAffinity, then DeviantArt).

- Endpoint: `POST {host}/api/v1/json/images` (multipart),
  verified against PostyBirb's Philomena implementation and
  Philomena's own router (`resources "/images", ImageController,
  only: [:show, :create]` under `/api/v1/json`, with
  `ApiRequireAuthorizationPlug` on `create`): the API key travels
  as a multipart `key` field, the file as `image[image]`, tags
  comma-joined as `image[tag_input]`, description as
  `image[description]`, sources as `image[sources][i][source]`
  (max 15) and `image[anonymous]`. Success renders `show.json`,
  so the created image id comes back as
  `{"image": {"id": ...}}`; validation failures are HTTP 400
  with `{"errors": {"field": ["message"]}}`, and uploads are
  rate-limited to one every 5 seconds (HTTP 429). Tantabus
  runs an older Philomena, but the upload endpoint is the same
  shared controller, so the same code covers it.
- Auth: the API key the account already stores (no website
  session needed — uploads go through the JSON API, not the
  browser pipeline).
- Form validation, before anything is sent: file type
  (JPG/PNG/GIF/SVG/WebP/WebM) and size (100 MB cap, following
  PostyBirb); at least 3 tags including a rating tag
  (`safe`/`suggestive`/`questionable`/`explicit`, offered as a
  picker and appended automatically when the tags lack one).
  Tags reuse the app's tag input, so they arrive
  space-separated with underscores for multi-word names
  (`pinkie_pie` → `pinkie pie`). Philomena has no title field,
  so the form has description only.
- Page (`UploadPage`, drawer entry \"Upload\" in its own
  group): pick a file (preview for raster images), rating,
  tags with autocomplete, description, sources (one URL per
  line, up to 15), anonymous switch, then choose which of
  your Philomena accounts to post to — only accounts with an
  API key are offered; with none, the page explains and links
  to Manage accounts. Uploads run one target after another
  (not in parallel — Philomena allows one upload every 5
  seconds), each with its own progress bar (Dio
  `onSendProgress`), cancel button and result card: success
  links to the new image, failure shows the site's error
  with a retry. A large file on a slow connection gets a
  10-minute send timeout (the default 30 seconds would cut
  it off mid-send).
- Policy (Philomena API docs): automated tools must NOT use
  this endpoint — a person must review and submit each
  upload. The feature only ever uploads when the user taps
  Upload on this page, one file at a time, immediately.
  There is no scheduling, no queue and no auto-posting
  anywhere in the code (pinned by a mapping-script check).
- Untested live: no real image has been uploaded from this
  machine (no API key here, and the endpoint challenges
  automated requests). The mapping script proves the route
  exists and enforces auth (a bogus-key POST answers 401/403,
  not 404, on Derpibooru and Tantabus); a real upload still
  needs a real-device check with a real account.

### Round 16 — three-mode drawer shell: viewer / creator / characters (2026-12-03)

Phase 1 of the three modes Okami approved ("por ahora esta bien"):
the drawer now has three modes, switched by three icons under the
profile image — image (viewer, the current functions), brush
(creator) and paw (characters). Only one mode's menu shows at a
time; the active mode's icon is highlighted. The mode is stored
as a setting (`Settings.drawerMode`, `createEnumSetting` with
key `'drawerMode'`, default viewer) — it is saved by enum name,
so adding modes later never moves a saved value, and it survives
restarts. Modes only change the drawer menu: the source switcher
and its status dots are untouched, and the active source never
changes with the mode.

- **Viewer** — the drawer exactly as it was: Home, Hot, Search,
  Favorites, Timeline, Subscriptions, Bookmarks, Pools, Forum,
  plus the shared bottom block (History, Tasks, Settings,
  About). No viewer behavior changed.
- **Creator** — Home, Search, Timeline, Commissions, Artworks,
  Requests, Projects, References, Finished, Submit, Journal /
  Notes, plus the shared bottom block. Submit is the real Upload
  page (route `/upload`, round 15) — the round-15 drawer entry
  "Upload" is now "Submit" and only shows in creator mode; the
  other creator entries are placeholder pages for now (title +
  one line saying what the section will do), each on its own
  route (`/commissions`, `/artworks`, `/requests`, `/projects`,
  `/references`, `/finished`, `/journal`), to be replaced by
  real implementations in later phases.
- **Characters** — a Characters entry (`/characters`, placeholder
  gallery page for now: the OC / fursona / ponysona gallery
  comes in the next phase) plus the shared bottom block.
- Mechanics: destinations carry a `visible` callback
  (`NamedRouterDrawerDestination.visible`) that reads the mode
  from settings; the switcher sets the setting and calls the new
  `RouterDrawerController.refresh()` so the menu rebuilds
  (the controller itself does not watch settings). Routes are
  registered for every destination regardless of visibility, so
  a hidden route still opens by URL. A placeholder page does not
  update the drawer's selected highlight (it has no typed drawer
  entry) — acceptable for phase 1.
- Untested live: the mode switching itself needs a real-device
  check (open the drawer, tap each icon, confirm the menu
  changes and the mode survives an app restart).

### Round 17 — character gallery: OCs, fursonas, ponysonas (2026-12-03)

The characters mode (`/characters`) is a real gallery now, not the
phase-1 placeholder. Local only: characters live in the app's
Drift database (`characters_table`), with local images copied
into the app support directory's `characters/` folder.

- **Storage** — one raw-SQL table in the same `app.db` as follows
  and tasks (`lib/app/data/storage.dart`, schema v10, created on
  fresh installs and on upgrade from < 10). Raw SQL on purpose:
  the table is not a generated Drift table (the generated files
  are hand-maintained, and a new generated table would be ~1500
  lines of generated code) — `CharacterRepository`
  (`lib/studio/data/repository.dart`) reads it with
  `customSelect`/`customStatement` and bumps a `ValueNotifier<int>
  version` after every write, so widgets rebuild with a
  `ValueListenableBuilder` + `FutureBuilder`. Deleting a
  character deletes its local image files too.
- **Model** (`lib/studio/data/character.dart`) — plain class,
  no freezed: name, type (OC / fursona / ponysona), species,
  pronouns, description, stories, lore, wishes, values, skills,
  gender identity, sexuality, plus images (first = main image)
  and tags. Images are `local` (file name in the characters
  folder) or `url` (full remote URL).
- **Tags** (`lib/studio/data/tag_sync.dart`) — the editor has a
  tag-source picker (Manual + the app's preset sources) with the
  app's tag autocomplete, or the user pastes a publication link
  and taps "Sync tags from link": Philomena image links
  (`…/images/<id>` → `GET /api/v1/json/images/<id>`, tags,
  spaces converted to underscores for the app's tag input),
  e621-family post links (`…/posts/<id>` →
  `GET /posts/<id>.json`, the tags category map flattened),
  FurAffinity submission links (`…/view/<id>` → the page's
  keywords, via the new public `furAffinitySubmissionTagsFromHtml`
  wrapper — the page fetch sends the stored FA session cookies
  when the account has them). The detail page shows which source
  the tags came from and can re-sync them. Unsupported links fail
  with a readable message, never silently.
- **UI** — `CharactersPage` (grid of main image + name, type
  chips, search by name/species/tags, + button), `CharacterDetailPage` (image pager, type/species/pronouns chips, tag chips,
  profile sections, linked publication card with View + re-sync,
  edit/delete with a confirm dialog), `CharacterEditorPage`
  (all fields, add images from the device — copied into the app
  only on save, so cancelling leaves no orphan files — or from a
  URL, star to make an image the main one, tag source + link
  sync). The drawer entry and route (`/characters`) are
  unchanged from phase 1.
- **Untested live:** the gallery UI itself (create a character,
  add images, sync tags from a Derpibooru link and from an FA
  link, filters, delete) needs a real-device check. The
  Derpibooru tag-sync path was verified live from the mapping
  script (image 3942193 returns its tags); the FA path cannot be
  reached from this VM (Cloudflare) and needs a real device with
  a signed-in FA account.

### Round 18 — creator sections: Requests, Projects, References, Journal, Finished, Commissions, Artworks, Tasks, History (2026-12-03)

The creator mode's sections are real now, not phase-1
placeholders. All local-first, in the same `app.db` as follows,
tasks and characters.

- **Storage** — six raw-SQL tables (`lib/app/data/storage.dart`,
  schema v11, created on fresh installs and on upgrade from <
  11): `studio_works_table` (requests/trades/personal works/
  projects — one model, `StudioWork`, because they share every
  field), `studio_references_table`, `studio_notes_table`,
  `studio_published_table` (host + post id primary key),
  `studio_tasks_table`, `studio_history_table`. Same pattern as
  the characters table: no generated Drift code.
  `StudioRepository` (`lib/studio/data/studio_repository.dart`)
  covers all six tables, bumps one **static** `version`
  notifier after every write (shared by every repository
  instance, so a write from an editor refreshes every studio
  list page), and logs every write to the activity log.
  Deleting a work deletes its linked references (and their local
  files), notes and tasks with it.
- **Requests / Projects** (`lib/studio/widget/works.dart`) —
  one page filtered by kind: Requests shows commission requests,
  art trades and personal works; Projects shows projects. Fields:
  title, kind, requester, description, tags (with the app's
  autocomplete), urgency, technique, due date, status
  (Pending → In progress → Done → Delivered / Published).
  Detail page: all fields, status actions, linked references
  and notes (add from there), edit/delete with a confirm
  dialog. Done works wait on the Finished page.
- **References** (`references.dart`) — library of files (copied
  into the app support directory's `studio_references/` folder),
  image URLs and links, each optionally linked to a request or a
  project (filter chips per work; URL references have an open
  button). References are added/edited from the library page or
  from a work's detail page.
- **Journal / Notes** (`notes.dart`) — notes with title and
  body, optionally linked to a request or a project (same filter
  chips as references).
- **Finished** (`finished.dart`) — works with status Done
  (finished but not yet delivered or published). Each item has
  Submit (opens the real Upload page), Mark delivered and Mark
  published.
- **Commissions / Artworks** (`published.dart`) — the user's own
  published posts on the active source, via the existing
  uploader search (`uploader:<username> order:id_desc`,
  translated per host by the adapters). Each tile has a mark
  badge (tap to cycle unmarked → commission → artwork →
  unmarked); the mark lives only locally
  (`studio_published_table`). Chips filter the loaded posts by
  mark (All / Commissions / Artworks / Unmarked); the
  Commissions page defaults to Commissions, Artworks to
  Artworks. Needs a signed-in account (guests see a sign-in
  message). Verified live from the mapping script: Derpibooru
  `uploader:okamiarata` returns 11 uploads.
- **Tasks** (`tasks.dart`) — a to-do list with a calendar. The
  calendar is hand-built (no calendar package): month grid with
  dots on days that have due items, tap a day to see them.
  Requests and projects appear on their due dates; extra manual
  tasks have their own due date, an in-app reminder date/time,
  and an optional linked work. Reminders are **in-app only**:
  tasks whose reminder time has come show in a "Reminders due"
  section — no OS notification is scheduled (the app has no
  timezone setup for scheduled notifications). This is NOT the
  download-jobs page: in creator mode the drawer's Tasks entry
  shows this page; in viewer/characters mode it still shows the
  download jobs (`lib/app/data/navigation.dart` branches on the
  drawer mode).
- **History** (`history.dart`) — the activity log: every studio
  write (create/update/delete/status/mark) across all sections,
  newest first, with a clear-all action. This is NOT the
  browsing-history page: in creator mode the drawer's History
  entry shows this page; in the other modes it still shows the
  browsing history. One caveat: the mode branch is decided when
  the page opens — switching modes while standing on the
  Tasks/History page keeps the old page until you navigate away
  and back.
- **Tests** (`test/studio/data/studio_test.dart`, 17 tests) —
  model round-trips, `dueOn`/`isReminderDue`/`isFinished`,
  repository CRUD for all six tables, the finished list, the
  delete cascade, marks, and the activity log, against a real
  in-memory `AppDatabase` (which also proves the migration
  runs). Local-file storage is not covered by tests
  (`path_provider` has no test backend here).
- **Found while reusing the pattern — fixed in round 19:**
  the character gallery had a refresh bug — each page created
  its own `CharacterRepository` with its own `version` notifier,
  so an edit made in the editor never refreshed the gallery
  behind it. See "Round 19" below.
- **Untested live:** everything UI (create a request/project,
  mark it done → Finished → Submit, references from device and
  URL, notes, the Commissions/Artworks mark cycle on Derpibooru
  and on FA, the calendar, reminders, the activity log, and the
  /tasks + /history mode branching) needs a real-device check.
  The Derpibooru uploader search was verified live from the
  mapping script; the FA gallery search cannot be reached from
  this VM (Cloudflare) and needs a real device with a signed-in
  FA account. The upgrade migration (schema v10 → v11 on
  install-over) is only verifiable by installing over the
  release build.

### Round 19 — character gallery refresh fix (2026-12-03)

Found while building round 18: the character gallery's
`version` notifier was per-instance, so each page
(gallery/detail/editor) created its own `CharacterRepository`
with its own notifier — an edit saved in the editor bumped
only the editor's notifier, and the gallery behind it never
refreshed (it looked like the edit had not saved). Fixed by
making the notifier static, the same pattern as the studio
repository: `CharacterRepository.version` is now shared by
every instance, and the gallery/detail pages listen to it
(`CharacterRepository.version.addListener`, no longer
`_repository.version`). The version test now asserts relative
increments (capturing `before`), since a static notifier
persists across tests in the same process. One mapping check
added; no schema change (still v11).

### Round 20 — manual upload to e621/e926 and blep.art (2026-12-03)

Round 2 of the publish feature: the same Upload page now posts
to e621, e926 and blep.art, next to the Philomena sites. blep.art
runs e621's API, so one implementation covers all three.

- Endpoint: `POST {host}/uploads.json` (multipart), verified
  against PostyBirb's e621 implementation and both sites' own
  `/help/api` pages (read live — the two pages document the
  identical contract): `login` + `api_key` as form fields, the
  file as `upload[file]`, tags space-joined as
  `upload[tag_string]`, rating as `upload[rating]` (`s`/`q`/`e`),
  description as `upload[description]`, sources as a single
  `upload[source]` field with URLs separated by `%0A` (max 10),
  and `upload[parent_id]` (empty — the app has no parent picker
  yet). Success is HTTP 200 with
  `{"success": true, "location": "/posts/<id>", "post_id": <id>}`;
  a post that already exists answers HTTP 412 with
  `{"success": false, "reason": "duplicate", "location": ...}`,
  and the page offers a "View original" link to it.
- Auth: the username + API key the account already stores as a
  Basic header (parsed back with `parseBasicAuth`); the shared
  Dio instance also sends the same credentials as the
  `Authorization` header, which the sites accept too. Only
  accounts with a stored API key are offered as targets.
- Form validation, before anything is sent: file type
  (JPG/PNG/GIF/APNG/WebM/MP4/WebP) and size (100 MB, 20 MB for
  GIF/APNG); at least 1 tag. Tags keep their underscores
  (`pinkie_pie` stays `pinkie_pie` — unlike Philomena, which
  reads them as spaces), and the Philomena rating words
  (`safe`/`suggestive`/`questionable`/`explicit`) are stripped
  from the tag list because they are not valid e621 tags — the
  rating picker sets the rating separately
  (`safe`→`s`, `suggestive`/`questionable`→`q`, `explicit`→`e`).
  e926 is SFW-only: selecting it with any other rating is a
  form error. The anonymous switch only shows when a Philomena
  target is selected — e621 and blep.art always post under the
  account. A file is only blocked at the form when no selected
  target accepts it; each target re-validates the file before
  its own upload, so an MP4 still reaches e621 while Derpibooru
  fails it with a clear per-target error.
- Pacing: uploads run one target after another, at least 5
  seconds apart. That spacing was documented in round 15 but
  never actually implemented — the loop awaited each upload
  without waiting between them — so this round adds it: it
  satisfies Philomena's one-upload-every-5-seconds limit and
  blep.art's 2 requests per second. e621 allows new uploaders
  only one post per minute until their first post is approved;
  that one is not waited out (a 60-second stall for every
  multi-target upload) — the site's 422 answer names the rule
  when it happens, and the error text says so.
- Errors: the `reason`/`message` fields are surfaced like
  PostyBirb's `getApiError`, with friendlier text for 401 (bad
  API key), 403, 422 (validation or the 1-per-minute throttle)
  and 429. Unknown tags fail server-side ("Tag … does not
  exist") — the site's message is shown; there is no pre-flight
  tag-existence check.
- Untested live: no real file has been uploaded from this
  machine (no API key here, and a bogus-key POST to
  `/uploads.json` never answers from this VM — bot wall or
  timeout — so the mapping script proves the route through
  each site's own `/help/api` page instead). A real upload
  still needs a real-device check with a real account.

### Round 21 — manual upload to FurAffinity (2026-12-03)

Round 3 of the publish feature: the same Upload page now posts
to FurAffinity. FA has no upload API, so it is a three-step
scraped web form, re-verified against PostyBirb's
fur-affinity implementation (every field and selector below
matches its code):

- Step 1: `GET /submit/` → scrape the form `key` from
  `#upload_form input[name="key"]` (fallback `#myform`, as
  PostyBirb does). Step 2: `POST /submit/upload` (multipart:
  `key`, `submission_type` = `submission`, `submission` = the
  file; a thumbnail is only sent when the file has a generated
  one — plain image uploads do not send it) → scrape the
  second `key` from `#myform input[name="key"]`. Step 3:
  `POST /submit/finalize` (urlencoded, built by hand so the
  folder ids go out as repeated `folder_ids[]` params, which
  Dio's map encoder does not do): `key`, `title` (max 60),
  `message` (the description — sent as plain text; FA's field
  takes BBCode and plain text is valid BBCode, the app has no
  Markdown-to-BBCode converter), `keywords` (space-joined,
  max 500 chars total), `rating` (`0` general / `2` mature /
  `1` adult — note the non-obvious order), `atype` = the theme
  (PostyBirb sets it from `options.theme`, default `1` — it is
  NOT the content type; that travels in step 2 as
  `submission_type`), `species`, `gender`, `cat` (the category,
  always sent here because FA uploads are images only),
  `folder_ids[]`, `scrap` (`1`), `lock_comments` (`on`).
  Success is a redirect URL containing `?upload-successful`;
  the new id is parsed from the `/view/<id>/` path. All three
  requests send `Referer: https://www.furaffinity.net/submit/`
  (PostyBirb's exact value).
- Auth: the `a` + `b` session cookies, same as the read
  adapter; only FA accounts with a stored session are offered
  as targets. A redirect to `/login` at any step means the
  session expired, and the error points at Edit account →
  Website session.
- Form (shown only when an FA target is selected): a title
  field (required, max 60 chars, prefilled from the file name
  when empty), category/theme/species/gender dropdowns (full
  lists from PostyBirb, except species — a curated subset of
  ~95 of ~400, default `1` Unspecified/Any plus the common
  species and every `(Other)` catch-all), scrap and
  lock-comments switches, and a folder picker
  (`MultiSelectFormField`) fed by `GET /controls/submissions`
  (`select[name=assign_folder_id]`, optgroups kept; best
  effort — any failure leaves the list empty and the upload
  goes to the root gallery). Keywords are the shared tag input
  converted like Danbooru's (underscores kept, Philomena
  rating words stripped — the rating travels separately),
  at least 3, at most 500 chars total. File: JPG/PNG/GIF
  only, max 10 MB (the tightest cap of all the sites).
- Dio only, no hidden-WebView fallback — deliberately. A file
  cannot cross the JS bridge (it would have to travel as a
  ~13 MB base64 script string for a 10 MB file), and a file
  input cannot be filled from JavaScript at all. This is a
  deviation from the fav toggle's "Dio is never the only path
  for writes" rule (FURAFFINITY.md, Fav toggle) — that rule is
  about the fav toggle; for uploads there is no second path.
  When a step is challenged, the error surfaces
  `furAffinityChallengeHelp` (re-run the website sign-in).
- Pacing: FA uploads are at least 70 seconds apart
  (PostyBirb's minimum post wait interval), tracked with its
  own timestamp in the page loop, cancellable like the 5 s
  wait. The site's flood answer ("Please wait N seconds…") is
  parsed and surfaced with the wait time when it still
  triggers.
- Errors: the `.redirect-message` error pages are parsed like
  PostyBirb's `processForError`; a CAPTCHA answer means the
  account has fewer than 11 gallery submissions, and the
  message says so plainly.
- Untested live: no FA path is reachable from this VM
  (Cloudflare 403s `/submit/` — the mapping script checks
  exactly that), and no file was ever uploaded from here. A
  real upload still needs a real-device check with a real
  session (see FURAFFINITY.md, "What Okami must test").

### Round 22 — creator data layer: manual published works, upload drafts, work links, reference categories, published URLs (2026-12-03)

Data layer only — no widgets yet. The next wave builds the
manual-entries UI, the Save/Schedule buttons on the Upload page
and the reference categories on top of these models; the public
API names below are the contract.

- **Storage** — schema v11 → v12 (`lib/app/data/storage.dart`,
  `studioTablesV12Sql`, run on fresh installs and under
  `if (from < 12)` on upgrade): three new raw-SQL tables —
  `studio_manual_published_table` (hand-recorded published works:
  host, post id, kind, title, post URL, thumbnail URL, local file
  in the app support directory's `studio_manual/` folder),
  `studio_drafts_table` (uploads saved for later or scheduled:
  title, local file in `studio_drafts/`, tags, Philomena rating
  word, description, sources, target identity ids, anonymous,
  the FurAffinity fields — category, theme, species, gender,
  scrap, lock-comments, folder ids — linked work id,
  `scheduled_at`, created/updated times) and
  `studio_work_links_table` (one published post linked to a
  request/project: work id, host, post id, URL, title, kind) —
  plus `category_type` / `category_value` on
  `studio_references_table` and `published_urls` (JSON, default
  `'[]'`) on `studio_works_table`. Same raw-SQL pattern as the
  other studio tables, no generated Drift code.
- **Models** (`lib/studio/data/`) — `ManualPublishedWork`
  (`host` '' and `postId` null mean a local file only, no source),
  `UploadDraft` (`scheduledAt` null = plain draft, set = scheduled;
  `fileName` null = file lost or never picked), `StudioWorkLink`,
  all in the existing model style (`fromRow` / `fromJson` /
  `toJson` / `copyWith`, `_epoch` fallback). `PublishedWorkKind`
  gains `artTrade('Art Trade')` (commission, artwork, artTrade).
  `StudioReferenceKind` gains `video('Video')`;
  `StudioReference` gains `StudioReferenceCategory`
  (`work`/`tag`/`custom`) with `categoryType` and `categoryValue`
  (tag string when tag, free text when custom, '' when work) — a
  legacy row without the columns defaults to `work` when it has a
  `workId`, else `custom`. `StudioWork` gains `publishedUrls`.
  (`copyWith` cannot clear a nullable field to null — same as
  `StudioWork.dueDate`, the editors build the model directly.)
- **Repository** (`StudioRepository`) — manual entries
  (`insert/update/delete/all/getManualPublished`, kind filter,
  `storeLocalManualFile` / `localManualFile` /
  `deleteLocalManualFile`, folder `studio_manual`), drafts
  (`insert/update/delete/all/getDraft`, `dueDrafts` — scheduled
  and due, oldest first — `storeLocalDraftFile` /
  `localDraftFile` / `deleteLocalDraftFile`, folder
  `studio_drafts`), work links (`insertWorkLink`,
  `deleteWorkLink`, `allWorkLinks`), references and works extended
  with the new columns, `setWorkPublishedUrls` and
  `markWorkPublished` (sets status to Published and appends the
  URL, once — no duplicates — one statement, one activity entry).
  Deleting a manual entry or a draft deletes its local file.
  Deleting a work now also deletes its work links and sets
  `work_id = NULL` on its drafts — a draft is the user's
  upload-in-progress and is never deleted with the work. Every
  write logs an activity entry (new sections `manual`, `draft`,
  `work-link`).
- **Helpers** (`lib/studio/data/links.dart`) —
  `uploaderSearchTag(host, username)`: Danbooru-family hosts
  (`e621.net`, `e926.net`, `blep.art`, via `isDanbooruUploadHost`)
  search by `user:<username>`; every other host keeps
  `uploader:<username>` (Philomena verified live: 11 posts on
  Derpibooru; FA keeps it too — its adapter translates it to
  `@username`). `parsePublishedPostUrl(url)` parses a post URL on
  a supported source into host, post id and canonical URL
  (Philomena hosts `/images/<id>`, e621 family `/posts/<id>`, FA
  `/view/<id>`; trailing slug, query and fragment ignored; null
  otherwise). `isYouTubeUrl(url)` recognises watch (including
  `music.youtube.com`), `youtu.be` and shorts links with a video
  id present. `manualPublishedUrl(host, postId)` builds the
  canonical post URL per host (unknown host → `https://<host>/`,
  never throws).
- **Scheduling semantics** — in-app only, like the Tasks
  reminders (round 18): a draft stores `scheduledAt`; nothing
  runs in the background and no OS notification is scheduled.
  The Upload page surfaces due drafts for the user to send.
- **Tests** (`test/studio/data/round22_test.dart`, 25 tests) —
  artTrade round-trip, manual CRUD + kind filter + local-file
  delete, draft CRUD + `dueDrafts` ordering + null `scheduledAt`,
  work-link CRUD + delete cascade (links gone, draft `workId`
  nulled), reference category round-trips + video kind, work
  `publishedUrls` + `markWorkPublished` (status, append, no
  duplicates), URL parser / uploader tag / YouTube cases for
  every host, and the migration proved against a real in-memory
  `AppDatabase` (fresh v12 tables) and by running the v12 SQL
  over a v11-shaped database. Local-file tests mock
  `path_provider`'s method channel to a temp dir. The mapping
  script pins the e621 `user:okamiarata` search live: 11 posts.
- **Compile note** — the new enum values made four exhaustive
  switches in `lib/studio/widget/published.dart` and
  `lib/studio/widget/references.dart` non-exhaustive, so this
  round adds only the missing arms there (artTrade filters like
  artwork on the existing search pages and its mark taps to
  unmarked; video gets a `video_library` tile icon). No widget
  behaviour or page was built — that is the widget wave's.
- **Untested live:** everything UI (manual entries, Save /
  Schedule on the Upload page, due drafts, reference categories
  and video references, published URLs on work details) needs a
  real-device check. The upgrade migration (schema v11 → v12 on
  install-over) is only verifiable by installing over the
  release build.

### Round 22 — Works / References / Finished UI (2026-12-03)

The widget wave on top of the round-22 data layer above — no
model or repository change, only the pages
(`lib/user/widget/drawer.dart`, `lib/studio/widget/works.dart`,
`references.dart`, `finished.dart`, new `unfinished.dart`
exported from the widget barrel), the pure UI logic tested in
`test/studio/widget/round22_ui_test.dart` (14 tests) and the
mapping-script source checks. The Submit picker
(`UploadPage(work: work)`, prefill + post-success
`markWorkPublished`) is the Submit part's — this wave only
calls it.

- **Mode icons** (`DrawerModeSwitcher` only — taps,
  persistence and refresh unchanged): the active mode is now
  unmistakable in every theme — filled icon variant on a full
  `primary` background with `onPrimary` foreground; inactive
  modes use the outlined variant with `onSurfaceVariant`
  foreground. The old `primaryContainer` / `onPrimaryContainer`
  pair read as unmarked in Okami's theme. Viewer
  `image`/`image_outlined`, creator `brush`/`brush_outlined`,
  characters `pets`/`pets_outlined`; tooltips and layout
  unchanged.
- **References: video** — a video reference is a video file
  from the device (same local-file flow as file references,
  file picker restricted to `FileType.video`), a video post URL
  from any supported source, or a YouTube link
  (`isYouTubeUrl` labels it on the tile and in the editor).
  The tile opens URL references in the browser; a local video
  file has no open button (a stored file name is not a URL —
  `isOpenableReferencePath` tells them apart). The kind help
  text says all three forms.
- **References: categories** — the editor gains a
  category-type selector (Work / Tag / Custom) with the matching
  field: Work → the existing linked-work dropdown (stores
  `workId`, value `''`); Tag → a tag text field (stores the tag
  in `categoryValue`, `workId` null); Custom → a free-text field
  (same storage). Opening an existing reference respects its
  stored `categoryType` (`initialReferenceCategory`); a new
  reference from a work detail page starts in Work, from the
  library in Custom. The page keeps the All + per-work chips and
  gains a second chip row with the tag/custom values present in
  the library (`#tag` for tags, plain text for custom); search
  now covers `categoryValue` too.
- **Projects/Requests linking** — the work detail page gains a
  **Published works** section next to References/Notes: the
  work's `StudioWorkLink`s (title, host, kind icon; tap opens
  the URL) with add/remove, plus the work's `publishedUrls`
  (from Finished/published marking) as tappable links under a
  "Published URLs" heading in the same section. Add offers
  pasting a post URL (parsed with `parsePublishedPostUrl` —
  anything else shows an error; title is `Post #<id> on <host>`
  since no post is fetched) or picking from the user's marked
  published works — all marks across hosts, read by looping
  `allMarks(host)` over the identities' hosts (the repository
  has no all-hosts read), kind taken from the mark, URL built
  with `manualPublishedUrl`. Kind defaults to artwork in the
  URL flow. References stay linked via `workId` as before.
- **Unfinished** — new `UnfinishedPage`
  (`lib/studio/widget/unfinished.dart`): all projects +
  requests NOT finished, i.e. status pending or inProgress,
  filtered client-side from `allWorks` by `isOpen`. Same list
  look as Finished (tile + tap to detail). The drawer entry is
  NOT in this wave — the parent adds it to
  `lib/app/data/navigation.dart`:
  `NamedRouterDrawerDestination(path: '/unfinished', name:
  'Unfinished', icon: const Icon(Icons.pending_actions),
  builder: (context) => const UnfinishedPage(), group:
  _drawerCreatorGroup, visible: _visibleInCreator)` (creator
  group, visible in creator mode).
- **Finished split** — the page now loads done works
  (`finishedWorks()`) and published works
  (`allWorks(status: published)`) and shows them under
  **Unpublished** (status done) and **Published** (status
  published only) with All / Unpublished / Published filter
  chips. Delivered is in NEITHER section — a delivered work is
  handed over, not waiting to be published, and stays on the
  Requests/Projects pages (the page says so under the chips).
  Each published entry shows its `publishedUrls` as tappable
  links plus an **Add URL** action: a post URL on a supported
  source is canonicalised (`parsePublishedPostUrl`), any other
  valid http(s) URL is stored as typed
  (`acceptManualPublishedUrl`, via `setWorkPublishedUrls`,
  de-duplicated); anything else shows an error. Submit on an
  unpublished (done) entry — on Finished and on the work detail
  page — now opens `UploadPage(work: work)` instead of the bare
  `UploadPage()`, so the form prefills from the work. Works
  uploaded via Submit and marked published appear under
  Published automatically via status.
- **Tests** (`test/studio/widget/round22_ui_test.dart`, 14
  tests) — reference filters (work, category value, search over
  title/note/path/categoryValue), category defaults (stored
  category kept, work preset → Work, library → Custom),
  openable-path detection, manual-URL acceptance (canonicalise
  / accept-as-typed / reject), the Finished split (delivered in
  neither section) and the Unfinished filter.
- **Untested live:** everything in this wave needs Okami's
  phone — mode icons now clearly marking the active mode in
  his theme; References video (file / post URL / YouTube) +
  tag/custom categories + the category chip row; linking a
  published work to a request/project by URL and from marks;
  Unfinished listing only open works; the Finished split
  (unpublished vs published, manual URL add, Submit from a
  done work prefilling the upload form).

### Round 22 — Submit part: back arrow, Save draft, Schedule, Submit picker (2026-12-03)

The Upload page builds on the round-22 data layer above — no
model or repository change, only the page
(`lib/upload/widget/page.dart`), a pure form ↔ draft mapping
(`lib/upload/widget/draft_form.dart`, tested in
`test/upload/widget/upload_draft_form_test.dart`, 10 tests) and
the mapping-script source checks.

- **Back arrow** — the page is a drawer destination (unique
  route, nothing to pop), so `DefaultAppBar` would only show the
  drawer button. It now passes an explicit `BackButton` leading:
  pop when the page was pushed (Finished / work detail), else go
  home with `pushNamedAndRemoveUntil('/', (_) => false)` — the
  same mechanism the drawer uses for Home.
- **Save draft** (app-bar save icon) — copies the picked file
  into `studio_drafts/` at save time via `storeLocalDraftFile`
  and stores only its name, with title (FA title, else file
  name, else "Untitled draft"), raw tag text, rating,
  description, sources, selected target ids, anonymous flag and
  all FA fields; a draft opened from a finished work keeps its
  `workId`. Saving a loaded draft updates it (`updateDraft`,
  tracked by its id) instead of duplicating it; an unchanged
  loaded file is reused, not re-copied, and a replaced or
  removed file drops the old copy.
- **Drafts section** — below the form (after the Upload button
  and the manual-upload note): every saved draft with title/file
  name, target count, saved date and a "Scheduled for <date>"
  badge when scheduled. Tap loads it back (file restored from
  `localDraftFile` as a `PlatformFile` with its stored path and
  size; a missing file still loads the metadata and says
  "original file missing — pick a file again", also as a hint in
  the file card). Delete asks first and deletes the local file
  too (`deleteDraft`). A loaded draft is marked "Loaded".
- **Schedule** (app-bar schedule icon) — date picker + time
  picker (same pattern as the Tasks reminder picker), then the
  draft is saved with `scheduledAt`. **In-app only: a scheduled
  upload does NOT run by itself** — the app has no background
  scheduler and schedules no OS notification. When the Upload
  page opens, `dueDrafts()` feeds a "Scheduled uploads due"
  card at the top listing due drafts with **Upload now** (loads
  the draft and starts the upload on its selected targets),
  **Reschedule** (new date/time, without loading the form) and
  **Cancel schedule** (clears `scheduledAt` — built directly,
  since `copyWith` cannot clear a nullable field — and keeps a
  plain draft). Not-yet-due drafts show their date in the drafts
  list. After a successful upload from a draft the draft is
  deleted (one-shot schedule: the least surprising behaviour)
  and the snackbar says so.
- **Submit picker** — `UploadPage({super.key, this.work})` with
  `work` a nullable `StudioWork?` (existing `const UploadPage()`
  call sites keep compiling; the Finished/detail buttons call
  `UploadPage(work: work)`). With a work, the title, tags and
  description are pre-filled and a banner says so; the file is
  still picked by hand. After a successful upload, each target
  that succeeded (this batch only) calls
  `_repository.markWorkPublished(work, resultUrl)` — the work
  is re-fetched before each call, because marking appends to the
  passed work's URLs and a stale copy would drop the previous
  target's URL — so the work appears in Finished/published with
  its URL(s); the Finished page refreshes via the repository
  version notifier.
- **Untested live:** back arrow from Submit (drawer → home,
  pushed → back to Finished); Save draft → reopen Upload →
  draft listed → load it → form restored incl. file; schedule a
  draft 2 minutes ahead → reopen Upload after the time → due
  card → Upload now works; cancel/reschedule; Submit picker
  from a finished work (prefill + after upload the work shows
  in Finished/published with its URL); draft deleted after a
  successful upload.

### Round 22 — published-works pages UI (2026-12-03)

The Commissions / Artworks / Art Trades pages
(`lib/studio/widget/published.dart`, tested in
`test/studio/widget/published_test.dart`, 15 tests) build on the
round-22 data layer above — no model or repository change, only
the page plus the mapping-script source checks.

- **e621 uploader-search fix** — the page used to build
  `'uploader:$username order:id_desc'` for every host, and e621
  answers that with nothing. It now builds the tags with
  `publishedWorksSearchTags(host, username)`, which uses the data
  layer's `uploaderSearchTag`: `user:<username>` on Danbooru-family
  hosts, `uploader:<username>` everywhere else. The live check
  already existed in the mapping script (e621 `user:okamiarata`
  → his 11 posts).
- **Art Trades as a third kind** — `PublishedWorksPage` accepts
  `PublishedWorkKind.artTrade` (title "Art Trades", default filter
  Art Trades). The old private `_MarkFilter` is now the public
  `PublishedWorkFilter` (all / commission / artwork / artTrade /
  unmarked, with `matchesPost` / `matchesManual` and
  `fromKind`) so the filter logic is unit-testable; the
  placeholder behaviour (artTrade filtering like artwork, tap to
  unmarked) is gone.
- **Categorize dropdown (replaces tap-to-cycle)** — the badge is
  now a `PopupMenuButton<PublishedWorkKind?>` listing all four
  options (Unmarked / Commission / Artwork / Art Trade) with the
  current one checked; picking one calls `setMark` / `clearMark`
  directly (host + post id). Icons stay handshake (commission)
  and palette (artwork); art trade is `Icons.swap_horiz`. Manual
  entries use the same menu minus Unmarked — a manual entry
  always has a kind — and update via `updateManualPublished`.
- **All sources at once, grouped by source + manual group** —
  the page lists every source identity with a username on a
  supported host (Philomena / Danbooru family / FurAffinity,
  `isPublishedWorksHost`); identities without a username or on
  other hosts are skipped, and with no source at all the page
  keeps the "Sign in to see your published works" empty state
  (now with an "Add manually" button). **Design chosen: one
  Client per identity, nested.** Each section builds its own
  client with `ClientFactory.create` (own `TraitsClient`, activated
  for that identity, so its denylist applies; rotated Philomena
  cookies persist back onto that identity) and scopes it with
  `Provider<Client>.value`, so the section's
  `PostPageQueryBuilder` — which reads its `Client` from context
  — runs that identity's own uploader search as an independent
  paged grid. All sections share the page's single
  `CustomScrollView` (each section returns a
  `SliverMainAxisGroup` of header + grid), so the filter chips
  apply across every section. The fallback (loading each source
  through a `PostClient` directly into a plain grid) was not
  needed: the nested provider works because every widget between
  the provider and the grid (`FilterControllerProvider`,
  `PostParamsController`, `PagedQueryBuilder`, `QueryFilter`) is
  render-object transparent. Caveat: post thumbnails still load
  through the app-wide image cache built from the *active*
  client's dio — fine for the public CDN thumbnails, but a
  thumbnail that needs another source's session would not load
  while that source is not active. Marks are loaded per host
  (`allMarks` per section host) and refreshed on the repository
  version notifier.
- **Manual adds** (+ button in the app bar, "Add manually" in
  the empty state) — a dialog with a category picker, then either
  a post URL or a picked file. **By URL:** the URL is parsed with
  `parsePublishedPostUrl`; an unsupported URL shows an inline
  error and nothing is stored. **Title/thumbnail resolution
  path: resolved at add time through the client of the identity
  on that host** (a temporary per-identity client built the same
  way as the sections, `client.posts.get(id:)` — so FurAffinity
  titles resolve too, since the FA parser puts the submission
  title in the post description — disposed right after); the
  title is the post description's first non-empty line, cut to 80
  characters, and the thumbnail is `post.preview ?? post.sample`.
  When no identity on that host is configured, or the fetch
  fails, the entry stores `Post #<id> on <host>` with no
  thumbnail — the tile still shows title + host + kind. **By
  file:** `FilePicker` (images, one file), copied into
  `studio_manual/` via `storeLocalManualFile`, title is the file
  name without its extension. Tiles show the local image via
  `Image.file` (`localManualFile`) or the thumbnail via
  `Image.network`, with a placeholder icon when neither exists;
  tapping a URL entry opens it in the browser (`launch`), tapping
  a local file opens it full-screen (`InteractiveViewer` page).
  Delete asks first and deletes the local file too
  (`deleteManualPublished`).
- **Art Trades drawer route:** added during integration in
  `lib/app/data/navigation.dart` (`path: '/art-trades'`, icon
  `Icons.swap_horiz`, `PublishedWorksPage(kind: PublishedWorkKind.artTrade)`,
  creator group, visible in creator mode), placed with the other
  published-works destinations.
- **Untested live:** e621 Commissions now listing Okami's 11
  uploads (`user:okamiarata`); the Art Trades page + filter;
  the dropdown (pick each option directly, incl. Unmarked
  clearing the mark); all-sources grouping (Derpibooru + e621 +
  FA accounts together, each section under its own header);
  manual add by URL (Derpibooru / e621 / FA links, incl. the
  fallback title when the post cannot be resolved) and by file;
  manual re-categorize and delete (local file removed too).

### Round 22 — Request price, Project budget, Custom Requests templates, price calculator (2026-12-03)

- **Request price / Project budget (schema v13)** — `StudioWork`
  gains nullable `price`, `budget` and `templateId`
  (`studioTablesV13Sql`, `ALTER TABLE studio_works_table ADD COLUMN`
  for each, run on fresh installs and under `if (from < 13)`).
  Requests (and trades / personal works) use `price`; projects use
  `budget` instead — never both. The technique field (free text)
  and the urgency level were already stored and are reused, not
  duplicated. `WorkEditorPage` shows a numeric Price field for
  non-projects and a Budget field for projects (empty = null,
  negative / non-numeric rejected); the detail page shows a
  `Price: USD …` / `Budget: USD …` chip plus a "Calculate price" /
  "Calculate budget" button.
- **Custom Requests templates** (`lib/studio/data/template.dart`,
  `studio_templates_table`) — `StudioTemplate` (name, type, cost,
  medium digital/traditional, created/updated). The 14 types come
  from Okami's brief, grounded in the furryguides.com 2026 guide,
  VGen listings and artist price pages: Icon / Headshot, Bust,
  Half-Body (Middlebody), Fullbody, Reference Sheet, Chibi, Full
  Illustration / Scene, Wallpaper, Animated Icon, YCH, Emotes /
  Stickers pack, Sketch, Custom Character Design, Badge. The cost
  defaults to 0 and is editable per template — **no dollar amounts
  are hard-coded anywhere**; the artist sets their own prices.
  `CustomRequestsPage` (creator mode, `/custom-requests`) lists the
  templates with create / edit / delete; each template's popup menu
  offers "Use as new Request" (opens `WorkEditorPage` pre-filled,
  price = template cost, `templateId` kept) and "Use as new
  Project" (same, but budget = template cost instead of a price).
  A Request created from a template keeps the link via
  `StudioWork.templateId`.
- **Price calculator** (`lib/studio/data/quote.dart`,
  `studio_quotes_table`, `PriceCalculatorPage` at `/calculator`) —
  `StudioQuote` (work_id nullable, kind request/project, currency,
  base label + amount, services/materials as JSON line lists,
  rush_type flat/percent + value, shipping). Total =
  base + services + materials + rush + shipping, shown live:
  base from a commission type, a saved template (fills label +
  cost) or a custom label + amount; service suggestions
  (additional character, background simple/detailed, extra
  views/outfits, accessories, NSFW fee) and material suggestions
  (paper, paints, canvas, pencils, markers), all lines
  editable/removable plus free-form custom lines; rush as a flat
  amount or a percentage of the subtotal (user picks); one shipping
  line. For projects the page works as a budget planner: the total
  estimate is shown against the project's budget (remaining /
  over). Attach saves the quote linked to the work and sets the
  work's price (request) or budget (project); re-attaching updates
  the work's latest quote instead of adding another; re-opening
  with a work pre-fills from that quote; standalone offers a work
  picker. Currency is a plain editable label (default `USD`) — not
  a converter, amounts are never converted.
- **Currency caveat:** the quote stores the currency label but the
  work stores no currency, so the work-detail chip always shows the
  `USD` label — if Okami calculates in another currency and
  attaches, the number is right but the chip still says USD.
- **Tests** (`test/studio/data/round22_pricing_test.dart`, 20 tests)
  — the 14 template types and labels, quote math (subtotal, rush
  flat vs percent, total), repository round-trips for templates and
  quotes, and the v12 → v13 migration.
- **Untested live:** the Price field on a Request and the Budget
  field on a Project (editor + detail chip); creating / editing /
  deleting a Custom Requests template, editing its cost, "Use as
  new Request" pre-fill (incl. price + template link) and "Use as
  new Project" (budget instead of price); the calculator (all line
  types, rush flat vs %, live total, project estimate vs budget,
  attach setting price/budget, currency label edit).

### Round 22 — FanArts + NSFW flag on published works (2026-12-03)

- **FanArts as a fourth kind** — `PublishedWorkKind` gains `fanArt('Fan Art')` (appended after `artTrade`; existing order kept). `PublishedWorksPage` accepts `kind: fanArt` (title "Fan Arts", default filter Fan Arts); `PublishedWorkFilter` gains `fanArt('Fan Arts')`; the categorize menu lists all five options (Unmarked / Commission / Artwork / Art Trade / Fan Art, heart icon `Icons.favorite`); the manual-add dialog's category picker gains Fan Art. The two exhaustive kind switches in `lib/studio/widget/works.dart` (work-link icons) gain a `fanArt => Icons.favorite` arm. The marks table needs no new column for the kind (already a column). **FanArts drawer route:** added during integration in `lib/app/data/navigation.dart` (`path: '/fan-arts'`, icon `Icons.favorite`, `PublishedWorksPage(kind: PublishedWorkKind.fanArt)`, creator group, visible in creator mode), placed with the other published-works destinations.
- **NSFW flag (schema v14)** — `studio_published_table` and `studio_manual_published_table` gain `nsfw INTEGER NOT NULL DEFAULT 0` (`studioTablesV14Sql`, run on fresh installs and under `if (from < 14)`; existing rows read as SFW). `PublishedWorkMark` and `ManualPublishedWork` gain `bool nsfw` (default false; `fromRow` tolerates rows without the column, `toJson`/`copyWith` carry it). `StudioRepository.setMark` gains `{bool? nsfw}` — null keeps the stored flag on re-mark; new `setMarkNsfw(host, postId, nsfw)` flips only the flag; `allMarks` keeps its `Map<int, PublishedWorkKind>` signature (the works-page link picker still uses it) and new `allMarkDetails` returns the full `Map<int, PublishedWorkMark>` for the pages.
- **Deriving the flag** — `effectivePublishedNsfw({mark, rating})`: a stored mark's flag wins (explicit override beats the rating either way); with no mark the rating decides (`rating != Rating.s`, i.e. questionable/explicit = NSFW). The rating is available on every source: e621's `rating` field, Philomena's rating tags (`explicit` → e, `questionable`/`suggestive` → q, else s), FurAffinity's content rating — all mapped onto `Rating` by the post parsers.
- **Setting the flag** — the manual-add dialog has an NSFW checkbox (URL and file adds); on any marked detected work or manual entry the categorize menu has a checkable NSFW row below a divider that flips the stored flag without re-categorizing. An unmarked detected post has no stored flag to flip (its NSFW state comes from its rating), so the NSFW row shows the derived state disabled until the post is categorized; `setMarkNsfw` is a no-op without a mark.
- **Hiding — NEW setting, no existing one to reuse** — the app has no global NSFW switch: the only existing content hiding is the per-identity tag denylist (`Traits.denylist`, matched by `PostFilter` — a user can blacklist `rating:e` / `rating:q` per source, but that is per-source, needs the tag syntax, and never covers manual entries). So this adds a new global `Settings.hideNsfwPublished` (default off) with a "Hide NSFW works" switch in Settings under a new Creator section. When on, `publishedWorkShown(hideNsfw:, isNsfw:)` removes NSFW works from every section and the manual group on all four pages (detected: mark-or-rating; manual: own flag). Reason: creator mode doubles as a portable portfolio to show clients.
- **Untested live:** the Fan Arts page + filter + dropdown entry; NSFW flag set on a manual add (URL/file) and edited on an existing work (marked post, manual entry); with "Hide NSFW works" on, NSFW works disappear from all four portfolio pages (and reappear when off); derived flags on Okami's e621/Derpibooru/FA uploads (explicit/questionable hidden, safe shown).

### Round 22 — medium: Digital / Tradicional / Mixed Media (2026-12-03)

Every work in the creator sections can now be categorized by
medium — Digital, Tradicional or Mixed Media — on top of the
free-text technique: the medium is the high-level category, the
technique is the specific one (e.g. "acuarela" or "Clip Studio
Paint"). The medium is local-only: no source exposes it
reliably, so nothing is mapped from Philomena, e621 or
FurAffinity — a detected post starts unset and the user sets it
by hand.

- **Model** (`lib/studio/data/medium.dart`, new) — `StudioMedium`
  (`digital` / `traditional` / `mixed`, labels "Digital" /
  "Tradicional" / "Mixed Media", stored by enum name, `fromName`
  returns null for unknown names) plus `studioMediumMatches`
  (null filter = All shows everything; a medium chip shows only
  that medium — unset works appear under All only). Kept separate
  from `StudioTemplateMedium`: templates only have digital /
  traditional, no mixed. The field is nullable on all four
  models (`PublishedWorkMark`, `ManualPublishedWork`,
  `StudioWork`, `StudioReference` — `fromRow` reads the
  `medium` column, `toJson` writes `medium?.name`), and every
  `copyWith` gains a `clearMedium` flag, since copyWith cannot
  set a nullable field to null on its own.
- **Schema v15** (`lib/app/data/storage.dart`,
  `studioTablesV15Sql`, run on fresh installs and under
  `if (from < 15)` on upgrade) — a nullable `medium TEXT` column
  on `studio_published_table`, `studio_manual_published_table`,
  `studio_works_table` and `studio_references_table`. Existing
  rows read as unset.
- **Repository** (`lib/studio/data/studio_repository.dart`) —
  the column is in the insert/update column lists of works,
  references and manual entries; `setMark` takes an optional
  `medium` and keeps the stored one when it is not passed (same
  pattern as the NSFW flag), and `setMarkMedium` sets or clears
  only the medium of a marked post (no-op without a mark, like
  `setMarkNsfw`).
- **Published pages** (`lib/studio/widget/published.dart`) — a
  second chip row (All media / Digital / Tradicional / Mixed
  Media) filters the loaded posts (by the mark's medium) and the
  manual group (by the entry's medium) across all sections; the
  tile badge menu gains a Medio section (Sin definir / Digital /
  Tradicional / Mixed Media) that sets the stored medium without
  changing the kind — disabled for unmarked posts, which have no
  stored medium to set, like the NSFW row; the add-manually
  dialog gains an optional Medio picker (may be left unset).
- **Requests / Projects** (`lib/studio/widget/works.dart`) — a
  medium chip row next to the status chips, the medium shown on
  the work detail page ("Medio: …" chip) and in the list tile
  subtitle, and a Medio picker in `WorkEditorPage` (same editor
  for requests and projects, before the Technique field). The
  "precio" / "presupuesto" wording is untouched.
- **References** (`lib/studio/widget/references.dart`) — a
  medium chip row, the medium in the tile subtitle, and a Medio
  picker in the reference editor. The picker shows for every
  kind: a file, image URL, link or video reference all point at
  a work, so all of them can carry a medium.
- **Tests** (`test/studio/data/medium_test.dart`, new, 18 tests)
  — enum round-trip and labels, `studioMediumMatches`,
  model row round-trips (incl. legacy rows without the column
  reading as unset), `filterReferences` with a medium, repository
  round-trips (mark keep/override, `setMarkMedium` set/clear/
  no-op, manual/work/reference insert + update), and the v14 →
  v15 migration (fresh DB has the columns, old rows stay unset).
  The sibling's `fanart_nsfw_test.dart` version assertion moved
  14 → 15. `test/studio/data/` plus
  `test/studio/widget/published_test.dart` (122 tests) and
  `test/studio/widget/round22_ui_test.dart` (14 tests) pass;
  `flutter analyze` is clean on the changed files.
- **Untested live:** set the medium on a manual add (by URL and
  by file), edit it on a detected e621 work from the tile menu
  (incl. Sin definir clearing it), the medium chips on the
  Commissions / Artworks / Art Trades / Fan Arts pages, the
  Requests page and the Projects page, a Request/Project medium
  in the editor and on the detail page, and a reference medium
  in the editor and on the References page.

### Round 24 — A/B/C (modos: switcher, home/search por modo) (2026-12-03)

Worker 1 of round 24 (this workstream only — studio, feeds,
characters-sync and new source adapters belong to other
workers). Three parts, all on the mode system from round 16:

- **A. Iconos de modo con el color primario del tema.**
  CORRECCIÓN de Okami (2026-12-03): la primera versión de este
  punto daba a cada modo un color propio (viewer `#29ABE2`,
  creator `#FB8C00`, characters `#EC407A`, feeds `#43A047` en
  `DrawerMode.color`) y eso NO es lo que Okami quiere — el
  problema que reportó es que el icono activo solo se rellenaba
  (filled) sin colorearse. La regla correcta: los iconos de modo
  NO llevan un color distinto cada uno; todos usan UN SOLO color
  de activo, el primario/acento del tema. El icono del modo activo
  CAMBIA DE COLOR: el glifo mismo toma `colorScheme.primary`
  (relleno + color), sobre un tinte de ese mismo primario (16% de
  opacidad) que ayuda a la legibilidad. Los inactivos quedan en su
  variante outlined, sin color (`onSurfaceVariant`). El 4º modo
  Feeds sigue la misma regla. El getter `color` por modo se
  eliminó de `DrawerMode` (no lo usaba nada más) para no dejar
  código muerto; quedan los getters `icon`, `outlinedIcon` y
  `label`, que usa el `DrawerModeSwitcher`. Añadido
  `DrawerMode.feeds` (icono `Icons.rss_feed` /
  `Icons.rss_feed_outlined` — la variante outlined sí existe).
  El comentario del enum y el de `Settings.drawerMode` se
  actualizan: los modos ya no "solo cambian el menú del drawer"
  — también deciden qué Home/Search abre cada ruta y si se
  muestra el selector de fuente.
- **B. Selector de fuente oculto fuera del modo viewer.** En
  creator, characters y feeds el `IdentitySwitcherButton` no
  aparece ni en Home ni en el resto de páginas; en viewer sigue
  exactamente igual. Se resuelve en `DefaultAppBar` y
  `DefaultSliverAppBar` (`lib/shared/widget/appbar.dart`):
  `showSwitcher = showIdentitySwitcher && drawerMode == viewer`,
  así la regla cubre todas las páginas sin tocar cada call-site,
  y el opt-out explícito actual (home, add/edit account,
  selection-mode, etc.) se respeta: el switcher solo aparece en
  viewer Y cuando el call-site no lo desactiva. El título del
  Home de viewer (el switcher como título) no necesita un caso
  especial: en los demás modos el Home es otra página.
- **C. Home y Search por modo.** Ramificación por modo al abrir
  la ruta, mismo patrón que `/tasks` y `/history` (la rama se
  decide en el `builder` del destino en
  `lib/app/data/navigation.dart`):
  - Viewer sin cambios: Home = `HomePage` (feed de la fuente),
    Search = `PostsPage`.
  - Creator: Home = `CreatorHomePage` (nueva,
    `lib/studio/widget/creator_home.dart`) — panel local del
    estudio: "At a glance" con obras abiertas, terminadas,
    referencias y notas (cada tarjeta abre su sección) y
    actividad reciente (`StudioRepository.allActivity`, 15
    últimas, mismo mapeo sección → icono que
    `StudioHistoryPage`). Search = `CreatorSearchPage` (nueva)
    — búsqueda local por título/requester/descripción/técnica/
    tags en works, título/nota en referencias y título/cuerpo en
    notas (`studioMatchesQuery`: todas las palabras deben
    aparecer); un work abre su detalle, una referencia o nota
    abre su sección. Nada toca la fuente. La detección de
    subidas del usuario en sus fuentes en modo creador YA EXISTE
    (Commissions/Artworks multi-fuente, ronda 22): no se rehace.
  - Characters: Home = `CharactersHomePage` (nueva) — vista
    resumida, no una segunda galería: contadores por tipo, 6
    personajes actualizados recientemente y botón a la galería
    completa. Search = `CharactersSearchPage` (nueva) — por
    nombre/especie/tags/tipo, mismo criterio que la galería: el
    matcher se extrajo a `characterMatchesQuery` en
    `lib/studio/data/character.dart` y la galería lo reutiliza.
    Ambas páginas comparten el `CharacterListTile` (fila con
    imagen principal, nombre y tipo • especie; abre el detalle).
  - Feeds: Home y Search apuntan a `FeedsPlaceholderPage`
    (nueva, `lib/studio/widget/feeds_placeholder.dart`), un
    envoltorio fino de `StudioPlaceholderPage`, y el menú del
    modo feeds tiene solo la entrada Feeds (`/feeds`, grupo
    `'feeds'`) + el bloque inferior compartido. LA PÁGINA FEEDS
    REAL LA HACE OTRO TRABAJADOR (W3): para sustituir el
    placeholder basta cambiar los builders en
    `navigation.dart` de `FeedsPlaceholderPage` a la página real
    y borrar `feeds_placeholder.dart`, sin tocar la ramificación.
- **Salvedad conocida (branch-on-open).** Igual que `/tasks` y
  `/history`: cambiar de modo estando en la página mantiene la
  página vieja hasta navegar fuera y volver — la rama se decide
  al abrir la ruta, no al cambiar el modo. Lo mismo vale para el
  switcher de fuente (B): las app bars sí reaccionan al cambio
  de modo porque hacen `watch` del setting, pero la página en sí
  (Home/Search) no cambia hasta reabrir la ruta.
- **Punto de extensión para materiales.** La tabla de materiales
  la crea OTRO trabajador en esta misma ronda; no se toca ni se
  referencia todavía. El feed del creador se construye solo con
  lo que ya existe en `lib/studio` (works, requests, projects,
  finished, references, notes, activity). `CreatorHomePage`
  lleva un comentario `EXTENSION POINT` marcando dónde añadir el
  contador de materiales y sus entradas recientes cuando la
  tabla exista.
- **Archivos tocados:** `lib/app/data/drawer_mode.dart` (feeds +
  getters), `lib/settings/data/settings.dart` (comentario),
  `lib/user/widget/drawer.dart` (switcher: activo en primario
  del tema),
  `lib/shared/widget/appbar.dart` (switcher solo en viewer),
  `lib/app/data/navigation.dart` (ramas Home/Search, destino
  `/feeds`), `lib/studio/data/character.dart`
  (`characterMatchesQuery`), `lib/studio/widget/gallery.dart`
  (usa el matcher), nuevos `lib/studio/widget/creator_home.dart`,
  `creator_search.dart`, `characters_home.dart`,
  `characters_search.dart`, `feeds_placeholder.dart` (exportados
  en `widget.dart`); `tool/philomena_mapping_check.py` (11
  checks round 24 + actualización de 2 checks antiguos que
  contaban el menú y el estilo del switcher de la ronda 22).
  No se tocan `lib/app/data/storage.dart` (schema),
  `lib/studio/` fuera de lo listado, ni
  `lib/identity/data/presets.dart`.
- **Tests** (nuevos): `test/app/data/drawer_mode_test.dart` (7
  tests: feeds con sus iconos, relleno ≠ outlined en cada modo,
  labels, y 3 widget tests del switcher: el activo toma el
  primario del tema sobre un tinte de ese color, los inactivos
  son outlined en `onSurfaceVariant`, y al tocar un modo se
  recolorea él y se descolorea el anterior) y
  `test/studio/data/mode_search_test.dart` (7 tests:
  `characterMatchesQuery` y `studioMatchesQuery`).
  `test/app` + `test/studio`: 192 tests, todos pasan.
- **Verificación:** `python3 tool/philomena_mapping_check.py`
  516/516 (los 11 checks round 24 en verde; el check live de
  tendencias de FxTwitter falló una vez por inestabilidad del
  servicio y pasó en la segunda corrida); `flutter analyze`
  limpio en los archivos tocados; `dart format` aplicado a los
  Dart cambiados no generados.
- **Corrección del punto A (2026-12-03, tras la revisión de
  Okami):** los colores por modo se eliminan (ver punto A
  arriba); re-verificado tras la corrección:
  `python3 tool/philomena_mapping_check.py` 527/527 (los 3
  checks round 24 del punto A actualizados a la nueva regla),
  `flutter analyze` limpio en los archivos tocados, `dart format`
  sin cambios, `flutter test test/app/data/drawer_mode_test.dart`
  7/7.
- **Untested live:** el color del icono activo en temas claro /
  oscuro / AMOLED en un dispositivo real; que el selector de
  fuente desaparezca al cambiar a creator/characters/feeds y
  vuelva en viewer; las páginas nuevas de Home/Search con datos
  reales (estudio vacío y con contenido); la salvedad de
  branch-on-open (cambiar de modo en la página y volver).
- **Pendiente para W3:** la página real de feeds (lectura de
  items suscritos y búsqueda dentro de ellos) sustituyendo a
  `FeedsPlaceholderPage` en los tres builders de
  `navigation.dart` (`/`, `/search`, `/feeds`).

### Round 24 — D/E/F (custom requests v2, materiales, YCH) (2026-12-03)

Worker 2 of round 24 (this workstream only — feeds, páginas útiles,
personajes-sync y adaptadores de fuentes nuevas pertenecen a otros
trabajadores). Schema 15 → 16 (`studioTablesV16Sql`, `if (from < 16)`
en `onUpgrade`, mismo patrón que los bloques v14/v15).

- **D. Custom Requests v2.**
  - **D1 — Usar plantilla en el editor de Request:** el editor
    (`WorkEditorPage`) tiene un selector "Use a Custom Request
    template" que autorrellena tipo, precio/presupuesto, moneda,
    medio, software y materiales de la plantilla (el título y el
    solicitante quedan en manos del artista). "Use as new Request /
    Project" desde la plantilla hace lo mismo al crear el trabajo.
  - **D2 — Tipos personalizados:** `StudioTemplateType` gana
    `other('Other (custom)')` (15 tipos en total). Al elegirlo se
    escribe el tipo y se guarda en `studio_custom_types_table`
    (`StudioRepository.insertCustomType`, deduplicado sin
    distinguir mayúsculas — la UNIQUE de SQLite sí distingue, así
    que se comprueba antes con `COLLATE NOCASE`), y después aparece
    en el desplegable de tipo de la plantilla y del editor de
    trabajo (`StudioWork.requestType` guarda la etiqueta visible).
  - **D3 — Moneda:** `StudioCurrency` con 12 monedas (MXN, USD,
    COP, EUR, GBP, BRL, ARS, CLP, PEN, JPY, CAD, AUD); solo se
    guarda el código ISO y se muestra símbolo + código (varias
    comparten `$`, así que el código es lo que desambigua:
    `$ 45.00 MXN`). Selector en plantilla, request y calculadora.
    Las plantillas nuevas son MXN por defecto; las existentes
    conservan su moneda y leen USD donde no la tienen (columna
    ausente pre-v16). La calculadora totaliza en la moneda del
    request/plantilla.
  - **D4 — Software digital:** `StudioSoftware` (Clip Studio Paint,
    Photoshop, Krita, Procreate, Procraft, GoPaint, Affinity, GIMP,
    Blender, Figma, MediBang, ibisPaint, Other personalizable con
    texto libre). Se guarda por plantilla/request, solo se ofrece
    cuando el medio es digital, y se muestra en el detalle de la
    plantilla y del trabajo.
  - **D5 — Plantillas con imágenes y mosaico:** la plantilla puede
    tener imágenes (archivo del dispositivo, copiado a
    `studio_templates/`, o URL — mismo patrón `CharacterImage` que
    los personajes). La lista de Custom Requests es un mosaico
    (`GridView`, 2 columnas, primera imagen como portada); el
    detalle (diálogo) muestra todas las imágenes, tipo, coste,
    software y materiales.
  - **D6 — Materiales en tradicional:** plantilla/request
    tradicional lista materiales de la biblioteca (`WorkMaterial`:
    instantánea de nombre/precio/moneda en el momento de elegir,
    no referencia viva — cambiar el precio en la biblioteca no
    reescribe comisiones viejas).
- **E. Materiales y Proveedores.**
  - Nueva sección "Materials" (`/materials`, icono
    `Icons.inventory_2`) justo debajo de Tasks en el bloque
    inferior del drawer, en todos los modos (grupo settings).
  - Tablas v16: `studio_materials_table` (nombre, categoría,
    imágenes local/URL, tags JSON, precio + moneda, proveedor/
    página, enlace, contacto, stock) y
    `studio_material_categories_table` (el usuario crea/renombra/
    borra categorías; renombrar actualiza los materiales,
    borrarla solo la quita de la lista — los materiales conservan
    su texto de categoría). Página con búsqueda por nombre/tags/
    categoría/proveedor, filtros por proveedor y por categoría,
    alta/edición/borrado, y gestión de categorías. Los tags de
    materiales se buscan en el modo creador: `CreatorSearchPage`
    tiene sección Materials (por nombre/tags/categoría/proveedor)
    y `CreatorHomePage` muestra el contador de materiales y su
    actividad (se consume el EXTENSION POINT que dejó W1).
  - **Casilla de precio del material:** cada material elegido
    lleva "Include its price in the cost", activada por defecto.
    La intención principal de la lista es el control de stock y
    saber qué se necesita para cada comisión — el cobro es el
    valor por defecto, no el motivo de la lista (documentado en
    `WorkMaterial` y en `WorkMaterialsPicker`, no solo aquí).
  - **Regla de moneda mezclada (calculadora):** no hay tipos de
    cambio ni conversión inventada. `StudioQuote.total`/`subtotal`
    cubren solo la moneda de la cotización; `totalsByCurrency`
    agrupa lo demás por moneda y la calculadora muestra cada total
    con una advertencia ("Mixed currencies — totals are grouped
    by currency, nothing is converted"). Las líneas de material
    sin incluir (`includeInTotal: false`) no suman en ningún
    total. La calculadora además añade materiales desde la
    biblioteca (con su moneda) y su casilla de inclusión.
- **F. Categorías de obras publicadas.** `PublishedWorkKind` gana
  `ych('YCH')`, con página propia (`/ych`, drawer de creador) y
  filtro propio. El filtro queda: All, Commissions, Artworks,
  Art Trades, Fan Arts, YCH, Uncategorized — la chip "Unmarked"
  se renombra a "Uncategorized" (también en el menú de la insignia
  y en `allowUncategorized`). Se mantiene la separación por fuente
  y los filtros SFW/NSFW y de medio.
- **Archivos tocados:** nuevos `lib/studio/data/currency.dart`,
  `software.dart`, `material.dart`, `custom_type.dart`,
  `lib/studio/widget/materials.dart`,
  `test/studio/data/round24_def_test.dart`;
  `lib/studio/data/{template,work,quote,published}.dart`,
  `lib/studio/data/data.dart`, `lib/studio/data/studio_repository.dart`,
  `lib/app/data/storage.dart` (schema 16),
  `lib/app/data/navigation.dart` (`/materials` bajo Tasks, `/ych`),
  `lib/studio/widget/{templates,works,calculator,creator_home,creator_search,history,published,widget}.dart`,
  `tool/philomena_mapping_check.py` (11 checks D/E/F nuevos; 6
  checks viejos actualizados: menú de creador 13→14, tipos 14→15,
  formato de moneda en chips/calculadora, `allowUnmarked`→
  `allowUncategorized`, schema 15→16), `test/studio/data/
  {round22_pricing,medium,fanart_nsfw}_test.dart` y
  `test/studio/widget/published_test.dart` (expectativas
  actualizadas a los cambios intencionales).
- **Tests** (nuevos, 29 en `round24_def_test.dart`): monedas (12
  códigos, símbolo + código, fallback USD), software (13 valores,
  etiqueta personalizada), tipo Other y `displayType`, round-trip
  de plantilla/trabajo con los campos nuevos y lectura legacy,
  materiales (modelo, matcher, CRUD/filtros/stock, categorías,
  tipos personalizados, actividad), cotización con monedas
  mezcladas, YCH/Uncategorized, y migración v15→v16 en base
  real en memoria (tablas y columnas nuevas; la plantilla vieja
  sigue leyendo con su coste y USD). `test/studio`: 173 tests,
  todos pasan; `test/app`: 48, todos pasan.
- **Verificación:** `python3 tool/philomena_mapping_check.py`
  527/527 (516 previas + 11 nuevas); `flutter analyze` limpio en
  `lib/studio/`, `lib/app/data/storage.dart` y
  `lib/app/data/navigation.dart`; `dart format` aplicado a los
  Dart cambiados no generados.
- **Untested live:** el mosaico de plantillas y el detalle con
  imágenes reales, el selector de plantilla en el editor con
  datos reales, la página de Materiales en un dispositivo (cámara/
  selector de archivos), y la página YCH con subidas reales.
- **Decisiones donde la especificación dejaba huecos:**
  - La moneda mezclada se agrupa por moneda, no se convierte
    (no hay fuente de tipos de cambio en la app; inventar uno
    sería peor que mostrar dos totales).
  - Los materiales de una plantilla/request son instantáneas,
    no referencias vivas, para no reescribir costes viejos.
  - La casilla de precio es por material (no global por request):
    una comisión puede necesitar papel que se cobra y un regalo
    que no.
  - El tipo personalizado se guarda como etiqueta de texto en el
    trabajo (`requestType`), no como enum, para que sobreviva
    aunque el tipo se borre de la lista.

### Round 24 — Nitter images fix (2026-12-03)

Fix pequeño e independiente: las imágenes de la búsqueda de
Nitter no cargaban. Causa: Nitter sirve su media con URLs
relativas de su proxy (`/pic/orig/…`, `/vid/…`) y el parser las
guardaba tal cual, sin host. El fix pasa la base de la instancia
por el hilo (cliente → `twitterSearchPageFromHtml(html, instance)`
→ `twitterPostFromNitterItem(item, instance)`) y absolutiza
`file`/`sample`/`preview` y los URLs de vídeo (`a.video-download`,
`video source`, `video poster`); las variantes small/medium se
derivan de `/pic/orig/…` como las codifica el propio `<img>` de
Nitter. Instancia por defecto → `https://nohup.cz` (la primera
que Okami verificó en su teléfono; `nitter.jaydenha.uk` da 403
desde la VM y queda en sugerencias — ver la subsección de
instancias abajo). Evidencia: HTML real de
`https://nohup.cz/search/?q=furry+art&f=tweets` (curl con UA de
navegador, 200, 18 timeline-items) guardado como fixture
permanente `test/post/data/fixtures/twitter/search-nohup-real.html`;
detalle y pruebas en TWITTER.md (sección «Round 24 fix»).
Verificación: `python3 tool/philomena_mapping_check.py` (checks
nuevos round 24 en verde, incluido el live check de nohup.cz con
200), `flutter test test/post/data/twitter_test.dart` 32/32,
`flutter analyze` limpio en los archivos tocados.

### Round 24 — H/I: modo Feeds y Páginas útiles (2026-12-03)

Cuarto modo (`DrawerMode.feeds`, icono `rss_feed`): la página
Feeds agrega items de los feeds RSS/Atom/RDF/JSON Feed suscritos
(tabla `feeds`, schema v16), con categorías News, Music, Videos,
Projects, Games, Community y General; refresco manual, errores
legibles por feed, tap abre el enlace en el navegador. El parser
(`lib/studio/data/feed_parser.dart`, paquete `xml`) soporta RSS
2.0, Atom, RDF y JSON Feed 1.0, detecta el kind por item
(article/video/audio) y usa `jpmonette/feed` como referencia de
formatos y `nmdias/FeedKit` como referencia de parsing. Vías
multimedia sin claves personales: RSS de canales de YouTube
(`youtube.com/feeds/videos.xml?channel_id=…`; `@handle` no se
resuelve en la app) y URLs de RSS-Bridge pegadas como un feed
normal (su salida Atom/JSON ya la parsea el parser; verificado en
vivo contra `rss-bridge.org/bridge01/`, YoutubeBridge con 10 items
reales; sin servidor propio en esta ronda). Búsqueda de artículos
de wikis en el modo Feeds (tabs "Feed items" / "Wikis"):
WikiFur EN/ES y MLP Wiki (Fandom) por MediaWiki
`action=query&generator=search` (10 resultados por wiki; Fandom
no devuelve resúmenes porque TextExtracts está desactivado allí).
FurryRefuge NO es una wiki (servidor de Minecraft) y FurryDatos
no se encontró como wiki — el cliente es genérico, añadir una
wiki es una entrada `WikiSite`. Páginas útiles: sección "Useful
Pages" en el drawer justo arriba de Settings y About, en todos
los modos (tabla `useful_pages`, schema v16; título + URL +
categoría Furry/Brony/Other; empieza vacía, sin seeds, por
decisión de Okami). Límites: sin refresco en segundo plano, sin
caché offline, sin leído/no-leído, sin reproductor in-app. Detalle
completo en FEEDS.md.

### Round 24 — G: sync de personajes con f-list y Wolfery (2026-12-03)

Nuevo archivo `lib/studio/data/character_profile_sync.dart` (sin
tocar `tag_sync.dart`): diálogo "Sync from f-list / Wolfery" en
el editor/detalle del personaje, con vista previa antes de
aplicar; solo campos seguros (nombre, especie, género,
descripción, avatar); credenciales transitorias, nunca guardadas;
solo lectura. **f-list**: los endpoints JSON de personaje
inferidos dan 404 (no se inventó ninguno); la v1 lee la página
pública `/c/<nombre>` sin login con la cookie `warning=1`
(verificado en vivo: infotags, descripción, avatar). Los kinks
nunca se leen por construcción. **Wolfery**: cliente Resgate
mínimo sobre `dart:io` WebSocket (`wss://api.wolfery.com`,
handshake 101 verificado); login por contraseña
(`base64(sha256(pass))`) o bot token; solo personajes propios
(`getPlayer` → `player.chars` → `char.<id>.details`), sin
búsqueda global ni URL pública de perfil; el `rid` de imagen se
guarda como `imageRid` sin inventar URL. El flujo Resgate está
implementado siguiendo el ejemplo oficial pero SIN probar end to
end con cuenta real (pendiente). Propuestas RP/escritura (SOLO
propuestas, para que Okami elija — NO construidas):
CHARACTERS_SYNC.md §6 — fichas de roleplay, seguimiento de
sesiones/partners, historias/capítulos, relaciones entre
personajes, línea de tiempo/lore, starters, modo escritura,
export/import JSON, historial tras sync, galería f-list; buscador
de partners explícitamente NO propuesto (privacidad). Detalle y
límites en CHARACTERS_SYNC.md.

### Round 24 — J: DeviantArt por RSS y yerf (2026-12-03)

Dos adaptadores mínimos de solo lectura, invitados, sin OAuth:
**DeviantArt (RSS)** — `backend.deviantart.com/rss.xml` sin auth
(galería por usuario, búsqueda, offset en pasos de 60) + oEmbed
para imagen a resolución útil, tags y stats (el RSS no trae
tags); preset `DeviantArt (RSS)`, dot verde. Correcciones a la
investigación inicial, verificadas en vivo: el autor sale de
`media:credit` (no `dc:creator`); el rating no siempre es
`nonadult` (hay `adult` en el RSS anónimo); el RSS sí trae
`media:content` ~894 px. Sin favs/likes/subida/comentarios.
OAuth oficial sigue BLOQUEADO, pendiente de la decisión de
Okami sobre la app registrada. **yerf** — archivo histórico
congelado, HTML estático sin auth: portada, índice de 590
artistas, galería por artista (30/pág.), detalle con imagen
completa y fecha real por obra; preset `Yerf Archive`, favicon
nuevo. Sin búsqueda/tags/favs. **anthro.art: no viable, no
implementado** (SPA Vue sin API pública, sin listado para
invitados, última noticia oct 2023). Detalle en NEW_SOURCES.md.

### Round 24 — status: la disponibilidad prueba lo que el dot no decía (2026-12-03)

Reporte de Okami: Twitter con dot verde y "Failed to load posts".
Diagnóstico: la captura NO era la home de Trends (FxTwitter,
que cargaba bien) sino una búsqueda tras tocar un trend — la
búsqueda Nitter contra la instancia default muerta
(`nitter.jaydenha.uk`, 403). `available()` solo sondeaba
`/2/trends` y `identityStatus` es local. Fix: `available()` de
Twitter ahora también sondea la raíz de la instancia Nitter
configurada; si no responde, `AccountClient.nitterAvailable`
queda en `false`, el dot baja a ámbar
(`identityStatusWithAvailability`) y el drawer muestra
`TwitterNitterInstanceWarning` ("…did not answer — search will
not load", abre Edit account). Sin página bloqueante: Trends y
perfiles siguen funcionando por FxTwitter. **FurAffinity**:
`available()` ahora prueba sesión real (usuario logueado en el
nav móvil de la home `/`), no solo el 200: sin usuario lanza
`FurAffinitySessionExpiredException` y el check ofrece Resolve.
El re-check de Resolve re-ejecuta `available()` para todos los
hosts (antes bastaba con que existieran las cookies `a`+`b`,
devolviendo al usuario al feed roto con clearance expirado).
Decisión deliberada: no se exige que el usuario logueado
coincida con el username de la identidad (se teclea a mano; un
typo bloquearía la app). Textos y checks propuestos en el reporte
del worker; checks añadidos al mapping script en esta ronda.

### Round 24 — diff FurAffinity contra Ceylo (2026-12-03)

Okami confirmó "No cargan los posts en furaffinity" y que la app
de Ceylo SÍ funciona. Diff sistemático contra un clon fresco de
Ceylo (`b060c5d`, 2026-11-29): los 9 fixtures originales son
byte-idénticos a los actuales — el HTML no derivó, el código sí.
Reparado: **paginación del feed** (el link "Prev. 72" precedía a
"Next", la pág. 3 recargaba la pág. 1 y el feed ciclaba 1→2→1→2
— la causa más probable del reporte); detección de System
Error/Message (usuario deshabilitado/pendiente de borrado
devolvía `null`); 400 con cuerpo aceptado como 200; headers
completos de navegador en page requests FA; folding de
`Set-Cookie` (`a`/`b`/`cf_clearance` persistidos, `__cf_bm` solo
en memoria); scope de figuras de búsqueda; `type-*`: la búsqueda
ahora envía los seis checkboxes de tipo que el form del sitio
siempre manda (este fix se aplicó en la verificación de la
ronda, en `furAffinitySearchParams`). NO reparado (build mayor):
el reintento transparente de challenge de Ceylo (WebView →
reintento → fallback WebView-fetch). Si el diff no explica el
fallo de Okami, el log de la app en su teléfono
(Settings → Logs) tiene el error exacto. Tabla completa del diff
y pruebas en FURAFFINITY.md (sección "Round 24").

### Round 24 — Listas de Twitter en Pools (2026-12-03)

En Twitter no hay cómics (sin hashtag universal verificable), así
que en Pools con fuente Twitter aparecen Listas en vez de
cómics/series. Verificado en vivo en nohup.cz: la búsqueda de
listas `f=lists` funciona (9 listas para `furry`, con nombre,
dueño, miembros, descripción y banner) y el timeline de lista
`/i/lists/{id}` funciona (101 tweets, markup estándar de
timeline); la página por usuario `/{handle}/lists` NO existe en
Nitter ("Unsupported feature") — pendiente hasta que Nitter la
añada. Flujo: campo de búsqueda por nombre de lista → resultados
→ tocar una abre su timeline cronológico con fotos/vídeos y
"Load more" por cursor, reutilizando el parser de timeline de
Nitter (con la absolutización de media del fix de imágenes).
`PoolClient` de Twitter ya no lanza error para listas (sigue
lanzando para pools numéricos, que Twitter no tiene). Detalle en
TWITTER.md.

### Round 24 — Profile en el drawer (viewer) (2026-12-03)

Okami: el perfil solo se abría tocando el avatar del drawer
header (oculto). Nueva entrada "Profile" (icono persona) en el
menú viewer justo después de Search (Home, Hot, Search, Profile,
Favorites, …), que abre la misma página
(`UserLoadingPage.name(username)`) que el avatar; oculta para
invitados, igual que el tap del avatar está deshabilitado sin
username. Solo en modo viewer.

### Round 24 — instancias Nitter: solo las 8 verificadas por Okami (2026-12-03)

La lista de sugerencias es EXACTAMENTE el conjunto que Okami
probó en su teléfono con Nitterium: default `https://nohup.cz` y
sugerencias `nohup.cz`, `shitter.thepixora.com`, `xitter.cf`,
`nitter.click`, `nitter.netbub.com`, `nitter.jaydenha.uk`,
`xnologin.com`, `shi.meowing.de`. Se quitaron las 10 no probadas
de la lista original. No se verifica nada desde la VM (la IP de
datacenter recibe 403 incluso de instancias que funcionan); la
fuente de verdad es la prueba de Okami en su teléfono. TWITTER.md
actualizado para no anunciar instancias muertas.

### References en grid + resolución de enlaces (2026-12-04)

Okami: References solo enlistaba las referencias como filas de
texto. Ahora es una grid de imágenes y vídeos con el mismo
tamaño de tile que la galería (`TileLayout`,
`Settings.tileSize`): cada tile muestra la imagen o el vídeo
con el título y la categoría/medio debajo, como la barra
inferior de `PostImageTile`.

- **file** — la imagen guardada en `studio_references/` (o el
  primer cuadro si es vídeo, con el distintivo de play).
- **url** — la imagen de la red (`CachedNetworkImage` con el
  cache manager del árbol, como la galería — el manager por
  defecto abriría su propio directorio de caché).
- **video** — primer cuadro en pausa + play: archivo local,
  URL directa de vídeo, o miniatura de YouTube
  (`i.ytimg.com/vi/<id>/hqdefault.jpg`, abre en el navegador
  porque YouTube no se puede reproducir in-app).
- **link** — si la URL es un enlace de publicación, se
  resuelve al post real y el tile es el `PostImageTile` del
  post; si no lo es (un tablero, un doc, otro sitio), queda un
  tile de enlace con icono + dominio que abre en el navegador.

Tocar un tile file/url/vídeo abre el visor in-app
(`ReferenceViewerPage`): la imagen a tamaño completo o el
vídeo reproduciéndose, con título, nota, categoría, medio y
acción "Open original" para URLs. Tocar un enlace resuelto
abre el detalle normal de la galería (`PostDetail`, misma
página, con tags, fuente, uploader, favoritos y comentarios).
Editar vive en dos sitios: long-press del tile y el botón de
editar del visor.

**Un solo helper de enlace → post**
(`lib/studio/data/post_link.dart`): `resolvePublicationLink`
reutiliza el parser y el patrón de fetch de
`syncCharacterTagsFromLink` (Dio plano con user agent de
navegador, sin identidad; las cookies de sesión de
FurAffinity van en esa petición, no en el cliente) —
Philomena `…/images/<id>` → `GET /api/v1/json/images/<id>`,
e621 `…/posts/<id>` → `GET /posts/<id>.json`, FurAffinity
`…/view/<id>` → la página del submission con los selectores
del adaptador, Twitter `…/status/<id>` → el tweet vía
FxTwitter. Devuelve `PublicationLinkUnsupported`,
`PublicationLinkResolved` (post + host + kind) o
`PublicationLinkFailed` (mensaje legible). La resolución es
perezosa y cacheada por enlace (`PublicationLinkResolver`):
un tile que se reconstruye o al que se vuelve con scroll
reutiliza el mismo Future y nunca re-fetcha; al editar una
referencia se invalida su enlace. Mientras carga, el tile
muestra un spinner; si falla, un tile de enlace con reintento.

El mismo helper lo usa el editor de plantillas
(`templates.dart`, `_addUrl`): pegar el enlace de un post
resuelve al post y guarda su sample (la portada del mosaico,
no el original completo); una URL directa de imagen se guarda
tal cual, sin fetch; cualquier otra cosa muestra un error en
el diálogo en vez de añadir un tile que nunca cargaría
(`templateImageUrlForPaste`, `isDirectImageUrl` en
`links.dart`). Las funciones se mantienen compatibles entre
sí: References, plantillas y el sync de tags parten del mismo
parser (`parseCharacterPublicationLink`).

**Editor de referencias: pick sin path (2026-12-04).** En
Android el picker puede devolver un content URI sin path
resoluble (`picked.path == null`), y el editor descartaba el
archivo en silencio. Ahora se pide con `withData: true` y se
guardan los bytes (`storeLocalReferenceBytes`, espejo de
`storeLocalTemplateBytes`); si no hay ni path ni bytes, el
error aparece en el editor en vez de fallar en silencio.

**Picker de referencias (2026-12-04).** El + de References
en el detalle de un Work ofrece dos opciones: "Pick one" y
"New". "Pick one" abre `ReferencePickerPage`: la biblioteca
en grid con los mismos thumbnails, búsqueda y filtros de
categoría/medio, con un checkbox por tile; las ya vinculadas
a ese Work salen marcadas "Linked", con el checkbox marcado
y deshabilitado, y no se pueden elegir dos veces. "Link (n)"
vincula las elegidas al Work (mismo `updateReference` de
siempre: `workId` al Work, categoría `work`, valor `''` — el
editor acopla el enlace de Work a la categoría, así que
mantener una categoría tag/custom perdería el enlace en la
próxima edición) y vuelve al detalle, que se refresca.
"New" es el comportamiento anterior exacto:
`ReferenceEditorPage(workId: work.id)`. Solo cambia el + de
References; el + de Notes abre el editor de notas directo,
como antes, y los tiles vinculados del detalle siguen
abriendo el editor al tocarlos.

De paso, dos arreglos que los tests nuevos sacaron a la luz:
los tres `CachedNetworkImage` de referencias ahora usan el
cache manager del árbol (sin él, el manager por defecto
intentaba abrir su propio directorio y fallaba en tests), y
los dos `DropdownButtonFormField` del editor de referencias
(Medio y Linked work) llevan `isExpanded: true` porque el
hint largo desbordaba el campo. También se unificó
`youTubeVideoId`: vivía duplicado en `links.dart` y en
`feed_reader.dart` y el barrel lo exportaba ambiguo; queda
solo el de `links.dart`, que usa el reader.

Tests: `test/studio/data/post_link_test.dart` (resolución por
fuente con Dio falso y fixtures de FA/Twitter, caché,
`publicationPostCoverUrl`, `isDirectImageUrl`,
`templateImageUrlForPaste`),
`test/studio/data/reference_store_test.dart` (bytes y path),
`test/studio/widget/references_grid_test.dart` (grid por
tipo, enlace resuelto → detalle, búsqueda/filtros,
long-press → editor, tap → visor) y
`test/studio/widget/reference_picker_test.dart` (picker:
marcado de vinculadas, link solo de las elegidas, no
doble-pick, filtros, menú Pick one/New y Notes intacto).
Verificación (2026-12-04): `dart format` sin cambios en los
archivos tocados; `flutter analyze` limpio en ellos; tests
nuevos 33/33 (post_link 17, reference_store 3, grid 6,
picker 7); mapping final 538/552 — los 10 FAIL de fuente son
el script desactualizado frente al árbol (espera schema
v15/v16, 14/1/1 entradas de navegación y la etiqueta vieja
de la plantilla; el árbol va por v21 con 15/9), y los 4 live
son ambiente (FxTwitter sin tendencias, Nitter 429).
El `flutter test test/studio` completo y el conteo de
`route_test.dart` quedaron pendientes: el árbol no compilaba
en ese momento por ediciones en curso de otro agente
(`availability.dart` sin el import de dio).

### Phone fixes: pick-a-file, manual tiles, empty sections, link marks, grids (2026-12-04)

Okami probó el joint build en su teléfono y reportó cuatro
cosas, todas en las páginas de obras publicadas y del trabajo:

- **Pick a file no hacía nada (diálogo manual, materiales y
  editor de personaje).** En Android, `FilePicker` devuelve
  `PlatformFile` con `path == null` (content URI, p. ej. desde
  Google Photos) y los bytes solo llegan con `withData: true`.
  Los tres pickers ya usan ese patrón (el mismo de
  `templates.dart` y `contact_editor.dart`): aceptan path o
  bytes, guardan los bytes con `storeLocalManualFileBytes` /
  `storeLocalMaterialFileBytes` / `storeLocalImageBytes`
  (mismo sanitizado + nombre con timestamp que los
  `storeLocal*` de archivo) y muestran un error visible
  (`Could not save that image ($e). Try another file.`) cuando
  el archivo no trae nada legible — nunca vuelven en silencio.
  El editor de personaje además previsualiza los bytes con
  `Image.memory` y el guardado los escribe con
  `storeLocalImageBytes`.
- **Los tiles manuales abrían el navegador.** Tocar un post
  añadido a mano (por enlace) resolvía la URL y abría el
  detalle normal de la galería (`PostDetail`) con
  `pushResolvedPostDetail`, el mismo helper de la grid de
  References; solo cuando el enlace no resuelve (o no es de
  una fuente conocida) se abre el navegador como antes. Hay un
  spinner mientras resuelve y el archivo local sigue abriendo
  el visor a pantalla completa. El mismo comportamiento aplica
  a las filas de posts enlazados del detalle del trabajo.
- **Secciones vacías ya no aparecen.** Una sección de fuente
  en las páginas de obras publicadas se esconde cuando su
  búsqueda de uploader vuelve vacía después del filtro de
  tipo/medio/NSFW (sin header ni "No posts"). El estado de
  carga (header + spinner) y el de error (header + "Failed to
  load posts" + Try again) se quedan visibles: un error no es
  "sin uploads". La sección Manual ya se escondía sola.
- **El estado "published" del trabajo ahora marca los posts.**
  Las páginas de Commissions/Artworks/etc. filtran los
  uploads de la fuente por marca, pero nada escribía esa marca
  para los posts enlazados a un trabajo. Ahora, al marcar un
  trabajo como publicado, cada uno de sus enlaces pone la
  marca de su tipo en el post; al quitarle el publicado, la
  marca se borra solo si sigue siendo del mismo tipo — si el
  usuario la cambió a mano en la página de publicados, su
  marca se respeta. Enlazar un post a un trabajo ya publicado
  lo marca al momento; quitar el enlace lo desmarca con la
  misma condición.
- **No más listas para referencias, imágenes o posts.**
  El detalle del trabajo muestra References y Published works
  como grids con miniaturas (mismo `TileLayout` y aspecto de
  la grid de References), con botón "+" para añadir y botón de
  borrar sobre el tile de cada post enlazado. Las notas siguen
  en lista (texto) y los materiales siguen en lista (líneas
  con precio). En la lista de requests/projects, cada fila
  muestra una tira de miniaturas de sus referencias y posts
  enlazados sin abrirla: hasta 3 miniaturas de 48×48 px y un
  chip `+N` con el resto; si ningún adjunto tiene miniatura,
  un chip con icono de adjunto y el total; las filas sin
  adjuntos no muestran nada extra. La tira usa los loaders por
  trabajo que ya usa el detalle, con una pequeña caché por
  trabajo que se limpia al refrescar la lista.

### Requested by: contactos + personaje del trabajo (2026-12-04)

El editor de Works ahora liga cada trabajo a quién lo pidió y
a de quién es el personaje.

- **Requested by.** El campo sigue aceptando un nombre libre,
  pero tiene un botón "Pick a contact": elegir un contacto de
  la Contact List guarda su id en el trabajo
  (`requesterContactId`, schema v20) JUNTO al nombre visible
  (`requester` no cambia — el detalle y la búsqueda por
  título/requester/tags siguen igual). El contacto elegido se
  muestra como un chip con su avatar y categoría; editar el
  nombre a algo distinto del contacto lo desvincula (el id
  solo vive junto al nombre del contacto), y la X del chip
  hace lo mismo sin borrar el nombre.
- **Personaje del trabajo.** Tres fuentes, en la sección
  "Character" del editor (después del Type): (a) los
  personajes vinculados del contacto elegido ("From <nombre>",
  como chips), (b) la galería de Characters (botón "Gallery",
  con búsqueda), (c) búsqueda de personajes por tag en las
  fuentes (botón "Search sources": Derpibooru y e621).
  Un personaje de galería y uno de fuente nunca coexisten:
  elegir uno limpia el otro.
- **Obligatorio solo para Fan Art y YCH.** El personaje es
  opcional en todos los demás tipos; para Fan Art y YCH el
  editor no guarda sin uno (error visible). La regla vive en
  `StudioWork.requiresCharacterForType` y se fija en el
  **type** del trabajo (el campo Type del editor: el tipo
  `YCH` de serie o un tipo personalizado que diga Fan Art /
  YCH, p. ej. "Animated YCH") — no existe un kind fanart/YCH
  en `StudioWorkKind`, así que el tipo es el único sitio
  donde esos valores viven.
- **Cómo se guarda.** Un trabajo lleva O el id de un
  personaje de la galería (`characterId`) O una referencia
  ligera de fuente (`characterTag`, el nombre canónico del
  tag, + `characterSource`, `'derpibooru'` o `'e621'`) —
  nunca un personaje de fuente completo (sin fila de
  galería, sin imágenes ni tags propios). En memoria es
  `SourceCharacterRef` (`lib/studio/data/source_character.dart`,
  con `SourceCharacterHost`); en base de datos son las
  columnas `character_tag` / `character_source`. La búsqueda
  (`searchSourceCharacters`) usa endpoints públicos
  read-only: Derpibooru `GET /api/v1/json/search/tags`
  (solo categorías `oc` / `character`, ambas mapean a la
  categoría 4 de e621) y e621 `GET /tags.json` con
  `search[category]=4` ordenado por count; mínimo 3
  caracteres, Dio plano con user agent de navegador, y error
  legible si la fuente no responde.
- **Detalle del trabajo.** La sección "Character" muestra el
  personaje de galería (miniatura + nombre + especie, toca
  para abrir su detalle) o el de fuente (el tag como
  `TagCard` + "on Derpibooru/e621", toca para buscar ese tag
  — en el cliente activo, como cualquier tag de la app).
- **Migración v20** (`storage.dart`): `requester_contact_id`,
  `character_id`, `character_tag`, `character_source` en
  `studio_works_table`, todas nulables (las filas viejas leen
  como sin contacto y sin personaje). v20, no v18/v19: las
  páginas útiles tomaron v18 y los contactos v19.
- **Fricción con el agente de contactos.** Su repositorio
  llegó antes que su modelo: `contact_repository.dart`
  usaba `characterIds` cuando `Contact` aún no lo tenía (2
  errores de compilación); el campo aterrizó durante la
  sesión (`List<int>`, JSON en la columna `characters`) y
  la fricción se resolvió sola. Su doc apunta a
  `ContactRepository.linkedCharacters`, que aún no existe —
  el editor resuelve los ids con `CharacterRepository.get`
  y salta los que ya no existen.

De paso, dos arreglos que los tests nuevos sacaron a la luz:
los 6 `DropdownButtonFormField` del editor de Works (Template,
Medio, Type, Software, Currency, Status) llevan
`isExpanded: true` — Medio y Currency desbordaban en
pantallas estrechas, el mismo bug que ya tenía el editor de
referencias — y el harness de tests mockea el canal
`flutter_keyboard_visibility` en `initializeTestApp()`:
el `TypeAheadField` de `TagInput` se suscribe a él al
construirse y en tests no hay implementación de plataforma,
así que cualquier test que monte el editor fallaba de forma
intermitente con `MissingPluginException`.

Tests: `test/studio/data/source_character_test.dart`
(búsqueda por fuente con Dio falso, solo tags de personaje,
mínimo de 3 caracteres, error legible, `fromKey` y
`SourceCharacterRef`), `test/studio/data/work_character_test.dart`
(regla de Fan Art/YCH, `copyWith` con limpieza, round-trip
en repositorio de ambas formas de personaje, fila pre-v20)
y `test/studio/widget/work_character_test.dart` (pick de
contacto, nombre libre, desvincular al editar, personaje
vinculado → detalle, personal con/sin personaje, YCH y Fan
Art bloqueados sin personaje, tag de fuente → detalle, request
sin personaje). Verificación (2026-12-04): `dart format` sin
cambios; `flutter analyze` limpio en los archivos tocados;
tests nuevos 23/23 (source_character 6, work_character 6,
widget 11). Verificación conjunta (2026-12-04): los 11
archivos afectados corren juntos con 143 pasados y 2
fallidos — los 2 son los preexistentes de `route_test.dart`
(FakeAsync/Dio), sin crecimiento. El `flutter test
test/studio` completo no cabe en esta VM mientras otro
agente corre tests a la vez (el compilador muere por OOM
con 6 GB compartidos); mapping final 538/552, arriba.

De paso, el editor de Works ya no autoenfoca el campo Tags:
`TagInput` autoenfoca por defecto y eso abría el cuadro de
sugerencias al entrar al editor (y dejaba el teclado abierto
en el móvil); el cuadro abierto al salir del editor disparaba
un `setState() after dispose()` del paquete
flutter_typeahead que hacía fallar los tests de forma
determinista. Con `autofocus: false` el cuadro solo se abre
al tocar el campo.

### Quick-save "+" en el detalle del post (2026-12-04)

En modo Gallery, al abrir un post aparece un botón "+" justo
arriba del corazón (like). No es un speed-dial — 7 acciones
tapando el post no caben — sino un menú emergente anclado al
botón. El "+" se ve también como invitado (todo lo que guarda
es local); el corazón sigue pidiendo sesión.

- **Save to References.** Guarda el post como referencia
  (`StudioReference` kind=link, path = URL canónica del post);
  si ya está, avisa "Already in References" en vez de
  duplicar.
- **Save as YCH / Art Trade / Commission / Artwork / Fan Art.**
  Guarda el post como obra manual (`ManualPublishedWork`) de
  esa categoría; un mismo post puede estar en varias
  categorías, pero no dos veces en la misma.
- **Copy link.** Copia la URL canónica del post.
- **URL canónica.** `postPageUrl` (`lib/studio/data/links.dart`):
  Philomena `/images/<id>`, familia e621 `/posts/<id>`, FA
  `/view/<id>`, Twitter = URL del status en x.com. No es la
  forma del botón compartir (`withHost(post.link)`), que no
  vuelve a resolverse como enlace de publicación en
  Philomena. `manualTitleFromDescription` se movió a
  `lib/studio/data/published.dart` para compartirla con el
  diálogo de alta manual.

Tests: `test/post/widget/detail/quick_save_test.dart` (10),
`test/studio/data/post_page_url_test.dart` (6),
`test/studio/data/published_test.dart` (17) y regresiones
(`post_link`, likes). Verificación (2026-12-04): `dart
format` sin cambios; `flutter analyze` limpio; 54/54.

### Home del modo creador: secciones y eventos de arte (2026-12-04)

La Home del modo creador ya no es solo "At a glance": ahora
muestra, en orden, **At a glance → Urgent → Due this week →
Recent por tipo → Recent activity**. Las secciones de
recientes solo aparecen si tienen algo que mostrar.

- **Urgent.** Trabajos abiertos (no terminados ni
  publicados) con urgencia alta, el más próximo primero.
  (`StudioWorkUrgency` no tiene valor "urgent": urgente =
  alta.)
- **Due this week.** Trabajos abiertos con fecha de entrega
  de lunes a domingo de la semana en curso. Los vencidos no
  entran aquí.
- **Recent por tipo.** Grids de Commissions, Artworks, Art
  Trades, Fan Arts y YCH (máx. 6, lo más nuevo primero,
  respetando el filtro NSFW). Solo entradas manuales: los
  posts de las fuentes no se resuelven en la Home — el "+"
  de quick-save crea entradas manuales, así que esas sí
  aparecen.
- **Eventos de arte** (`lib/studio/data/art_events.dart`,
  solo datos de referencia, nunca crean tareas ni trabajos):
  Mermay (1–31 may), Pride Month (1–30 jun), ArtFight
  (1–31 jul), Inktober (1–31 oct), Kinktober (1–31 oct),
  Huevember (1–30 nov). El calendario de Tasks marca los
  días de evento con un punto de color terciario y muestra
  una sección "Art events" en el día seleccionado.

La lógica de selección vive en `lib/studio/data/home_feed.dart`
(pura, testeable); el tile manual (`ManualPublishedTile`) es
público en `published.dart` y se reutiliza en la Home.

Tests: `test/studio/data/home_feed_test.dart` (7),
`test/studio/widget/creator_home_sections_test.dart` (4),
`test/studio/widget/tasks_art_events_test.dart` (2),
`test/studio/data/published_test.dart` (17) de regresión.
Verificación (2026-12-04): `dart format` sin cambios;
`flutter analyze` limpio en los 5 archivos; 30/30.

### Useful Pages en grid, con favicon y descripción (2026-12-04)

Useful Pages ya no es una lista: es un grid de 2 columnas
(como el mosaico de Custom Templates) con el favicon del
sitio, título, categoría y descripción en la tarjeta.

- **Favicon.** Cada tarjeta carga `<host>/favicon.ico` con
  `CachedNetworkImage`; si no carga, icono de enlace, nunca
  una tarjeta rota. Sin servicio externo de favicons, a
  propósito. `usefulPageFaviconUrl`
  (`lib/studio/data/useful_page.dart`).
- **Descripción.** Campo nuevo `UsefulPage.description`
  (nulable, las filas viejas leen vacío; migración v18) con
  su campo en el diálogo de edición.
- **Editar/borrar** desde el menú de la tarjeta; los chips
  de categoría y el estado vacío se mantienen.

Dos bugs reales que sacaron los tests, ambos en
`lib/studio/widget/useful_pages.dart`: (a) `_refresh` llamaba
a `setState` con una flecha que devolvía el Future — ahora
cuerpo de bloque, con comentario explicando la trampa (la
asignación misma evalúa al Future); (b) los controladores
del diálogo se creaban en `_showEditDialog` y se disponían
al volver `showDialog`, pero la transición de salida del
diálogo aún reconstruye sus campos — ahora el diálogo es un
`_UsefulPageEditDialog` StatefulWidget que es dueño de sus
tres controladores y los dispone solo al quitarse la ruta.

Tests: `test/studio/widget/useful_pages_grid_test.dart` (5),
`test/studio/data/feed_repository_test.dart` (13),
`test/studio/data/round24_def_test.dart` (regresión).
Verificación (2026-12-04): `dart format` sin cambios;
`flutter analyze` limpio salvo 7 infos preexistentes en
`round24_def_test.dart`; 47/47.

### Contact List (2026-12-04)

Entrada del drawer justo debajo de Useful Pages, en todos
los modos: los contactos propios del usuario, en grid como
Useful Pages.

- **Modelo `Contact`** (`lib/studio/data/contact.dart`):
  nombre, varios métodos (`ContactMethodEntry`: social /
  email / teléfono, cada uno con enlace y/o @ / usuario /
  gamertag), imagen (`CharacterImage`: archivo local o URL),
  ids de personajes vinculados, categoría (friend / partner /
  client / custom con etiqueta libre), fecha de creación.
- **Tabla `contacts`** (`contactsTableV19Sql`): nombre,
  métodos JSON, imagen JSON, `characters` JSON con los ids
  de personajes vinculados, categoría, etiqueta, creación.
- **Imagen** por archivo (con el fallback de bytes
  `withData: true` para URIs de contenido en Android), por
  URL de imagen, o por enlace de post de cualquier fuente —
  el enlace se resuelve a la imagen del post con el helper
  compartido `templateImageUrlForPaste`
  (`lib/studio/data/post_link.dart`), nunca un segundo
  resolvedor. Sin imagen, iniciales como placeholder.
- **Tocar un método** abre el correo (email), el marcador
  (teléfono), la URL del perfil (enlace social resoluble) o
  copia el handle (Discord, Mastodon, redes desconocidas);
  la fila muestra icono de abrir o de copiar según toque.
- **Personajes vinculados:** se eligen de la galería de
  Characters en el editor y se ven en el detalle (miniatura
  + nombre, toca para abrir el personaje). El editor de
  works los lee con `ContactRepository.linkedCharacters`
  — los personajes del contacto en orden de galería, los
  ids sin personaje se saltan.
- **Detalle** como el perfil propio de la app (`UserPage`):
  avatar circular grande arriba, nombre, categoría y la
  lista de métodos, con editar/borrar.

Tests: `test/studio/data/contact_repository_test.dart` (16:
varios métodos, imagen, personajes vinculados, migración)
y `test/studio/widget/contact_list_test.dart` (8: grid,
filtro, diálogo, detalle, imagen por post).
Verificación (2026-12-04): `dart format` sin cambios;
`flutter analyze` limpio; 24/24.

### Characters: filtro por fuente, Roleplay, Tasks y Stories, grid (2026-12-04)

- **Filtro por fuente.** Segunda fila de chips bajo los de
  tipo: All / F-List / Wolfery / Local. El origen se guarda
  en el campo nuevo `profileSource` (`'f-list.net'` /
  `'wolfery.com'` / null = Local, schema v17), que se fija
  al pulsar "Apply to character" en el sync de perfil. Es
  distinto de `tagSource`, que registra de dónde vinieron
  los *tags* del personaje y que el sync de perfil no debe
  tocar (un personaje puede tener tags de un enlace y
  seguir siendo Local).
- **`CharacterType.roleplay('Roleplay Character')`.** Un
  personaje de rol puede llevar `roleplay_system` (columna,
  schema v21; sugerencias: D&D 5e, Pathfinder 2e, Call of
  Cthulhu, Vampire: The Masquerade, Freeform; texto libre,
  vacío = sin sistema). El campo solo se muestra en el
  editor para ese tipo y se ve como chip `System: …` en el
  detalle; al cambiar de tipo, se limpia.
- **Tasks en modo Characters** (`CharacterTasksPage`, ruta
  `/tasks` en ese modo): dos pestañas. **Creation** (tareas
  de creación de personajes, opcionalmente ligadas a un
  personaje, con fecha límite opcional) y **Campaigns**
  (cada campaña un ExpansionTile con su bitácora de
  misiones pendientes; las misiones se marcan hechas y se
  reordenan). Se guardan en tablas propias
  (`character_creation_tasks_table`,
  `character_campaigns_table`, `character_missions_table`,
  schema v21), no en `studio_tasks_table`, para que nada
  se filtre al modo creador.
- **Stories** (drawer, solo modo Characters):
  `character_stories_table`, `character_chapters_table`
  (orden por `position`) y `character_story_cast_table`
  (UNIQUE(story_id, character_id)). La lista filtra por
  finished/unfinished y SFW/NSFW, y las NSFW se ocultan
  con el filtro NSFW de la app. El detalle ordena los
  capítulos con flechas y el elenco se elige de la galería.
- **Grid.** La galería es un mosaico de 2 columnas como
  Templates (aspecto 0.75, primera imagen como portada,
  nombre + tipo debajo); sin imagen, baldosa con huella,
  nunca rota.

Tests: `test/studio/data/character_roleplay_test.dart` (7),
`test/studio/data/character_stories_test.dart` (11),
`test/studio/widget/character_tasks_test.dart` (4),
`test/studio/widget/stories_test.dart` (6),
`test/studio/widget/characters_grid_test.dart` (4),
`test/studio/widget/characters_source_filter_test.dart` (6),
más `character_test.dart` (13) y
`character_profile_sync_test.dart` (19) de regresión.
Verificación (2026-12-04): `dart format` sin cambios;
`flutter analyze` limpio; 70/70.

### Menú siempre visible, Materials solo en creador, iconos de modo, Custom Templates (2026-12-04)

Tres correcciones de Okami sobre el menú, hechas a mano
por Jack en este push:

- **El botón de menú (☰) aparece siempre** en las
  secciones, también en las abiertas con push: cuando una
  página tiene drawer y se puede volver atrás, el leading
  es la fila dual ☰ + ← (`getLeadingConfiguration`,
  `leadingWidth: 88`). El drawer se añadió a 14 páginas
  de sección (Works, Tasks de estudio, Journal, Materials,
  Finished, Unfinished, Calculator, Characters, History de
  estudio, Useful Pages, Custom Templates, Upload, Settings
  y About); las páginas de detalle/editor no lo llevan a
  propósito.
- **Materials es solo del modo creador.** La entrada
  `/materials` lleva `visible: _visibleInCreator`; Tasks e
  History siguen compartidas (cola de descargas e historial
  de navegación en los demás modos).
- **Iconos de modo coloreados.** El activo toma el color
  primario del tema — un solo color, no uno por modo — y
  se fija también en el `Icon` mismo, no solo en el estilo
  del botón (el estilo solo no se veía en el teléfono de
  Okami).
- **Custom Requests → Custom Templates.** El nombre del
  drawer, el título de la página y la ruta
  (`/custom-requests` → `/custom-templates`); la clase
  interna `CustomRequestsPage` se mantiene.

Verificación (2026-12-04): `dart format` sin cambios;
`flutter analyze` limpio; `drawer_mode_test.dart` 7/7;
`published_test.dart` 17/17 tras quitar los chips de tipo.

### FurAffinity: la sesión sobrevive a Cloudflare (2026-12-04)

El análisis del APK NOC (ver `hidden_files/noc-fa-analysis.md`)
apuntaba bien en espíritu, pero la pérdida no estaba donde
parecía: la captura ya copiaba todas las cookies. Las
pérdidas reales estaban en otro lado:

- **La captura solo preguntaba por el host pelado.** La
  página de captura pedía las cookies de
  `https://furaffinity.net` y la página de login vive en
  `www.furaffinity.net` tras el redirect — las cookies
  host-only de `www` son invisibles a una consulta del host
  pelado. Un login podía funcionar y guardar un jar parcial
  o vacío, que la página tragaba en silencio (`jar.isEmpty
  → return`, la página se cierra sin avisar). Ahora la
  captura recoge cookies del apex, de `www.` y de la URL
  actual (`captureUrlsForHost`, puro y testeado).
- **La clearance vieja no se curaba sola.** La cabecera
  `Cookie` guardada es texto plano sin expiración; el fold
  de `Set-Cookie` de Dio solo refresca la clearance cuando
  una *respuesta* la trae, y una respuesta con challenge
  nunca la trae. Además el jar del WebView oculto divergía
  del de Dio: `PhilomenaWebView` carga la home en el jar del
  SO (vivo, resuelto de nuevo) mientras Dio manda una copia
  congelada — el fav (WebView) podía funcionar mientras la
  búsqueda (Dio) daba 403.
- **Un 403 plano fallaba en silencio.** `AvailabilityCheck`
  solo ofrecía Resolve si `isCloudflareChallenge` coincidía;
  un 403 sin esos marcadores caía en la rama `forbidden`
  sin Resolve. Y el check de challenge tras la respuesta
  era inalcanzable para 403s en `AccountClient.available()`
  y `UserClient.get()` (Dio lanza en vez de devolver la
  respuesta) — arreglado en ambos.
- **El challenge era un callejón sin salida.** `_faGetDocument`,
  el cliente de usuario y el fav lanzaban un
  `UnsupportedError` con instrucciones manuales y sin camino
  de reintento. Ahora es una excepción tipada
  `FurAffinityChallengeException extends DioException`
  (mensaje = el `furAffinityChallengeHelp` de siempre).
- **Sin detección de login.** La captura dependía de que el
  usuario tocara ✓ en el momento justo; tocar antes no
  guardaba nada y no avisaba.

Qué cambió (`lib/account/widget/cookie.dart`,
`lib/shared/data/furaffinity.dart`, clientes y widgets):

- La captura **limpia primero las cookies viejas de
  Cloudflare** (las de sesión se quedan a propósito — a
  diferencia del borrado total de NOC — así un WebView que
  sigue logueado redirige a `/` y auto-guarda una clearance
  fresca sin reescribir la contraseña).
- **Auto-guarda al navegar a `/` o `/user/*`** con las
  cookies de sesión presentes (nuevo parámetro
  `sessionCookieNames`; el ✓ manual sigue como fallback).
- `syncFurAffinityCloudflareCookiesFromWebView` copia solo
  `cf_clearance`/`__cf_bm` del jar vivo del WebView a la
  cabecera guardada (nunca `a`+`b`: la clearance es del
  navegador, no de la cuenta). El WebView oculto sincroniza
  su clearance viva al terminar de cargar la página (solo
  hosts FA, best-effort).
- Un 403 plano en un host FA ahora **borra las cookies
  viejas de Cloudflare y ofrece Resolve** (los demás hosts
  siguen fallando en silencio). Las decisiones son funciones
  puras (`availabilityFailureNeedsResolve`,
  `availabilityFailureDropsCloudflareCookies`).
- `PostList` (búsqueda, home, favoritos) muestra un banner
  "Sign in again" sobre la lista cuando el error actual es
  un challenge: abre la página de login visible y reintenta
  la consulta al volver.
- `a`+`b` siguen siendo lo que prueba la sesión. No se
  copió de NOC: ni backend/websocket, ni su user agent (se
  mantiene el UA real de navegador), ni cambios en upload.

Tests: `test/account/widget/cookie_test.dart` (13),
`test/post/data/furaffinity_client_test.dart` (14),
`test/account/data/availability_test.dart` (22),
`test/post/data/furaffinity_test.dart` (29, regresión),
`test/user/data/client_test.dart` (2, regresión).
Verificación (2026-12-04): `dart format` sin cambios;
`flutter analyze` limpio salvo 2 infos preexistentes
(`dangling_library_doc_comments` en `furaffinity.dart` y
`furaffinity_web.dart`, anteriores a estos cambios);
80/80. No verificable en vivo desde la VM (Cloudflare la
bloquea entera): la auto-guardado, el limpiar-primero, el
sync del WebView oculto y el banner se prueban en el
teléfono de Okami.

## Forums (2026-12-01)

The drawer's Topics page on a Philomena host shows Derpibooru's
forums instead of e621's topic list (Philomena nests topics under
forums and has no global topic list, and no topic search):

- **Forums** — `GET /api/v1/json/forums` (9 forums, each with
  topic and post counts; verified live: General Discussion has
  4561 topics).
- **Topics** — `GET /api/v1/json/forums/:forum/topics`, stickies
  first, then by last reply (verified live: General Discussion
  opens with "Ask the mods anything", 22835 posts).
- **Posts** — `GET /api/v1/json/forums/:forum/topics/:topic/posts`,
  oldest first, the reading order (verified live: the opener is
  post 2761095 by Princess♥Cadance).

Topics are identified by forum + slug, not by a numeric id, so
they cannot reuse e621's `Topic`/`Reply` models (whose caches and
replies are keyed by an int id): the reader uses its own small
models (`PhilomenaForum`, `PhilomenaForumTopic`,
`PhilomenaForumPost` in `lib/topic/data/philomena.dart`) and its
own paged queries (`usePhilomenaTopics`,
`usePhilomenaTopicPosts`). Read-only: posting, replying,
subscribing and moderation stay out of scope.

Post bodies render like e621's DText rendering
(`PhilomenaMarkup` in `lib/topic/widget/philomena_markup.dart`,
since Philomena bodies are Markdown-flavoured, not DText):

- **Links** — `[text](url)` and bare URLs render in the theme
  link color (the same color DText uses). A mention
  (`[@Name](/dis/topic/post/123#post_123)`) opens that topic,
  `/images/<id>` opens the post in the app, `/profiles/<name>`
  opens the user, everything else opens in the browser.
- **Image references** — `>>123p` (and `t`/`s`) on its own line
  previews the post as a thumbnail, like DText's `post #123`
  thumb; inline it stays a link to the post. A markdown image
  (`![alt](url)`) on its own line shows the image itself
  (protocol-relative `//derpicdn.net/...` URLs get an `https:`
  prefix); inline it stays a link.
- **Quotes** — consecutive `> ` lines render in the bordered
  quote block (`QuoteWrap`, the same one DText uses), with the
  quoted mention link inside.
- **Spoilers** — `||text||` renders hidden (transparent text on
  an opaque block, like DText's spoiler) until tapped.
- **Bold, italic, inline code and strikethrough** render inline.
- **Authors** — the avatar and the name in a post open the
  author's user page (by id when known, by name otherwise).

Verified live against "Ask the mods anything" posts: the opener
(2761095, plain paragraphs), the mention in 2761101, the quoted
reply in 2761248, the trailing `>>68063p` embed in 2762118, the
`||yay||` spoiler in 2762135, the mid-body `>>38134p` embed and
quote in 2762251, the standalone giphy image in 2762340 and the
inline derpicdn image in 2762367.

## Tag info (2026-12-01)

Philomena has no wiki, so tapping a tag used to show "unable to
retrieve wiki entry". The tag prompt now shows the tag's own info
instead (`PhilomenaTagInfo`, `TagClient.philomenaTagInfo`):

- **Description** — the tag's `description` (verified live:
  `safe` has a real prose description; `artist:vavacung` has
  none). Descriptions that consist only of image references
  (`>>1234s` embeds) display as empty, since the app has nowhere
  to render them.
- **Image count and namespace** ("2991 images • artist").
- **Associated user** — for creator tags (`artist`, `creator`,
  `colorist`, `editor`, `photographer`, `commissioner`), the user
  with the same name on that site, resolved through their uploads
  (verified live: `artist:vavacung` links to user `vavacung`, id
  305457 on Derpibooru; `creator:bad dragon` links to user `Bad
  Dragon`, id 296 on Tantabus); tapping the name opens their user
  page. A user with no uploads cannot be linked.
- **Associated links** — the artist's profile links (DeviantArt,
  InkBunny...) that the website shows under "Associated links".
  These are deliberately absent from the JSON API (the
  `ArtistLinkView` renders no `uri` — verified live: the profile's
  links carry only `user_id`, `tag_id`, `state` and `created_at`),
  so they are read from the tag page HTML through the hidden
  WebView (`PhilomenaWebExecutor.readTagPage`, which fetches
  `/tags/<slug>` and extracts the links after the "Associated
  links:" label and the users after "Associated users:"). That
  section loads separately and fails silently — a missing WebView
  or a failed page load simply hides it.
- **Aliases, aliased-to and implications** — resolved from slugs
  to names through the tag show endpoint (`GET
  /api/v1/json/tags/<slug>`, which looks a tag up by its slug);
  shown as tappable tag chips (implications capped at 8).

## Tantabus (2026-12-01)

Derpibooru's AI-generated art moved to **Tantabus** (tantabus.ai),
a separate Philomena site — it also imported e6ai's posts when e6ai
went down. It runs the same Philomena code and the same JSON API,
so the whole adapter works there with three small differences,
all verified live (`tool/philomena_mapping_check.py`, 246/246
checks):

- **Host** — `tantabus.ai` was added to `philomenaHosts`, so adding
  an account with host `https://tantabus.ai` takes the Philomena
  path (search, login, website session, profiles, pools, forums,
  tag info) exactly like Derpibooru. Its accounts are separate:
  a Derpibooru API key does not work on Tantabus; each site needs
  its own account (username + API key from that site's
  `/registrations/edit`).
- **Filter** — the "Everything" filter is id `2` on Tantabus, not
  `56027` (see "Content filter" above). The filter id is now
  looked up per host (`philomenaFilterIdForHost`), so Derpibooru
  keeps `56027`, Tantabus uses `2`, and hosts with no verified id
  send none. The old single `philomenaFilterId` constant is gone.
- **`creator:` instead of `artist:`** — Tantabus names its artists
  `creator:<name>` (e.g. `creator:bad dragon`, 960 images), while
  the AI model is tagged `generator:<model>` (e.g.
  `generator:gemini`). Both report category `origin` from the API,
  and `philomenaTagCategoryName` now maps `creator:` to the Artist
  section on the post page; the tag info links `creator:` tags to
  their user the same way `artist:` tags do (verified live:
  `creator:bad dragon` → user `Bad Dragon`, id 296, avatar on
  tantabuscdn.net). `generator:` stays under General — it is a
  tool, not a person.

Everything else was verified identical on Tantabus: empty `q`
returns nothing (so the `q='*'` fallback applies), the default
anonymous filter hides explicit (0 results) while filter 2 shows
it (45,766), the tag show endpoint works by slug (`twilight
sparkle`, slug `twilight+sparkle`), the profile endpoint returns
the same shape, the JSON API has no fave endpoint (404 — likes
and votes need the website session there too), the forums list
has 5 forums (General Discussion is `dis`, 40 topics), and
`comic:` (31) and `series:` (160) tags exist, so pools work.
Tantabus images are served from tantabuscdn.net, and its forum
post bodies use plain text with `\r\n` breaks, which the markup
renderer already handles.

## Explicitly out of scope

- **Editing, uploading, wikis, and posting or replying in
  forums.** On a Philomena host these methods throw
  `UnsupportedError` with a clear message instead of calling e621
  endpoints that do not exist. Artist recommendations are disabled
  the same way (the detail page hides that section on error).
  Pools, forums and post comments are the exceptions: the detail
  page shows `comic:`/`series:` tags as pools (see "Pools"), the
  Pools page lists them (see "Pools page"), the Topics page reads
  the forums (see "Forums"), and post comments list and post
  through the Philomena endpoints (see "Round 13") — but comment
  votes, comment edits and comment reports stay unavailable there.
- **Tag browsing pages** (`TagClient.page/preview/aliases`) still use
  e621 endpoints and are not adapted; only autocomplete is.

## Known limitations

- **Empty search returns nothing on Philomena** (`q=` -> total 0,
  verified live 2026-11-29), while e621 returns everything. The
  home screen of a Philomena identity has an empty query, so the
  adapter sends `q=*` instead (total 3,514,659), and new Philomena
  identities get the same default home tags as e621
  (`score:>=20` -> `score.gte:20`). Accounts already created keep
  their stored (empty) home tags, so the `*` fallback is what fixes
  them.
- **Deleted / hidden images come back sparse**: only `id`,
  `created_at`, `updated_at`, `hidden_from_users` and
  `deletion_reason` (verified live on image 3939758, taken down by
  an editor's request). The parser tolerates missing `tags`,
  `representations` and other fields instead of throwing.
- e621 `~tag` OR syntax is not translated (Philomena uses `||`).
- Following a multi-word tag stores its name with spaces, so the
  follow's search splits it the same way a raw tag tap used to;
  only searches built from a tap or a suggestion use underscores.
- The pool prompt (long-press on a Pools-page tile) still offers
  e621's share link (`/pools/<id>`, which does not exist on
  Philomena) and follow actions for `pool:<id>` (which matches
  nothing on Philomena); only the tile itself and its tap are
  adapted.
- Philomena tag categories do not map 1:1 to e621 categories; unknown
  ones show as `general`.
- Forum rendering: a mention opens its topic from the first post
  (no scroll to the mentioned post); the topic page shows the
  topic slug as its title until the posts load; underline
  (`==__x__==`) and superscript/subscript are not rendered; an
  image reference inside a quote stays a link instead of a
  thumbnail; nested formatting inside bold/italic/spoiler text is
  not parsed.
- `PostFilter`/denylist tags written in e621 syntax go through the same
  translator as searches.
- Philomena comment pages sort oldest-first by reversing the
  fetched page client-side (the API is always newest-first), so
  the order is approximate across pages; and the comment
  editor's toolbar and preview are DText-only, so Philomena
  formatting has to be typed by hand (see "Round 13").
- Manual upload to Philomena sites has not been proven with a
  real image yet: the mapping script only proves the route
  exists and enforces auth (bogus-key POST answers 401/403, not
  404, on Derpibooru and Tantabus). A real upload needs a
  real-device check with a real API key (see "Round 15").

## Files changed

- `lib/shared/data/philomena.dart` (new) — Philomena host list,
  detection, the per-host "Everything" filter ids
  (`philomenaFilterIds`, `philomenaFilterIdForHost`), query
  translation, API-key storage helpers (`philomenaApiKeyHeader`,
  `philomenaApiKey`, `philomenaAuthQuery`),
  `parsePhilomenaInteractions`, the username-to-id resolver
  (`philomenaUserIdByName`), and the website-session helpers
  (`philomenaSessionCookieNames`, `hasPhilomenaWebSession`,
  `parseCookieHeader`, `refreshPhilomenaSessionCookies`,
  `parsePhilomenaCsrfToken`), and the tag-category helpers
  (`philomenaCategoryIds`, `philomenaCategoryId`,
  `philomenaTagCategoryName` — `creator:` counts as artist, for
  Tantabus), the sort helpers (`philomenaSortOrders`,
  `philomenaSortFromQuery`) and `philomenaPoolTags`.
- `lib/user/data/json.dart` — `PhilomenaUser.fromJson` (profile →
  `User`, with direct `avatar_url`).
- `lib/user/data/user.dart`, `lib/user/data/user.freezed.dart`,
  `lib/user/data/user.g.dart`, `lib/user/data/ghost.dart` — nullable
  `avatarUrl` on `User`/`PartialUser` (generated files updated by
  hand to match the generator's pattern; do not run `build_runner`).
- `lib/user/data/client.dart` — Philomena branches in `get`/`getByName`
  (profile endpoint + name resolution); `page`/`search`/`byIds`
  throw a clear `UnsupportedError` (no user list endpoint).
- `lib/comment/data/client.dart` — Philomena branches in `page`/`get`
  (`GET /api/v1/json/search/comments?q=image_id:<id>` and
  `/api/v1/json/comments/<id>`, 5-attempt retry with the Philomena
  backoff); `create` posts through the website form via the
  hidden-WebView/desktop executors (JSON API has no comment
  endpoints); `vote`/`update` throw `UnsupportedError`.
- `lib/comment/data/json.dart` — `PhilomenaComment.fromJson`
  (author/body/dates/`user_id`/`avatar`; anonymous → creator id 0,
  hidden body → empty body + `hidden`).
- `lib/upload/data/client.dart` (new) — `UploadClient`
  (`POST /api/v1/json/images`, multipart `key` +
  `image[image]`/`image[tag_input]`/`image[description]`/
  `image[sources][i][source]`/`image[anonymous]`, 10-minute send
  timeout, `PhilomenaUploadResult`, `PhilomenaUploadException`,
  `philomenaUploadErrorMessage`); validation helpers
  (`philomenaUploadAllowedExtensions`,
  `philomenaUploadMaxFileSizeBytes` = 100 MB,
  `philomenaRatingTags`, `parsePhilomenaUploadTags`,
  `philomenaUploadTagsWithRating`, `parsePhilomenaUploadSources`,
  `validatePhilomenaUploadFile`, `validatePhilomenaUploadTags`).
  Manual uploads only — no scheduling, no queue, no auto-posting.
- `lib/upload/widget/page.dart` (new) — `UploadPage` (file picker
  with preview, rating picker, tag input with autocomplete,
  description, sources, anonymous switch, Philomena-account
  targets with per-site progress/cancel/result cards).
- `lib/upload/upload.dart`, `lib/upload/data/data.dart`,
  `lib/upload/widget/widget.dart` (new) — barrels.
- `lib/client/data/client.dart` — `late final UploadClient uploads`.
- `lib/app/data/navigation.dart` — drawer destination `Upload`
  (`/upload`, own `create` group); round 16 renamed it `Submit`
  (creator mode only, creator group) and added the mode-gated
  creator/characters destinations (see "Round 16").
- Round 16 (2026-12-03) — `lib/app/data/drawer_mode.dart` (new):
  `DrawerMode` (viewer/creator/characters);
  `lib/app/data/data.dart`: exports it;
  `lib/settings/data/settings.dart`: `drawerMode` persisted enum
  setting; `lib/studio/studio.dart`, `lib/studio/widget/widget.dart`,
  `lib/studio/widget/placeholder.dart` (new):
  `StudioPlaceholderPage`; `lib/shared/widget/navigation.dart`:
  `RouterDrawerController.refresh()`; `lib/app/data/navigation.dart`:
  `visible` callbacks per mode, creator group, characters group,
  Submit rename; `lib/user/widget/drawer.dart`:
  `DrawerModeSwitcher` (image/brush/paw icons under the profile);
  `tool/philomena_mapping_check.py`: round-16 source checks.
- `test/upload/data/client_test.dart` (new) — 9 tests (tag parsing,
  rating append, file/tag validation, source parsing, error
  messages, posted multipart fields, validation-error surfacing,
  non-Philomena host / missing key refusal).
- `lib/comment/data/comment.dart`, `lib/comment/data/comment.freezed.dart`,
  `lib/comment/data/comment.g.dart`, `lib/comment/data/ghost.dart` —
  nullable `avatarUrl` on `Comment` (generated files updated by hand
  to match the generator's pattern; do not run `build_runner`).
- `lib/comment/data/actions.dart` — `writeComment` refuses to open
  the editor on a Philomena host without a website session and
  surfaces the website-write helper's wording on failure;
  `replyComment` quotes with `> ` lines on Philomena hosts.
- `lib/comment/widget/tile.dart` — comment tiles render
  `PhilomenaMarkup` and the direct avatar URL on Philomena hosts,
  no tap target for anonymous authors, vote buttons disabled,
  Edit/Report menu items hidden.
- `lib/client/data/client.dart` — `CommentClient` now takes the
  `identity` (needed for the Philomena branch).
- `lib/identity/widget/session.dart` — `hostSessionCapturePage`
  (Resolve opens the host's full-session capture page: FA /
  Philomena, mobile + desktop, generic page otherwise).
- `lib/account/widget/availability.dart` — passes the resolver
  into `HostUnavailablePage`.
- `lib/account/widget/unavailable.dart` — Resolve opens the
  resolver page (no longer `pushReplacement` of the generic
  capture page) and leaves the page when the host works again
  (stored `a` + `b` for FA; `available()` otherwise).
- `test/comment/data/client_test.dart` — the client now gets an
  identity, plus `PhilomenaComment.fromJson` unit tests (the
  recorded 3942193 comment and an anonymous hidden one).
- `lib/user/widget/avatar.dart` — `UserAvatar` shows a direct
  `avatarUrl` as-is; `UserSummaryAvatar` passes it through.
- `lib/user/widget/user.dart` — the user page header passes
  `header.avatarUrl` to `UserAvatar`.
- `lib/account/data/client.dart` — `get()` pulls the Philomena
  profile for the signed-in account and stores its avatar URL in
  the traits (drawer/accounts list).
- `lib/post/data/philomena.dart` (new) — `PhilomenaPost.fromJson`,
  `PhilomenaPost.applyInteractions`; tags are grouped by namespace
  category (see "Tag categories").
- `lib/tag/data/json.dart` — `PhilomenaTag.fromJson` (categories
  mapped with `philomenaCategoryId`, see "Tag categories").
- `lib/post/data/client.dart` — Philomena branches in `get`, `_search`,
  `byIds`; Philomena `favorites` (`my:faves`); `vote`, `addFavorite`,
  `removeFavorite` use the website's HTML endpoints with a captured
  session + CSRF token (see "Website session"); they require an API-key
  account and a website session, and fail with a clear
  `UnsupportedError` when either is missing. `_searchPhilomena`
  sends `sf`/`sd` from `order:` metatags (see "Query translation"),
  and `philomenaPool` serves the Pools section for comic/series
  tags (see "Pools (comics & series)").
- `lib/pool/data/philomena.dart` (new) — `PhilomenaPool.fromTag`
  (tag -> `Pool`, see "Pools page").
- `lib/shared/data/philomena.dart` — `philomenaTagImageDate`
  (oldest/newest image date of a tag, for the Pools page date
  orders).
- `lib/pool/data/client.dart` — Philomena branches in `get` (tag
  search `q=id:<id>`), `page` (tag searches `comic:*` /
  `series:*`, merged by image count) and `byIds` (one lookup per
  id); takes the `Identity` like `PostClient` does. The page's
  `updated_at`/`created_at` orders fetch each pool's newest/oldest
  image date (see "Pools page").
- `lib/pool/widget/tile.dart` — `PhilomenaPoolCover` (a Philomena
  pool tile's cover is the tag's first image); `PoolTile` uses it
  when the pool carries no post ids on a Philomena host.
- `lib/pool/widget/pools.dart` — tapping a tile on a Philomena
  host opens the tag's images oldest first instead of a pool page.
- `lib/topic/data/philomena.dart` (new) — `PhilomenaForum`,
  `PhilomenaForumTopic`, `PhilomenaForumPost` (see "Forums").
- `lib/topic/data/client.dart` — `philomenaForums`,
  `philomenaTopics`, `philomenaTopicPosts` (see "Forums"); takes
  the `Identity` like `PostClient` does.
- `lib/topic/data/query.dart` — `PhilomenaForumQuerying`
  (`usePhilomenaForums`, `usePhilomenaTopics`,
  `usePhilomenaTopicPosts`, paged directly, no id bridge).
- `lib/topic/widget/philomena.dart` (new) —
  `PhilomenaForumsPage`, `PhilomenaForumTopicsPage`,
  `PhilomenaForumTopicPage` and their tiles (see "Forums").
- `lib/topic/widget/philomena_markup.dart` (new) —
  `PhilomenaMarkup` (forum post bodies: links, quotes, image
  embeds and previews, spoilers; see "Forums").
- `lib/topic/widget/search.dart` — `TopicsPage` shows the forums
  page on a Philomena host.
- `lib/tag/data/philomena.dart` (new) — `PhilomenaTagInfo`
  (description, aliases, implications, linked user).
- `lib/tag/data/client.dart` — `philomenaTagInfo` (tag search +
  slug resolution + user resolution for creator tags).
- `lib/tag/widget/philomena.dart` (new) —
  `PhilomenaTagInfoDisplay` (description, count, linked user,
  associated links from the tag page, alias/implication chips).
- `lib/tag/widget/prompt.dart` — the tag prompt shows the
  Philomena info on Philomena hosts instead of fetching the e621
  wiki.
- `lib/post/data/philomena_web.dart` —
  `PhilomenaWebExecutor.readTagPage` (associated links and users
  from the tag page HTML, via the hidden WebView).
- `lib/client/data/client.dart` — `PoolClient` and `TopicClient`
  are built with the `Identity`.
- Tantabus (2026-12-01) — `tantabus.ai` in `philomenaHosts`; the
  filter id is per host (`philomenaFilterIds`,
  `philomenaFilterIdForHost`, used by `PostClient._philomenaFilterId`,
  `AccountClient.available`, `philomenaUserIdByName` and
  `philomenaTagImageDate`); `creator:` counts as artist in
  `philomenaTagCategoryName` and resolves an associated user in
  `TagClient.philomenaTagInfo`; user-facing "Derpibooru" strings
  in the web executor, `UserClient` and the API-key validator are
  now host-generic ("the site", "Philomena").
- `lib/client/data/dio.dart` — strips the Philomena key header so
  the key only travels as the `key` query parameter; on Philomena
  hosts, an interceptor folds rotated session cookies from
  `Set-Cookie` back into the stored `Cookie` header.
- `lib/client/data/client.dart`, `lib/client/data/factory.dart`,
  `lib/app/widget/provider.dart` — `ClientConfig.onHeadersChanged`
  threads the rotated-cookie callback from the client provider
  (which persists it by updating the identity) down to Dio.
- `lib/account/widget/cookie.dart` — `CookieCapturePage` takes an
  `initialUrl`, an optional `instructions` banner and a
  `captureAllCookies` mode (Philomena website sessions) besides the
  Cloudflare-only default.
- `lib/identity/widget/session.dart` (new) — "Website session"
  section on a Philomena account's Edit page (status, connect via
  WebView, disconnect); the same capture page is offered right
  after a new Philomena account is added (see "Website session").
  Wired in `lib/identity/widget/identity.dart`, exported from
  `lib/identity/widget/widget.dart`.
- `lib/client/data/factory.dart` — Philomena `apiKeysUrl`
  (`/registrations/edit`) and `registrationUrl`
  (`/registrations/new`).
- `lib/identity/widget/loading.dart`, `lib/identity/widget/form.dart`
  — store/recover the Philomena API key on sign-in and on edit.
- `lib/identity/widget/input.dart` — Philomena API-key validator
  (20-char URL-safe Base64) for Philomena hosts; e621's 24–32
  alphanumeric validator is kept for e621 hosts.
- `lib/logs/data/interceptor.dart` — redacts the `key` query
  parameter from logged request paths.
- `lib/account/data/client.dart` — `available()` validates a stored
  Philomena key with a `my:faves` search; `get()` returns `null` and
  `push()` skips server sync on Philomena hosts.
- `lib/tag/data/json.dart` — `PhilomenaTag.fromJson` (categories
  mapped with `philomenaCategoryId`, see "Tag categories").
- `lib/post/widget/detail/widget/pools.dart` — `PoolDisplay` shows a
  Pools section from a post's `comic:`/`series:` tags on Philomena
  hosts (`PhilomenaPoolRelationTile`), and the e621 pool tiles
  otherwise.
- `lib/tag/widget/card.dart`, `lib/tag/widget/prompt.dart`,
  `lib/tag/widget/input.dart` — searches built from a tag chip, a
  tag prompt, or a suggestion use underscores in multi-word tag
  names (see "Query translation").
- `lib/tag/data/client.dart` — Philomena branch in `autocomplete`
  (fails soft to `[]`).
- `lib/account/data/client.dart` — `available()` uses a Philomena
  search instead of `HEAD /posts.json` on Philomena hosts.
- `lib/client/data/factory.dart` — new Philomena identities get
  `homeTags: 'score:>=20'` like e621/e926.
- `tool/philomena_mapping_check.py` (new) — verification script, see
  below.
- `.github/workflows/philomena-apk.yml` (new) — debug APK build.
- Round 6 (2026-12-02) — `lib/shared/data/philomena.dart`:
  `philomenaSearchSlot` (search pacing), `philomenaRetryDelay`
  (501 backoff), `philomenaTagDatesOr` (one OR search dates several
  pools); `lib/client/data/dio.dart`: the search throttle
  interceptor; `lib/post/data/client.dart`: both Philomena retry
  loops use the 501-aware delay; `lib/pool/data/client.dart`:
  two-phase pool dates (`philomenaPoolDates`,
  `philomenaPoolDatesVersion`, `_fillPhilomenaPoolDates`) and
  `searchGalleries`; `lib/pool/data/philomena.dart`:
  `PhilomenaGallery` + `PhilomenaGalleryGhost`;
  `lib/pool/data/query.dart`: `galleryCache` / `useGalleriesPage` /
  `useGallery`; `lib/pool/widget/query.dart`: re-sort on new pool
  dates + `GalleryPageQueryBuilder`; `lib/pool/widget/tile.dart`:
  covers use `preview` + video first frame, `GalleryTile`;
  `lib/pool/widget/pools.dart`: `PoolsPageHeader` (sort chips,
  Pools/Galleries switch) + `GalleryGrid`; `lib/identity/widget/
  session.dart`: `PhilomenaWebSessionWarning`; `lib/user/widget/
  drawer.dart`: the warning under the drawer header.
- Round 7 (2026-12-02) — `lib/pool/data/params.dart`:
  `GalleryParams` + `GalleryOrder` + `GalleryParamsController`
  (plain class, not freezed); `lib/pool/data/client.dart`:
  `searchGalleries` takes title/description/creator/image id/
  order and builds the website's `q` clauses (`user:` for the
  creator, `image_ids:` for the included image) with a
  client-side sort; `lib/pool/data/philomena.dart`:
  `PhilomenaGallery.fromJson` falls back to `user`/`user_id`;
  `lib/pool/data/query.dart`: `useGalleriesPage(params:)`; `lib/
  pool/widget/input.dart`: `GalleriesPageFab` (Title,
  Description, Creator, Include image, Sort by); `lib/pool/
  widget/query.dart`: the galleries query builder watches the
  gallery params; `lib/pool/widget/pools.dart`: the page provides
  the gallery params controller and picks the search sheet by
  tab.
- Round 8 (2026-12-02) — `lib/identity/data/status.dart`:
  `IdentityStatus` + `identityStatus()` (green/yellow/red from
  local state only); `lib/identity/data/presets.dart`:
  `SourcePreset` + the six-site `sourcePresets` +
  `sourcePresetForHost`; `lib/settings/data/settings.dart`:
  `pinnedIdentities` setting; `lib/identity/widget/switcher.dart`:
  `IdentitySwitcherButton` + `IdentityStatusDot`/`Badge` + the
  bottom sheet (pins first, pin toggle, Add source / Manage
  accounts); `lib/shared/widget/appbar.dart`: `showIdentitySwitcher`
  (default on) on `DefaultAppBar` + `DefaultSliverAppBar`;
  `lib/post/widget/search/home.dart`: the title is the switcher
  (`ignoreTitlePointer: false`); opt-outs in `lib/identity/widget/
  identity.dart`, `identities.dart`, `lib/shared/widget/selection.dart`
  and `lib/shared/widget/text_editor.dart`; `lib/identity/widget/
  form.dart`: the Source preset picker + the "Two steps to
  connect" card; `lib/shared/data/hosts.dart` + `assets/icon/
  favicons/tantabus.ai.png` + `ponybooru.org.png`; `lib/shared/
  widget/favicon.dart`: `errorBuilder` globe fallback.
- Round 9 (2026-12-03) — `pubspec.yaml`: version
  `21.2.1-fluffyhoof.1+109`; `android/app/src/main/
  AndroidManifest.xml`: label FluffyHoof;
  `linux/packaging/net.e1547.desktop`: `Name=FluffyHoof`;
  `windows/runner/main.cpp` + `Runner.rc`: window title and
  version info FluffyHoof (`OriginalFilename` stays
  `e1547.exe`); `README.md`: retitled FluffyHoof;
  `.github/workflows/philomena-release.yml`: release name and
  notes say FluffyHoof; both desktop/release workflows derive
  the RPM version without the prerelease hyphen;
  `lib/settings/data/info.dart`: `AppInfo.forkGithub`;
  `lib/app/data/initialize.dart`: fork repo
  `okamiarata/e1547-plus-derpibooru`; `lib/settings/data/
  client.dart`: `normalizeReleaseTag` + `getForkVersions` /
  `getForkNewVersions` / `latestForkReleaseUrl` (shared fetch and
  filter with the upstream methods); `lib/settings/data/
  query.dart`: `useNewForkVersions`; `lib/settings/widget/
  about.dart`: fork subtitle, `AboutForkLinks` (fork GitHub tile
  with the red dot), `AboutOriginalProject` (the original links
  in an `ExpansionTile`), Version tile and `DrawerUpdateIcon`
  on the fork query; `test/settings/data/client_test.dart`:
  fork version tests (tag strip, newer fluffyhoof offered,
  old derpibooru series never offered, numeric prerelease
  order); `lib/identity/data/presets.dart`: blep.art preset
  (Danbooru family, no adapter); `assets/icon/favicons/
  blep.art.png` + `lib/shared/data/hosts.dart`: bundled
  blep.art favicon.
- Round 10 (2026-12-03) — `lib/pool/widget/pool.dart`:
  `PhilomenaPoolPage` + `PhilomenaPoolOrderSwitch` (reader/grid
  switch, `order:id` oldest first / `order:id_desc` newest
  first, pool title, tag counter); `lib/pool/widget/pools.dart`:
  pool tile opens the reader page on Philomena hosts.
- Round 11 (2026-12-03) — donors section removed from the About
  page: `lib/settings/widget/about.dart` (no `AboutDonations`
  card), `lib/settings/data/query.dart` (no donor hooks),
  `lib/settings/data/client.dart` (no donor fetchers).
- Round 12 (2026-12-03) — 35 theme palettes added (39 total):
  `lib/app/data/theme.dart` (`AppTheme` values + `label` /
  `category` / `palette` / `grouped`), `lib/settings/widget/
  settings.dart` (grouped picker), `lib/onboarding/widget/
  steps.dart` (labels + scrollable theme step).
- Round 21 (2026-12-03) — manual upload to FurAffinity:
  `lib/upload/data/furaffinity.dart` (new: option lists,
  caps, validation, key/flood/error/folder parsers);
  `lib/upload/data/client.dart`: `uploadFurAffinity`
  (three-step scraped form over Dio, `FurAffinityUploadResult`,
  `FurAffinityUploadException`) + `fetchFurAffinityFolders`;
  `lib/upload/widget/page.dart`: FA targets with a stored
  session, FA form section (title, category/theme/species/
  gender, scrap/lock switches, folder picker, lazy folder
  load), 70-second FA pacing, title prefill on file pick;
  `test/upload/data/client_test.dart`: 10 FA tests (rating
  map, keyword parse, file/title/keyword validation, key
  scraping, flood/error pages, folder parsing, scripted
  three-step flow, flood surfacing, host/session refusal);
  `tool/philomena_mapping_check.py`: round-21 source + live
  checks (426/426).
- Round 24 (2026-12-03/04) — A/B/C: `lib/app/data/drawer_mode.dart`
  (`DrawerMode.feeds`, single-primary active color),
  `lib/user/widget/drawer.dart` (switcher, Profile entry),
  `lib/app/data/navigation.dart` (per-mode Home/Search, Profile,
  Materials, Useful Pages), `lib/studio/widget/creator_home.dart`,
  `creator_search.dart`, `characters_home.dart`,
  `characters_search.dart` (new); D/E/F: `lib/studio/data/currency.dart`,
  `software.dart`, `material.dart`, `custom_type.dart`,
  `materials.dart` (new), `template.dart`, `work.dart`, `quote.dart`,
  `published.dart` (YCH + Uncategorized), `lib/app/data/storage.dart`
  (schema 15→16), `lib/studio/widget/materials.dart` (new);
  H/I: `lib/studio/data/feed.dart`, `feed_parser.dart`,
  `feed_client.dart`, `wiki.dart`, `useful_page.dart`,
  `feed_repository.dart` (new), `lib/studio/widget/feeds.dart`,
  `feeds_search.dart`, `useful_pages.dart` (new), `FEEDS.md` (new);
  G: `lib/studio/data/character_profile_sync.dart`,
  `lib/studio/widget/profile_sync.dart` (new),
  `CHARACTERS_SYNC.md` (new); J: `lib/shared/data/deviantart.dart`,
  `yerf.dart`, `lib/post/data/deviantart.dart`, `yerf.dart` (new),
  `NEW_SOURCES.md` (new); Nitter fix + lists + status + FA diff:
  `lib/post/data/twitter.dart`, `lib/post/data/furaffinity.dart`,
  `lib/post/data/client.dart`, `lib/client/data/dio.dart`,
  `lib/account/data/client.dart`, `lib/identity/data/status.dart`,
  `lib/identity/widget/session.dart`, `lib/pool/data/client.dart`,
  `lib/pool/widget/twitter.dart` (new), `pubspec.yaml` (`xml`
  direct dependency); `tool/philomena_mapping_check.py`: 552
  checks (549/552 — the 3 failures are live/environmental: the
  FA /submit/ probe flaps 200/403 behind Cloudflare from this
  VM, and the 2 live Nitter search checks get HTTP 429, the
  instance rate-limiting this VM's IP; the Nitter root is 200).

  Drawer fix (2026-12-04, after Okami reported the menu missing
  in creator mode): the creator, characters and feeds Home/Search
  pages built a plain Scaffold without `drawer: RouterDrawer()`,
  so `getLeadingConfiguration` never showed the hamburger button
  on those first routes and the menu (with the mode switcher
  inside it) was unreachable. Fixed by passing
  `drawer: const RouterDrawer()` on CreatorHomePage,
  CharactersHomePage, FeedsPage, CreatorSearchPage,
  CharactersSearchPage and FeedsSearchPage (PublishedWorksPage
  already had it). Verified: `dart format` 0 changes,
  `flutter analyze` no issues, studio tests 236/236, mapping
  548/552 (the 4 failures are live/environmental: FxTwitter
  trends empty, 3 Nitter 429s).

## Verification

The Dart code is checked with the project's exact toolchain
(Flutter 3.47.4 / Dart 3.13.3): `dart format` on the changed
non-generated files and `flutter analyze` on the changed files
must report no errors before pushing. The mapping logic is
verified with a Python script that replicates the Dart parser and
translator exactly:

```
python3 tool/philomena_mapping_check.py
```

It checks the translation cases, a live `safe` search (5 images),
`GET /api/v1/json/images/3939758`, the `id:a || id:b` lookup form, a
`suggestive` search (rating `q`), the anonymous `explicit` search
(0 results, default filter), a `webm` video (variants), and tag
autocomplete. Result at the time of writing: **368/370 checks passed**
(the 2 failures are the pre-existing live proofs that the JSON API
has no fave/vote routes — they currently answer HTTP 403 because
Derpibooru's bot wall challenges this machine's POSTs, not because
the routes appeared; the GET variant of the same check passes).
(includes the API-key auth and `interactions` checks added with the
login support, the website-session helpers and source checks added
with the web-session support — including the live proof that the
JSON API fave/vote routes are 404 — and the Anubis user-agent
checks: the app's agent is denied on HTML pages, a generic
browser-like agent gets the challenge — and the session-refresh
guards: the API mints a fresh anonymous `_philomena_key` on every
search, so API responses are never used to refresh the session —
and the Pools-page and forums checks: comic/series tag searches,
the `id:` tag lookup, the forums/topics/posts endpoints with
paging, and the pool date orders (tags carry no dates, so the
newest/oldest image dates bound each pool), and the tag-info
checks: `artist:vavacung` (2991 images, no description, linked
user id 305457 whose profile links carry no URL), the tag show
lookup by slug, prose descriptions (`safe`, `anthro`) and
image-only descriptions displaying as empty, and the forum
markup checks: a synthetic body with every block and token kind,
link targets (topic/image/profile/external), and the live "Ask
the mods anything" posts (mention, quote, embeds, spoiler,
standalone and inline images), and the Tantabus checks: the
per-host filter lookup (Derpibooru 56027, Tantabus 2, others
none), the Tantabus anonymous search, the default filter hiding
explicit and filter 2 showing it, the `creator:` tag category
and user resolution (Bad Dragon, id 296), the tag show by slug,
image 101718 mapped, the JSON fave endpoint 404, the 5 forums,
and the comic:/series: tags — plus the round-6 checks: one OR
search dates a pool exactly (its date equals the per-tag lookup),
the galleries search by title, the `gallery_id:29595` search (224
images), and source checks for the search throttle, the 501
backoff, the two-phase pool dates, the thumbnail covers, the
galleries tab, the sort chips and the web-session warning — plus
the round-7 checks: the gallery `q` builder (title wildcard,
description phrase, `user:` creator, `image_ids:`), the
client-side gallery sort, the live title+creator / description /
include-image searches, the proof that the JSON search ignores
`sf`/`sd`, the Tantabus `user`/`user_id` fallback, and source
checks for the gallery params, the gallery search sheet and its
fields — plus the round-8 checks: a Python mirror of the
identity-status rules (guest is yellow, a Philomena key without
a session is yellow, a username without a key is red), and source
checks for the six presets, the status helper, the pins setting,
a bundled favicon for every preset host, the `SiteFavicon`
fallback, the switcher button and sheet, the app-bar wiring with
its opt-outs, the Home title, and the preset picker with the
Philomena step card — plus the round-9 checks: a Python mirror
of the fork version comparison (a newer `v21.2.1-fluffyhoof.N`
tag is offered, the same tag and the old `-derpibooru.N` tags
are not, `.10` orders above `.9`), and source checks for the
fluffyhoof pubspec version, the Android label with the package
unchanged, the Linux desktop name with the binary unchanged,
the Windows title and version info, the About subtitle, the
fork GitHub tile and the Original Project section, the
`forkGithub` field, the fork version methods with the `v` strip,
the fork version query, the hyphen-free RPM derivation in both
workflows, and the FluffyHoof README branding — plus the blep.art
preset and its bundled favicon).

## Build the APK — and the desktop apps

### Option A — GitHub Actions (no signing secrets needed)

The repo's release workflow (`deployment.yml`) needs Play Store
signing secrets. For a test APK, this fork adds
`.github/workflows/philomena-apk.yml`, which builds a **profile** APK
and uploads it as an artifact. Profile builds are signed with the
debug key (no secrets needed) but AOT-compiled like a release build,
so they run at near-release speed — the debug build felt noticeably
slower than the original app (2026-11-30), which is why this is not
`--debug` anymore:

1. Create your own fork on GitHub and push this branch to it
   (see below).
2. In your fork, go to **Actions → Build Philomena profile APK → Run
   workflow**.
3. When it finishes, download the `e1547-philomena-profile-apk`
   artifact, unzip it and install `app-profile.apk` on your phone.

Tagged versions (`v*`, e.g. `v21.2.1-derpibooru.1`) publish a GitHub
Release with the APK attached instead of an artifact
(`.github/workflows/philomena-release.yml` — same profile build,
triggered by pushing the tag).

### Desktop builds (Windows and Linux)

The adapter is pure Dart, so the desktop builds reuse upstream's
fastlane lanes unchanged (`.github/workflows/philomena-desktop.yml`,
manual run; the release workflow builds the same jobs on tag push):
Windows gets an InnoSetup EXE installer via fastforge, Linux gets a
DEB, an RPM (`linux/packaging/e1547.spec`), an AppImage
(appimagetool over the release bundle), a tarball of the bundle, and
a Flatpak bundle (`linux/packaging/net.e1547.yaml`, GNOME 48
runtime, prebuilt-bundle module). All build in release mode —
desktop release builds need no signing secrets, so there is no
profile workaround like Android's. Verified 2026-12-01 (run
46818422646): all six artifacts build, and the Flatpak was opened
and checked file by file (engine, data, desktop file, icon).

Three things the desktop builds taught (2026-12-01, all fixed in
the same files, so don't "simplify" them away):
- The RPM spec must copy only `opt/` and `usr/` from the staged
  root — copying the whole root pulls in `DEBIAN/control` from the
  pkgdeb lane and rpmbuild fails on it as an unpackaged file — and
  the `/usr/bin/e1547` symlink must be relative, not absolute.
- Flatpak app IDs need at least two dots: `net.e1547` is rejected,
  so the Flatpak ID is `net.e1547.e1547` (desktop file installed
  under that name); the icon must be named after the app ID or
  flatpak-builder will not export it.
- flatpak-builder strips the tarball's single top-level directory
  on extraction, so the build commands copy `e1547`, `lib/` and
  `data/` from the build directory root — a first version copied
  only the 24 KB runner binary and the bundle went green while
  holding an app that could never start. A green Flatpak build
  proves nothing until the bundle is opened and checked.

Runtime notes: Linux needs system GTK3; the AppImage and tarball
also need libmpv2 for video. The Flatpak builds mpv from source
against the GNOME runtime's ffmpeg (libplacebo + mpv modules in
`linux/packaging/net.e1547.yaml`, library only), so video works
there too — the earlier no-op video stub is retired.

Two desktop-only limits, the first fixed 2026-12-02 after the
first desktop release broke on them:
- The hidden WebView was mobile-only, and with it likes/votes.
  `webview_flutter` ships no Windows or Linux implementation, so
  creating a `WebViewController` there throws `UnimplementedError`
  and, in a profile/release build, the whole app goes blank the
  moment a Philomena identity becomes active (the AppImage went
  blank right after signing in with Derpibooru). Fixed 2026-12-02
  with a desktop twin of the mobile helper:
  `PhilomenaDesktopWebExecutor` (`lib/post/data/philomena_desktop.dart`)
  runs the same website writes in a hidden native browser window
  from `desktop_webview_window` 0.4.3 (WebView2 on Windows,
  WebKitGTK on Linux), created lazily on the first heart/vote tap
  for a host; the website session is captured in a visible browser
  window instead (`PhilomenaDesktopSessionCapturePage`, whose Save
  button — or just closing the browser window — stores the
  cookies). The mobile widget is no longer mounted on desktop
  (`PhilomenaWebViewHost` returns the child alone when
  `philomenaDesktopWebView`), and the session section and the
  first-add offer open the desktop capture page there. Packaging:
  the DEB and RPM now depend on WebKitGTK 4.1
  (`libwebkit2gtk-4.1-0` / `libwebkit2gtk-4.1.so.0`), and both
  workflows install `libwebkit2gtk-4.1-dev` + `libsoup-3.0-dev`
  to build the plugin; the Flatpak needs nothing extra (the GNOME
  48 runtime ships WebKitGTK 4.1), and on Windows the WebView2
  profile is redirected into the app support directory (the
  default, next to the exe, is read-only for an installed app).
  What is proven and what is not: a PoC in GitHub Actions
  (`okamiarata/dww-poc`) proved the engine mechanics — JavaScript
  runs, the site's `fetch` answers 200, and all windows share one
  cookie store — but in that CI environment Cloudflare's "Just a
  moment..." challenge (the webview presents a `Version/60.5` user
  agent from a datacenter IP with no GPU) never completes, so the
  page never reaches Anubis or the site and no CSRF token ever
  appears; the writes then fail fast with the reconnect message.
  Whether the challenge completes on a real machine is only
  proven by testing on one — that is the open test item for this
  feature. If the WebKit web process misbehaves inside the
  Flatpak sandbox, `WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS=1`
  is the first thing to try.
  Quirk found 2026-12-02 by testing build #9 on a real machine:
  the like saved server-side but the app reported "Failed".
  `evaluateJavaScript` throws `PlatformException(javascript_error,
  Unsupported result type)` for any async script — the script
  returns a Promise and the plugin cannot serialize it — even
  though the script keeps running in the page: the `fetch`
  executes and the answer still arrives through the bridge
  (reproduced in the dww-poc: the eval threw, the handler still
  got `status:200`). The executor used to `await` that call
  directly, so the throw escaped before the bridge answer was
  awaited. `run()` now swallows exactly that error and waits for
  the bridge answer; any other evaluate error is rethrown.
- Video must not kill the app, and the Flatpak used to need a
  stub to start at all. `VideoService.ensureInitialized()` runs
  at startup and media_kit rethrows when it cannot load libmpv;
  startup now catches that failure and logs it. But the catch
  alone does not save an install without libmpv:
  `libmedia_kit_video_plugin.so` links `libmpv.so.2` at load time
  (its only NEEDED entry beyond the Flutter/GTK libs), so the
  process dies in the dynamic loader before any Dart code runs —
  verified 2026-12-02, exit 127 with libmpv hidden. That is why
  the Flatpak never opened at all. It first shipped a no-op stub
  for the video plugin (`linux/packaging/flatpak-video-stub.c`,
  built by the workflow): it exports the one symbol the Flutter
  registrant calls, so the loader is satisfied, the app starts,
  and the startup catch handles the missing libmpv — everything
  but video works. Bundling Ubuntu's libmpv was measured and
  rejected: its closure is 92 libraries / 162 MB the runtime
  does not provide (ffmpeg 6's `libavcodec.so.60` while the
  runtime ships `.61`, plus libass, libplacebo, codec libs and
  speech-synthesis voices). Fixed 2026-12-02 by building mpv
  from source against the runtime's ffmpeg instead (libplacebo
  v7.387.0 + libass 0.17.5 + mpv v0.42.0, library only, as manifest
  modules):
  the libraries land in `/app/lib`, next to the real video
  plugin, so the loader finds them and video plays in the
  Flatpak. The stub file stays in the repo, retired.

**Signing — why an older install blocks the new one:** the fork
keeps the original package name (`net.e1547`), so Android treats
every build as an update of the same app and refuses the install
when the signing key differs (`INSTALL_FAILED_UPDATE_INCOMPATIBLE`).
Two cases: the original Play Store app is signed with the upstream
release key, which this fork cannot match — uninstall the original
first, there is no fix for that. And releases `.1` and `.2` were
signed with a debug key generated fresh on each CI run, so they
cannot update over each other either. Since 2026-12-01 both
workflows restore one stable debug keystore from the
`FORK_DEBUG_KEYSTORE` repo secret to `android/keys/fork-debug.keystore`
(gitignored), and `android/app/build.gradle.kts` points the profile
build at it with a dedicated `fork` signing config — the profile
build ignores `~/.android/debug.keystore` even when it holds our
key (verified 2026-12-01: the file was ours before and after the
build, yet the APK came out signed with a fresh key), so the key
has to be wired in explicitly. All fork builds from `.3` on share
one signature and install over each other — with one last uninstall
of `.1`/`.2` needed. The keystore itself lives outside the repo
(goal `hidden_files/`) and as a secret; never commit it — anyone
holding it could sign an update impersonating the fork.

### Option B — local

```sh
git clone <your-fork-url>
cd e1547
flutter pub get
flutter build apk --profile
# APK: build/app/outputs/flutter-apk/app-profile.apk
```

## Push this to your own fork

This work was done locally, without creating a GitHub fork
(and without committing). From the fork directory:

```sh
git remote add origin https://github.com/<tu-usuario>/e1547.git
git add -A
git commit -m "Add read-only Philomena (Derpibooru) adapter"
git push -u origin <tu-rama>
```

Then use Option A above, or open a pull request against upstream if
you want to propose it there (note upstream says the project is under
limited support).
