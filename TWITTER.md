# Twitter / X source

Twitter / X support in FluffyHoof, added in round 23 (2026-12-03).
Twitter has **no free official API for the app to use**: the X API
v2 is pay-per-use with prepaid credits (post read $0.005), and
there is no free tier for new developers. So the source reads
Twitter through two community proxies instead, and it is
**read-only and guest-only**: no account, no sign-in, no likes, no
posting, no DMs, no follows.

## The two proxies

| What | Where | How |
|---|---|---|
| Search | A **Nitter instance** (the archived zedeus/nitter, or a Teapot/Teapawt fork) | `GET {instance}/search?f=tweets&q=...`, HTML parsed back into posts (`div.timeline-item`, the markup in `src/views/tweet.nim`) |
| Profiles, timelines, single tweets, threads, trends | **FxTwitter v2** (`https://api.fxtwitter.com`, no auth) | `GET /2/profile/{handle}`, `/2/profile/{handle}/statuses`, `/2/status/{id}`, `/2/thread/{id}`, `/2/trends` |

The app never contacts x.com itself. FxTwitter answers from this
VM (verified live 2026-12-03: profile, statuses, status and
trends all 200). Nitter does not: every instance challenges this
VM's datacenter IP (HTTP 403, shield page), so search can only be
proven on a real device — the mapping script's Nitter live check
asserts exactly that 403, the same pattern as the FurAffinity
`/submit/` check.

## Auth (none)

- There is no account: the add form hides the Sign in segment for
  Twitter (guest-only) and requires nothing but the host. The
  status dot is **always green** for a Twitter identity
  (`identityStatus` returns `ok` — there is no sign-in to miss).
- `AccountClient.available()` probes FxTwitter `/2/trends`
  instead of the host: that is what the availability check (and
  the dot) actually prove.
