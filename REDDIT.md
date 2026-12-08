# Reddit Gallery

Reddit is a read-only Gallery source with two modes: guest, or
signed in with a captured website session. It reads JSON
listings from `old.reddit.com`:

- `/r/<subreddit>/<hot|new|top|rising|controversial>.json`
- `/r/<subreddit>/search.json?q=...&restrict_sr=1`
- `/comments/<base36-id>.json?limit=1`
- `/user/<username>/submitted.json`
- `/user/<username>/about.json`
- `/users/search.json`

The add/edit form stores the home subreddit as per-identity
config (`X-Reddit-Subreddit`, stripped before HTTP requests).
The default is `r/furry`. Search syntax:

- empty: configured subreddit, hot
- `r/<name>` or `subreddit:<name>`: another subreddit
- plain words: search inside the selected subreddit
- `order:hot|new|top|rising|controversial`
- `top:hour|day|week|month|year|all`
- `user:<name>` / `uploader:<name>`: submitted posts
- `id:<base36>`: one post
- `parent:<base36>`: gallery child images
- `rating:s` / `rating:e`: filter by Reddit's `over_18` flag

Pagination uses Reddit's `after` cursor and dedupes post ids
across pages. Requests are serialized with at least one second
between starts. HTTP 429 honors a short `Retry-After` once and
then surfaces a rate-limit error.

## Guest and website session

Guest JSON works on some connections and is walled off on
others, while the same browser signed in loads it fine. The
optional sign-in therefore captures the website session from
an in-app WebView (desktop: a native browser window), exactly
like FurAffinity/Pixiv:

- The session cookies are `reddit_session` (the principal
  logged-in cookie old-Reddit JSON reads) and its modern
  companion `token_v2`. All Reddit cookies are captured from
  both `www.reddit.com` and `old.reddit.com`.
- Auto-save requires proof, never cookie presence alone: the
  loaded page must name the signed-in user (old-Reddit header
  or config blob, or the current site's logged-in bootstrap)
  and be neither the login page nor a bot check. The WebView
  jar keeps the old session on purpose, so the login form
  loads with it already present.
- The stored `Cookie` header is applied explicitly to every
  JSON request and to the availability check, together with
  the browser user agent the session was captured under.
  Reddit uses dart:io's Dio adapter (not Cronet) so the header
  is sent verbatim.
- If Reddit refuses a signed-in read (blocked, bot check, dead
  session), the request retries once as guest without the
  cookie, so a stale session never reads worse than guest.
  The availability check does not fall back: signed in, it
  proves the session on the old-Reddit home page first, then
  proves the JSON listing with it.
- `Set-Cookie` rotations of `reddit_session` / `token_v2` are
  folded in only from a response that proves the session (an
  HTML page naming the user, or `/api/me.json`). A public
  listing proves nothing and may mint an anonymous
  `reddit_session` that must never overwrite the stored one.
- Disconnect (Edit account → Website session), or switching
  the form to Guest and saving, removes the session cookies.
  Guest remains a complete setup; a username without a session
  is a warning, never an error.

The status dot and drawer warning tell the failure states
apart: guest blocked, session missing/expired, bot check,
rate limit, and ordinary failure each say so.

## Media and rating

`over_18: true` maps to explicit (`e`); otherwise safe (`s`).
Reddit has no questionable tier in this adapter.

Only clean media URLs are used:

- direct `i.redd.it` image/GIF/video URLs
- `preview.images[].source` and clean `resolutions`
- gallery `media_metadata[].s` and clean `p` previews
- hosted-video `fallback_url` MP4, with the clean preview poster

The blurred `preview.images[].variants.obfuscated`,
`variants.nsfw`, and gallery `media_metadata[].o` entries are
never used. Any URL carrying a `blur` query parameter is
rejected.

Multi-image galleries use one Post per image: page 0 is the
submission and later pages are synthetic children, so the
detail relationships strip pages through them. Self/link posts
remain readable text posts when they have no direct media.

## Limits

No OAuth credentials are shipped or invented. Votes, saves,
comment posting, pools, forum, wiki, upload, flags, and
reports are not available in the app for this source, session
or not — reading comments is: COMMENTS opens the submission's
comments (`/comments/<id>.json`, second listing) as a
comment-style thread (author/text/media, text-only comments
without image placeholder), the Bluesky pattern.
the session only proves the reads. Reddit can still block
datacenter or other connections, signed in or not, which is
why availability can show amber even though the source is
configured correctly. OpenRSS Reddit is only a possible
future fallback; its feed was frozen and is not the transport
used here.

## Saved subreddits

Reddit is not a single source: a second dropdown next to the
source switcher lists the saved subreddits. Pick one to read
it (it becomes the home subreddit), delete one with its trash
button, or add another — with an optional NSFW checkbox at add
time. The list is per-identity config (`X-Reddit-Subreddits`,
JSON, never sent as an HTTP header); the selected home stays
in `X-Reddit-Subreddit`, so an identity saved before the list
existed reads as its one home subreddit. The last saved
subreddit cannot be deleted (the source needs a home) — the
sheet says so instead of failing silently. A subreddit marked
NSFW reads as explicit even when a post's own `over_18` flag
is false; the mark only raises the rating.
