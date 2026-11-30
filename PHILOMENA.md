# Philomena (Derpibooru) support — fork notes

This fork of [e1547](https://github.com/clragon/e1547) (commit `a7e9c5d`)
adds **read-only, anonymous** browsing of Philomena sites — Derpibooru,
Furbooru and Ponybooru — alongside the existing e621/Danbooru hosts
(e621, e926, blep.art, e6ai.net, …). Since 2026-11-29 it also supports
**signing in with a Derpibooru API key**, which syncs server-side
favorites and votes (see "Login with an API key" below).

Philomena exposes a different API (`/api/v1/json/...`), so it is **not**
a matter of adding a host URL: the app has a separate code path for
Philomena hosts. The Danbooru path is untouched.

## How to use it

1. Build and install the APK (see below).
2. In the app, add an account with host `https://derpibooru.org`
   (or `https://furbooru.org` / `https://ponybooru.org`) and **no
   username / API key** — Guest / anonymous.
3. Browse and search as usual. Local features (history, local
   favourites, downloads, denylist) keep working; anything that needs a
   server-side account does not (see below).

## Login with an API key (2026-11-29)

Philomena has **no password login for its API**: authentication is a
token from the account settings on the website
(`https://derpibooru.org/registrations/edit`), sent as the `key`
query parameter on every request (`ApiTokenPlug` reads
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
`lib/philomena/interactions.ex`, `image_votes.ex`,
`image_faves.ex`, router and OpenAPI `Interaction` schema):

- **Favorites page** searches `my:faves` (also `my:upvotes`,
  `my:uploads`, `my:watched` work as search terms). Anonymous
  `my:faves` is a 400 (verified live).
- **Favorite / unfavorite** — `POST` / `DELETE
  /api/v1/json/images/:id/fave` (idempotent server-side).
- **Vote / unvote** — `POST /api/v1/json/images/:id/vote` with
  `up=true`/`false`, `DELETE` to remove it (idempotent; the existing
  direction is removed before inserting). e1547's `replace: false`
  (remove the current vote) maps to DELETE, `replace: true` to POST.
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
- The vote/favorite buttons enable automatically for a signed-in
  identity (`Client.hasLogin` is username-based, unchanged).

Still not synced: the account profile/avatar (`AccountClient.get`
returns `null` on Philomena — profiles are looked up by numeric
user id, not username) and the denylist is kept local only
(`push()` skips the e621 `/users/:name.json` endpoint on Philomena
hosts).

Guest identities keep working exactly as before; favorite/vote
actions without a key throw `UnsupportedError` with a message
telling the user to sign in with an API key.

## What works

- Post search and browsing (`GET /api/v1/json/search/images`)
- Opening a post by id (`GET /api/v1/json/images/{id}`)
- Tag autocomplete (`GET /api/v1/json/search/tags`)
- Images, GIFs and WebM video (exposed as a variant, like e621 video)
- The startup availability check (uses a Philomena search instead of
  e621's `HEAD /posts.json`)

## Field mapping (Derpibooru image → e1547 `Post`)

Verified against the live API (`tool/philomena_mapping_check.py`,
112/112 checks).

| e1547 `Post` | Philomena image |
| --- | --- |
| `file` | `representations.full` |
| `sample` | `representations.large` |
| `preview` | `representations.thumb` |
| `width`, `height` | `width`, `height` |
| `ext` | `format` (fallback: last part of `mime_type`) |
| `size` | `size`, fallback `orig_size`, fallback `0` |
| `tags` | `{"general": tags}` — Philomena tags are a flat list, no categories |
| `uploaderId`, `uploaderName` | `uploader_id`, `uploader` |
| `createdAt`, `updatedAt` | `created_at`, `updated_at` |
| `score` | `score` |
| `favCount` | `faves` |
| `commentCount` | `comment_count` |
| `description` | `description` (or `""`) |
| `sources` | `source_urls` if non-empty, else `[source_url]`, else `[]` |
| `pools` | `[]` — Philomena has no pools |
| `relationships.parentId` | `duplicate_of` |
| `isDeleted` | `deletion_reason != null` |
| `isFavorited`, `vote` | `false`, `null` (anonymous) |
| `variants` | `{"WxH": full}` only for video (`mime_type` starting with `video/` or format `webm`/`mp4`/`mov`) |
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

- Tokens are joined with `,` — a space-separated `q` matches nothing on
  Philomena (verified live).
- `rating:s` → `safe`, `rating:q` → `questionable`, `rating:e` →
  `explicit` (verified: `rating:s` returns nothing).
- `score:>=N` → `score.gte:N`, `score:<=N` → `score.lte:N`,
  `score:>N` → `score.gt:N`, `score:<N` → `score.lt:N`
  (verified: `score:>=100` is a 400 error, `score.gte:100` works).
  Plain `score:N` is left as-is. A leading `-` is preserved.
- Everything else passes through unchanged. Underscores in tag names
  work as-is (`twilight_sparkle` and `twilight sparkle` return the same
  results).
- Post lookup by ids uses Philomena-native OR: `id:1 || id:2` (verified:
  the e621 form `id:1,2` matches nothing).

Pagination sends `page` and `per_page`; when no limit is given,
`per_page` defaults to 75, like e621.

## Content filter (`filter_id`) — "Everything" (56027) enabled

`philomenaFilterId = 56027` in `lib/shared/data/philomena.dart`, so
every Philomena search and image request sends `filter_id=56027`.
That is Derpibooru's system filter "Everything", verified via
`GET /api/v1/json/filters/56027` — name "Everything", description
"This filter won't filter anything out at all - that means NSFW
content!", `hidden_tag_ids: []`, `spoilered_tag_ids: []`. Verified
live, a search for `explicit` with `filter_id=56027` returns
**558,746 results** (vs **0** with the default filter for anonymous
users, id `100073`, "Default").

Enabled at the user's request (2026-11-28). This is not a bypass of
Derpibooru: it is the same system filter you can pick on the website.
Content deleted by moderation (`deletion_reason` set) or marked
`hidden_from_users` is still not returned.

With "Everything", explicit content appears in searches with no
denylist in front of it (the fork's default traits for Philomena
hosts are empty). To hide specific things, use the app's per-identity
denylist/traits. To go back to Derpibooru's default filter, set
`philomenaFilterId` back to `null` and rebuild.

## Explicitly out of scope

- **Editing, commenting, uploading, pools, forums, wikis.** On a
  Philomena host these methods throw `UnsupportedError` with a clear
  message instead of calling e621 endpoints that do not exist.
  Artist recommendations are disabled the same way (the detail page
  hides that section on error).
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
- e621 `order:` metatags are passed through and match nothing on
  Philomena (Philomena sorts with `sf`/`sd` parameters, which this
  adapter does not set yet).
- e621 `~tag` OR syntax is not translated (Philomena uses `||`).
- Philomena tag categories do not map 1:1 to e621 categories; unknown
  ones show as `general`.
- `PostFilter`/denylist tags written in e621 syntax go through the same
  translator as searches.

## Files changed

- `lib/shared/data/philomena.dart` (new) — Philomena host list,
  detection, `philomenaFilterId`, query translation, API-key storage
  helpers (`philomenaApiKeyHeader`, `philomenaApiKey`,
  `philomenaAuthQuery`) and `parsePhilomenaInteractions`.
- `lib/post/data/philomena.dart` (new) — `PhilomenaPost.fromJson`,
  `PhilomenaPost.applyInteractions`.
- `lib/post/data/client.dart` — Philomena branches in `get`, `_search`,
  `byIds`; Philomena `favorites` (`my:faves`), `vote`, `addFavorite`,
  `removeFavorite` with an API key; `UnsupportedError` guards in
  `update`, `artistRecommendations`, and for anonymous Philomena
  favorite/vote actions.
- `lib/client/data/dio.dart` — strips the Philomena key header so
  the key only travels as the `key` query parameter.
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
- `lib/tag/data/json.dart` — `PhilomenaTag.fromJson`.
- `lib/tag/data/client.dart` — Philomena branch in `autocomplete`
  (fails soft to `[]`).
- `lib/account/data/client.dart` — `available()` uses a Philomena
  search instead of `HEAD /posts.json` on Philomena hosts.
- `lib/client/data/factory.dart` — new Philomena identities get
  `homeTags: 'score:>=20'` like e621/e926.
- `tool/philomena_mapping_check.py` (new) — verification script, see
  below.
- `.github/workflows/philomena-apk.yml` (new) — debug APK build.

## Verification

No Flutter/Dart is available in the environment where this was written,
so **the Dart code was not compiled** — it was reviewed line by line
against the models, and the mapping logic was verified with a Python
script that replicates the Dart parser and translator exactly:

```
python3 tool/philomena_mapping_check.py
```

It checks the translation cases, a live `safe` search (5 images),
`GET /api/v1/json/images/3939758`, the `id:a || id:b` lookup form, a
`suggestive` search (rating `q`), the anonymous `explicit` search
(0 results, default filter), a `webm` video (variants), and tag
autocomplete. Result at the time of writing: **112/112 checks passed**
(includes the API-key auth and `interactions` checks added with the
login support).

Before releasing, run `dart format`, `flutter analyze` and
`flutter test` (the repo's validation workflow does all three), and
test the APK against a real Derpibooru identity.

## Build the APK

### Option A — GitHub Actions (no signing secrets needed)

The repo's release workflow (`deployment.yml`) needs Play Store
signing secrets. For a test APK, this fork adds
`.github/workflows/philomena-apk.yml`, which builds an unsigned debug
APK and uploads it as an artifact:

1. Create your own fork on GitHub and push this branch to it
   (see below).
2. In your fork, go to **Actions → Build Philomena debug APK → Run
   workflow**.
3. When it finishes, download the `e1547-philomena-debug-apk`
   artifact, unzip it and install `app-debug.apk` on your phone.

### Option B — local

```sh
git clone <your-fork-url>
cd e1547
flutter pub get
flutter build apk --debug
# APK: build/app/outputs/flutter-apk/app-debug.apk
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
