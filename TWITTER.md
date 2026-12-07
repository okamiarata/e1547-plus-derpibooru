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
trends all 200). Nitter mostly does not: every instance except
the default challenges this VM's datacenter IP (HTTP 403, shield
page). The default, `nohup.cz`, answers 200 with a real timeline
from this VM too (verified live 2026-12-03, round 24 fix) — but
instances can still challenge on a phone, so search can only be
fully proven on a real device.

## Auth (none)

- There is no account: the add form hides the Sign in segment for
  Twitter (guest-only) and requires nothing but the host. The
  status dot is **green by setup** (`identityStatus` returns `ok`
  — there is no sign-in to miss), but the availability check can
  drop it to amber (see below).
- `AccountClient.available()` probes **both halves** of the source:
  FxTwitter `/2/trends` (with the one-retry rule below; a second
  empty trends answer counts as FxTwitter down) and a real Nitter
  search (`GET {instance}/search?f=tweets&q=art`) through the same
  failover helper as user searches. Both halves are probed even if
  one fails, and the results are recorded separately
  (`nitterAvailable`, `fxTwitterAvailable`). Either half down
  throws its typed warning exception, drops the switcher dot to
  amber (`identityStatusWithAvailability`), and shows the drawer
  warning naming which half failed; it does not push a blocking
  "host unavailable" page, because the other half may still work.
  `identityStatus` itself stays local-only (round 8 design):
  Twitter is always `ok` by setup, and the network result is
  overlaid on top of it.
- The **Nitter instance is per-identity config**, stored in the
  identity's headers map under `X-Twitter-Nitter-Instance` — the
  same pattern as the Philomena API key: it is never sent as an
  HTTP header (stripped in `createDefaultDio`), and the search code
  reads it back through `twitterNitterInstance()`. Default:
  `https://nitter.click` (phone re-verified 2026-12-06; the old
  default nohup.cz no longer loads even profiles on the phone).
  The suggestions are exactly the 8 instances Okami verified on
  their phone with Nitterium (2026-12-03): `nohup.cz`,
  `shitter.thepixora.com`, `xitter.cf`, `nitter.click`,
  `nitter.netbub.com`, `nitter.jaydenha.uk`, `xnologin.com`,
  `shi.meowing.de`. `nitter.jaydenha.uk` used to be the default
  (the only one of 18 that rendered a timeline in twitterapi.io's
  2026 check); from this VM it now answers 403, but it works on
  Okami's phone so it stays suggested. The form shows the field when the
  host is Twitter (add and edit), with the suggested instances as
  chips; `LoginLoadingDialog` merges it via the new `extraHeaders`
  parameter (existing extra headers are left untouched when it is
  not passed). An empty field falls back to the default. All eight
  suggestions render as chips.
- **Nitter failover:** every Nitter read (tweet search, list
  search, list timeline, availability search probe) starts with the
  configured instance — or, for a later search page, the instance
  that issued the cursor — then tries the eight verified
  suggestions in their stable order, deduplicated. A custom
  configured instance therefore caps at nine attempts; each
  candidate is tried once. Failover happens on 403/challenge,
  408, 429, 5xx, timeouts/connection errors, and HTML with no
  timeline markers. Attempts are paced by at least 250 ms,
  honoring `Retry-After` up to a five-second cap. Search pages
  remember the responding instance with the cursor and drop tweet
  ids already seen in the walk, so a failover page cannot repeat
  results. If every candidate fails, the error says none answered
  and lists each host's reason.
- **FxTwitter retry:** profile, timeline/statuses, single status,
  thread, trends, resolved status links, References and tag sync
  share `fxTwitterGet`, which retries once after 750 ms (or capped
  `Retry-After`) on 404 flap, 408, 429, 5xx and transport errors.
  Other 4xx answers are not retried. A status read that still
  returns no status after the retry is treated as deleted,
  protected or otherwise unavailable. Empty trends are also
  retried once; a second empty answer shows a readable empty
  state with retry and fallback searches instead of a dead page.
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
| Thread | `GET /2/thread/{id}`; opens from COMMENTS as a comment-style thread (author/text/media, text-only tweets without image placeholder), the Bluesky pattern |
| Trends (home) | `GET /2/trends` — the home page of a Twitter identity is the trends list; tapping one runs a Nitter search for it |
| Pools (lists) | `GET {instance}/search?f=lists&q=...` (list search) and `GET {instance}/i/lists/{id}` (a list's timeline, parsed with the search parser) — Twitter has no comics, so lists fill the Pools section (round 24) |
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

### Twitter lists in Pools (round 24, 2026-12-04)

**Decision (Okami):** there are no comics on Twitter as such —
there is no universal hashtag to verify a comic with — so in
Nitter the Twitter **lists** appear in the Pools section
**instead of** comics.

**What works — verified live from this VM against the default
instance `https://nohup.cz` (browser UA, 2026-12-04):**

| What | Nitter request | Result |
|---|---|---|
| List search | `GET {instance}/search/?q=furry&f=lists` | HTTP 200, 9 lists for `furry` |
| List timeline | `GET {instance}/i/lists/1786910973544050847` | HTTP 200, 101 tweets |

**Flow:** the Pools page of a Twitter identity shows a list
search instead of pools: type a list name (e.g. `furry
artists`), get the matching lists (name, owner, member count,
description, banner), tap one to open its timeline — the
list's tweets in chronological order (newest first, the order
Nitter serves them), with photos and videos, paged with the
instance's `cursor` ("Load more"). Both calls live in
`PoolClient` (`searchTwitterLists`, `twitterListTimeline`) and
share the search's readable instance errors (challenge / 403 /
down → "try another instance in the source's settings").