- The **Nitter instance is per-identity config**, stored in the
  identity's headers map under `X-Twitter-Nitter-Instance` — the
  same pattern as the Philomena API key: it is never sent as an
  HTTP header (stripped in `createDefaultDio`), and the search code
  reads it back through `twitterNitterInstance()`. Default:
  `https://nitter.jaydenha.uk` (the only one of 18 probed
  instances that rendered a timeline to a plain HTTP client in
  twitterapi.io's 2026 check). The form shows the field when the
  host is Twitter (add and edit), with the suggested instances as
  chips; `LoginLoadingDialog` merges it via the new `extraHeaders`
  parameter (existing extra headers are left untouched when it is
  not passed). An empty field falls back to the default.
- One guest identity per host: adding a second Twitter guest
  reuses the existing identity (the app's duplicate rule), so the
  new instance value is dropped — to change the instance, edit the
  existing Twitter source.

## Reads

| e1547 call | Twitter request |
|---|---|
| Search | `GET {instance}/search?f=tweets&q=...` (Nitter HTML). Pages walk forward with the instance's `cursor` (the "Load more" link), cached per query like the FA URL-chain walker (`_twitterSearchCursors`) |
| Tweet | `GET /2/status/{id}` (FxTwitter) |
| Profile / timeline | `GET /2/profile/{handle}`, `GET /2/profile/{handle}/statuses?count=…&cursor=…` |
| Thread | `GET /2/thread/{id}` (implemented + tested, not wired to the UI in v1) |
| Trends (home) | `GET /2/trends` — the home page of a Twitter identity is the trends list; tapping one runs a Nitter search for it |
| Author tap | `UserLoadingPage.name` → `UserClient.getByName` → FxTwitter profile |

### Search translation (`twitterSearchQuery`)

Nitter passes `q` to X's search, so X's operators apply:

- `user:<handle>` → `from:<handle>`.
- `order:score` / `order:favcount` / `order:rank` → the Top tab
  (`f=top`); any other `order:` → Latest (`f=tweets`).
- A leading `-` stays a `-` (X's exclusion).
- Leading `~` tokens become an OR group: `~a ~b` → `(a OR b)`,
  kept together with parentheses so `cat ~a ~b` means
  `cat (a OR b)` and not `(cat a) OR b`.
- Any other `name:value` metatag (`rating:`, `score:`, `id:`,
  `pool:`, `fav:`, …) is dropped: it matches nothing on X, and
  leaving it in `q` would empty the search.
- Anything else (words, `#hashtags`, `@mentions`, quoted phrases)
  passes through as free text.
- `q` longer than 500 characters throws (Nitter's limit).

An empty query returns `[]`: there is no "everything" search on
Twitter, and the Search page opens empty. Hot (`order:rank` alone)
is empty for the same reason — it has no search terms, so the Top
tab never runs. The Trends home is the discovery surface.

### Post mapping (`twitterPostFromStatus`)

- `id` is the status id (a 64-bit snowflake, parsed from the JSON
  string — it fits in a Dart int).
- `file`/`sample`/`preview` come from the first media item: a
  photo's `?name=orig` URL is the file, `?name=medium` the sample
  and `?name=small` the preview; a video's direct mp4 URL is the
  file and its `thumbnail_url` the preview (with `variants`
  `{"WxH": file}`). A GIF arrives as a photo with a
  `transcode_url` (mp4): the file is the video, the still is the
  preview. A **text-only tweet has no file at all**: the tile shows
  the unavailable icon and the detail page shows the text — the
  page filter only drops Flash posts (`_filterTwitter`), like FA.
- `score`/`favCount` are the like count; `commentCount` the reply
  count. There is no vote and no fav state.
- `rating` is `q` when `possibly_sensitive` is true, else `s`
  (Nitter items are always `s` — the timeline markup carries no
  sensitivity flag).
- `tags` are the `#hashtags` of the text, all `general`.
- `sources` holds the canonical `https://x.com/<user>/status/<id>`
  URL. `uploaderName` is the screen name; `uploaderId` is the
  numeric author id (0 for Nitter items — the timeline markup
  carries no numeric id).
- `createdAt` comes from `created_timestamp` (unix seconds) first,
  else the `created_at` Twitter date string; Nitter items use the
  date link's `title` (`Dec 2, 2026 · 9:23 PM UTC`).

### Nitter search parsing (`twitterSearchPageFromHtml`)

Selectors mirror the instance's own markup (`src/views/tweet.nim`
in the archived zedeus/nitter, `src/views/timeline.nim` for the
`cursor` link):

- Each post is `div.timeline-item` with `data-username`.
- `span.tweet-date a[href="/<user>/status/<id>#m"]` — the id comes
  from the href; its `title` is the full date.
- `.fullname-and-username` (`.fullname`, `.username`), `.tweet-content.media-body`.
- Attachments (`.attachments`): a photo is `a.still-image[href]`
  (orig) + nested `img[src]`; a video is `video[poster]` +
  `source[type="video/mp4"]`, with `a.video-download[href]` as the
  best mp4; a GIF is `video.gif source[src]`.
- `.tweet-stats` spans, in order: replies, retweets, likes, views.
- Pagination: `div.show-more a[href*="cursor="]` → the `cursor`
  param (the GraphQL bottom cursor, or `maxid:<id>`).
- Empty results = zero items + `timeline-footer`/`timeline-end`.
- A bot-challenge page (`Checking your browser`, `/__shield`,
  `Anubis`, `Prove You're Human`) becomes a readable error telling
  the user the instance did not answer and can be changed in the
  source's settings (`twitterNitterInstanceHelp`); so do 403/429/
  5xx and connection failures (`_twitterSearchError`).

A search item that fails to parse is skipped (the grid shows the
rest); a single tweet that fails to parse throws a readable
`FormatException`. Nitter photos have no dimensions in the HTML,
so they use the 400×400 fallback (like FA).

## What is NOT supported (read-only source)

- Favorites, votes, editing posts, artist recommendations,
  pools, tags (lists/previews/aliases), comments, user lists:
  every client throws a readable `UnsupportedError`
  (`PostClient`, `TagClient`, `PoolClient`, `CommentClient`,
  `UserClient.get` by numeric id). The detail page hides the
  comments section on Twitter (`CommentDisplay`,
  `SliverPostCommentSection`).
- Tag autocomplete returns `[]`: search is free text
  (`/2/typeahead` is out of v1).
- `/2/search` is **down with 503** (`X/Twitter search is
  unavailable due to current API limitations`, verified live
  2026-12-03) — that is why search goes through Nitter at all.
- The WebView fallback for Nitter (extracting the HTML after the
  challenge passes, Nitterium-style) was **not** implemented: the
  mobile executor is bound to the identity host page and the
  desktop `run` takes a host but is built around CSRF waits, so
  wiring a Nitter fetch through them would need a rewrite. It is
  documented as the follow-up if instances keep challenging.

## Links

`TwitterLinkParser` (hosts x.com, twitter.com incl. mobile.,
fxtwitter.com, vxtwitter.com, fixupx.com; `/<user>/status/<id>`,
`/i/status/<id>`, `/<user>`) is appended to `E621LinkParser`, so
every existing call site (AppLinkHandler, markup text, history,
pool input, task tiles) resolves Twitter links. The parsed `Link`
carries `host: 'https://x.com'`, and navigation only resolves it
in-app when the current identity is on that host (checked via
`IdentityClient` in `parseOnTap`): on another source the link
opens in the browser instead, because the detail page loads
through the current identity's clients and would fail there.

The FxTwitter resolver is reusable: `resolveTwitterStatusLink`
(`lib/post/data/twitter.dart`) takes a Dio and a pasted status
link and returns the tweet's text, author, media and hashtags.
The character gallery's tag sync uses it
(`syncCharacterTagsFromLink`, kind `twitter`): a tweet link syncs
its `#hashtags` as tags.

## Reliability notes (verified live 2026-12-03)

- **FxTwitter is a third-party proxy and it is flaky.** The
  profile endpoint 404s, then 200s, on identical requests
  (`/2/profile/NASA`, `/2/profile/elonmusk`); the statuses
  endpoint does the same. `UserClient.getByName` therefore falls
  back to the timeline on a profile 404: every status carries the
  author's full profile, so the newest status is the profile.
  The mapping script's live profile/statuses checks retry for the
  same reason.
- **FxTwitter's `/2/search` is down (503)** — see above.
- **Nitter instances challenge datacenter IPs.** From this VM,
  `nitter.jaydenha.uk` answers 403 with the shield page and
  `nitter.tiekoetter.com` 302s. Only real-device testing can prove
  the search path. The default instance is the one that served a
  timeline to a plain client in twitterapi.io's 18-instance probe;
  the form offers the community list as fallbacks.

## Files

- `lib/shared/data/twitter.dart` — host check, Nitter instance
  config, challenge detection, link parser, search translation.
- `lib/post/data/twitter.dart` — FxTwitter + Nitter parsers, link
  resolver.
- `lib/post/data/client.dart` — Twitter branches (search, get,
  byIds, trends, thread, no votes/favs).
- `lib/account/data/client.dart`, `lib/user/data/client.dart`,
  `lib/tag/data/client.dart`, `lib/pool/data/client.dart`,
  `lib/comment/data/client.dart` — per-client Twitter branches.
- `lib/identity/data/presets.dart` (preset), `lib/identity/data/status.dart` (green dot),
  `lib/identity/widget/form.dart` (Nitter field, no Sign in),
  `lib/identity/widget/loading.dart` (`extraHeaders`),
  `lib/client/data/dio.dart` (header stripped).
- `lib/post/widget/search/twitter.dart` (`TwitterTrendsPage`),
  `lib/post/widget/search/home.dart` (home branch),
  `lib/app/data/link.dart` (`TwitterLinkParser`),
  `lib/studio/data/tag_sync.dart` (tweet → hashtags),
  `lib/post/widget/detail/widget/comments.dart` (section hidden).
- Tests: `test/post/data/twitter_test.dart`, fixtures in
  `test/post/data/fixtures/twitter/` (6 real captured FxTwitter
  JSON files + hand-built Nitter HTML).
- Mapping script: `tool/philomena_mapping_check.py` (round 23
  static checks + live FxTwitter/Nitter checks).

## Test on a real device

1. Add the source: pick **Twitter / X** from the preset list.
   The form shows only Guest (no Sign in) and the Nitter instance
   field with the default `nitter.jaydenha.uk`.
2. Home shows the **trends** list (from FxTwitter). Tap a trend:
   it searches Nitter for it.
3. Search: type `furry art` — results from the Nitter instance,
   with photos. Scroll: more pages load (cursor).
4. Tap a **tweet with a photo**: detail shows the photo, text,
   author, date, likes/replies. Tap a **tweet with video**: the
   mp4 plays.
5. Tap an **author name**: the profile opens (avatar, bio,
   follower count, timeline).
6. Paste an **x.com status link** (e.g. in a character's manual
   reference or the tag sync): it resolves to text/author/media
   (tag sync takes the `#hashtags`).
7. **Change the instance**: edit the source, set another instance
   from the chips, save, search again.
8. **Dead instance**: set a bogus instance (e.g.
   `https://nitter.example.invalid`) and search — the error must
   say the instance did not answer and that it can be changed in
   the source's settings.
9. Check the **source switcher dot** is green for the Twitter
   identity, and that Favorites/Pools show a readable
   "not supported" error instead of crashing.
