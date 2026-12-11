# DeviantArt: guest RSS + OAuth sign-in

DeviantArt has two modes in FluffyHoof, like Bluesky and Pixiv:

- **Guest** (no account): galleries and text search through the
  public RSS backend (`backend.deviantart.com`), detail through
  oEmbed. This was the whole source before OAuth landed and is
  unchanged.
- **Sign in** (official OAuth2): galleries, collections and
  favourites, the watched-deviants feed, detail with tags,
  fave/unfave, and — with one extra permission — upload through
  Sta.sh. Text search stays on RSS either way: the official API
  has no general text search.

## OAuth: public client + PKCE, no secret

The registered application (client id `85988`, confirmed by
Okami) is a **public** client. There is no `client_secret`
anywhere — not in the APK, not in this repo — and the flow
authenticates with PKCE (S256) plus the exact redirect
`fluffyhoof://oauth/deviantart`:

1. The authorize page
   (`https://www.deviantart.com/oauth2/authorize`) opens in the
   **system browser**, never a WebView with the password inside
   the app. Parameters: `response_type=code`, `client_id`,
   `redirect_uri`, `scope`, random `state`, `code_challenge`
   (S256).
2. DeviantArt redirects to `fluffyhoof://oauth/deviantart`
   (Android intent-filter; Windows scheme through app_links;
   Linux `x-scheme-handler/fluffyhoof` in the .desktop file).
   The app link handler hands the callback to the pending flow;
   a `state` mismatch or an `error` parameter fails the sign-in
   with a readable message and never exchanges a code.
3. The code is exchanged at
   `https://www.deviantart.com/oauth2/token` with the PKCE
   verifier and `client_id` — no secret. `user/whoami` names
   the session.
4. Access + refresh tokens, expiry and granted scopes live in
   the identity headers map under `X-DeviantArt-*` keys — the
   same persistence as the Bluesky session (stripped from
   ordinary HTTP headers; only explicit API calls send the
   Bearer token). Tokens are never logged. The access token
   refreshes automatically (on expiry, or once after a 401);
   a dead refresh token drops the tokens, keeps the username
   for re-login, and guest RSS keeps working. Sign-out (Guest +
   Save) revokes best-effort and clears locally either way.

### Scopes

Sign-in asks only for read scopes: `basic browse gallery
collection feed user`. Uploading needs the extra `stash`
scope, requested **only** when the user taps "Reconnect with
upload permission" in Edit account — so a registration without
`stash` enabled can never break plain sign-in, and the Upload
page guard reads the granted scopes and blocks honestly until
then. `message`, `note`, `comment.post` and `user.manage` are
never requested: nothing in the app uses them.

## What signed-in reads do

All API calls go to `https://www.deviantart.com/api/v1/oauth2/`
with `mature_content=true`, the app's own User-Agent, and
429 backoff (1s, 2s, 4s — DeviantArt's rate limiting is
adaptive). Mature deviations therefore come back with their
real, unblurred image URLs as far as the account's own
DeviantArt settings allow; `is_mature` still maps to a
non-safe (Questionable) rating in the app, so the denylist
keeps working.

| Query / page | Signed in | Guest |
|---|---|---|
| Empty (home) | `browse/newest` (`q=`), then `browse/popular`, then new/general RSS — both browse routes answer "Api endpoint not found." on Okami's phone (2026-12-11; All failed, Image/RSS loaded) | new/general RSS |
| Hot (`order:rank`) | `browse/deviantsyouwatch` (watched feed) | honest sign-in error |
| `user:<name>` | `gallery/all` | gallery RSS |
| `fav:<name>` / Favorites | `collections/all` | honest sign-in error |
| `collection:<folderid>` | `collections/{folderid}` | honest sign-in error |
| `galleryfolder:<folderid>` | `gallery/{folderid}` | honest sign-in error |
| Pools page | collection + gallery folders (`collections/folders`, `gallery/folders`) | honest sign-in message |
| Text search | RSS (unchanged) | RSS |
| Detail | `deviation/{uuid}` + `deviation/metadata` (tags) when the deviation was listed through the API this run; else oEmbed | oEmbed |
| Fave/unfave | `collections/fave` / `unfave` (same UUID caveat) | honest sign-in error |

Post ids stay the numeric deviation id from the canonical URL
— the same id the RSS path uses. The API UUID is registered
against it in memory when a deviation is listed through the
API; it cannot be derived from the number, so a deviation only
ever seen through RSS faves/details through the guest path and
says so instead of guessing.

## Upload (Sta.sh)

With the `stash` scope, the Upload page submits the file to
`stash/submit` (title, artist comments, tags, mature flags
from the rating picker: suggestive/questionable →
mature/moderate, explicit → mature/strict + `sexual`) and
publishes with `stash/publish`, one file at a time on the
user's tap, like every other upload. If publishing fails after
a successful submit, the error says the work is waiting in
Sta.sh. JPG/PNG/GIF only.

## Still needs a real-device check

The OAuth callback on the phone (browser → deep link → token
exchange), mature unblur against a real account, collections/
feed shapes, and a real Sta.sh upload. The parsers, PKCE,
token refresh, guards and upload mapping are covered by local
tests against a stand-in server; DeviantArt itself can only be
proven on Okami's phone/account.

## HAR 2026-12-11 (status / literature-mobile / journal)

Three sanitized HARs (no Cookie/Set-Cookie/Authorization):
`/search/status-updates?q=twilight`,
`/search?q=literature+twilight` (mobile) and
`/search/journals?q=twilight`, each opening one result.
They confirm the website semantics already mapped: normal
literature is the all-search scoped by the `literature`
term, journals and status updates are their own search
categories, and results paginate by cursor. The internal
`_puppy` JSON behind those pages is deliberately not
adopted (session/CSRF web internals); story search stays
official-API literature + journal RSS supplement, and
status updates keep their existing website-search mapping.
The served search HTML carries no deviation anchors, so
there is no guest-HTML fallback to add.