**List search parsing (`twitterListsFromHtml`):** each list is
`div.timeline-item.list-result`, with
`a.list-name.fullname[href="/i/lists/<id>"]` (name + id),
`span.list-members` (`· 281 members`), the owner in
`.list-result-context` (`a.fullname` + `a.username`), an
optional `.list-result-description`, and an
`a.list-result-banner img` (relative `/pic/…` URL, resolved
against the instance like post media). Two of the 9 lists in
the fixture carry **no owner block at all** — handle and
display name are `null` there, not an error — and the banner is
sometimes a plain media image instead of a `list_banner_img`
URL. Pagination is the same `div.show-more a[href*="cursor="]`
link as the post search.

**A list's timeline is a standard Nitter timeline:** its items
are the same `div.timeline-item` markup, so they are parsed
with the existing `twitterSearchPageFromHtml` (media
absolutization included — the round 24 relative-URL fix
applies here too), including its `cursor`. The page header
(`"Furry & Animal Games" by @GamingFurever` +
`.timeline-description`) is not parsed: the list's name,
owner, member count and description already come from the
search result.

**What does NOT work — the per-user lists page:**
`GET {instance}/NASA/lists` answers HTTP 200 with Nitter's
**"Unsupported feature"** overlay (`lists-unsupported.html`
fixture): Nitter has no `/{handle}/lists` route, so there is no
way to list "the lists of @handle". That is why the Pools page
only offers search by list name. If Nitter ever adds the route,
the mapping script's live check (`/{handle}/lists` still
"Unsupported feature") will fail and say so.

**Limits:** no "everything" list search (an empty query returns
no lists, like the post search); no members page
(`/i/lists/{id}/members` is not read); a list's tweets are the
members' tweets in chronological order — there is no comic
reading order, no oldest-first switch, and no list cover beyond
its banner. A list that is deleted or protected answers with
the same readable instance error as a failed search.

### Round 24 fix — Nitter search images did not load (2026-12-03)

**Symptom:** Okami searched on FluffyHoof and the results loaded,
but no image loaded. In Nitterium the only instance that worked
for them was `nohup.cz`.

**Root cause:** Nitter serves its media through its own proxy
with **relative** URLs — no host at all — and the parser stored
them verbatim, so the image loader had nowhere to go:

- Real HTML from `https://nohup.cz/search/?q=furry+art&f=tweets`
  (curl, browser UA, 2026-12-03, HTTP 200, 18 timeline-items):
  `a.still-image` href `/pic/orig/media%2FHYpcDPJXQAAgwgC.jpg`,
  its `img` src
  `/pic/media%2FHYpcDPJXQAAgwgC.jpg%3Fname%3Dsmall%26format%3Dwebp`
  (the `?name=small&format=webp` is percent-encoded *inside* the
  last path segment). The author avatar is the same shape:
  `/pic/profile_images%2F…`.
- `twitterPostFromNitterItem` took `still?.attributes['href']`
  as the `file`, `twitterPreviewVariantUrl` only rewrites
  `pbs.twimg.com` hosts, and `twitterSearchPageFromHtml` never
  received the instance base, so a relative URL passed through
  intact.

**Fix:** the instance base is threaded client →
`twitterSearchPageFromHtml(html, instance)` →
`twitterPostFromNitterItem(item, instance)` (`_fetchTwitterSearchPage`
already knew it), and every media URL is resolved against it
(`_nitterAbsoluteUrl`):

- `file`, `sample`, `preview` for photos; `a.video-download`
  href, `video source` src and `video poster` for videos (same
  potential problem with relative `/vid/…` URLs).
- Small/medium variants are derived from the `/pic/orig/…` path
  (drop `orig/`, append the variant encoded exactly the way
  Nitter's own `<img>` does it — `_nitterPicVariantUrl`); the
  derived `small` URL is byte-identical to Nitter's `<img>` src.
  Direct `pbs.twimg.com` links still go through
  `twitterPreviewVariantUrl` as before.
- The author avatar is intentionally **not** parsed: `Post`
  carries no author-avatar field — the avatar on the detail page
  and profile comes from the FxTwitter profile, whose
  `avatar_url` is an absolute `pbs.twimg.com` URL.
- Default instance changed to `https://nohup.cz` (see above);
  the mapping script's Nitter live check now asserts 200 with a
  timeline from `nohup.cz` instead of a 403 from `jaydenha.uk`.

**Ground truth:** a real `nohup.cz` search page, fetched fresh
with a browser UA and saved as
`test/post/data/fixtures/twitter/search-nohup-real.html` (18
items, 17 with a photo, 1 text-only), plus a hand-built
relative-URL video page (`search-video-relative.html`). The Dart
tests assert `file`/`preview`/`sample` come out as absolute
`https://nohup.cz/pic/…` URLs. The first item of the real page
is a retweet, so its parsed id is the retweeter's status id
(pre-existing retweet behaviour, unchanged by this fix).

## What is NOT supported (read-only source)

- Favorites, votes, editing posts, artist recommendations,
  tags (lists/previews/aliases), comments, user lists: every
  client throws a readable `UnsupportedError`
  (`PostClient`, `TagClient`, `PoolClient`, `CommentClient`,
  `UserClient.get` by numeric id). The detail page hides the
  comments section on Twitter (`CommentDisplay`,
  `SliverPostCommentSection`). **Pools are the exception:**
  the Pools page shows Twitter lists instead of pools (round
  24 — see above); `PoolClient.get`/`page` still throw for
  numeric pool ids, which Twitter has none of.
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
  `nitter.tiekoetter.com` 302s. The exception is the default,
  `nohup.cz`, which answers 200 with a real timeline (verified
  live 2026-12-03, round 24 fix). Only real-device testing can
  prove the search path on a phone. The default instance is the
  one Okami verified on their phone; the form offers the 8
  instances they verified with Nitterium as fallbacks — nothing
  else, so no dead instance is advertised.

## Files

- `lib/shared/data/twitter.dart` — host check, Nitter instance
  config, challenge detection, link parser, search translation.
- `lib/post/data/twitter.dart` — FxTwitter + Nitter parsers, link
  resolver. `TwitterList` / `twitterListsFromHtml` /
  `twitterListFromNitterItem` (round 24): the list search.
- `lib/post/data/client.dart` — Twitter branches (search, get,
  byIds, trends, thread, no votes/favs).
- `lib/account/data/client.dart`, `lib/user/data/client.dart`,
  `lib/tag/data/client.dart`, `lib/pool/data/client.dart`,
  `lib/comment/data/client.dart` — per-client Twitter branches.
  `PoolClient.searchTwitterLists` / `twitterListTimeline`
  (round 24): Twitter lists in Pools.
- `lib/pool/widget/pools.dart` — the Pools page branches to
  `TwitterListsPage` on a Twitter source (round 24).
- `lib/pool/widget/twitter.dart` (round 24) —
  `TwitterListsPage` (list search + results), `TwitterListTile`
  and `TwitterListPage` (the list's timeline).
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
  JSON files + hand-built Nitter HTML + one real `nohup.cz`
  search page + three real `nohup.cz` list pages, round 24:
  `lists-search-furry.html`, `list-timeline.html` — trimmed to
  the first 8 items + the "Load more" link — and
  `lists-unsupported.html`).
- Mapping script: `tool/philomena_mapping_check.py` (round 23
  static checks + live FxTwitter/Nitter checks; round 24 checks
  for the relative-URL fix and the `nohup.cz` default, plus the
  lists checks: static symbols + live `f=lists` and
  `/i/lists/{id}` checks and the live "per-user lists page still
  unsupported" check).

## Test on a real device

1. Add the source: pick **Twitter / X** from the preset list.
   The form shows only Guest (no Sign in) and the Nitter instance
   field with the default `nohup.cz`.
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
9. **Pools → Lists**: open Pools with the Twitter source: it
   shows a list search, not pools. Type `furry artists` and
   search — the results are Twitter lists (name, owner, member
   count, description, banner). Tap e.g. **Furry & Animal
   Games** (by @GamingFurever, 281 members): its timeline opens
   with photos and videos; **Load more** loads the next page.
   An empty search shows no lists (there is no "everything"
   list search).
10. Check the **source switcher dot** is green for the Twitter
    identity, and that Favorites shows a readable
    "not supported" error instead of crashing.


## Phone re-verification 2026-12-06 (instance capabilities)

- Search-capable, challenge-gated: `nitter.click`
  (click-to-continue link — Dio follows it once, keeps the
  cookie per instance, retries) and `shitter.thepixora.com`
  (human captcha — never automated; visible WebView resolver,
  cookie captured per instance).
- Profile-only, excluded from search/list failover: `xitter.cf`,
  `nitter.netbub.com`, `xnologin.com` (Anubis), `shi.meowing.de`
  ("Checking browser").
- Down on the phone: `nohup.cz`, `nitter.jaydenha.uk`.
- Challenge HTML 200 is detected (evil-bots, checking-browser,
  Anubis, DogWAF, not-a-bot) and fails over; the error names
  each tried instance and reason. Per-instance cookies persist
  in the identity config (`X-Twitter-Nitter-Cookies`), never as
  a base Cookie header.
- Gallery search/list timelines are media-only; text-only
  tweets belong to the Timeline, no placeholder image.
