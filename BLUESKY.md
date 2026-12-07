# Bluesky source

Bluesky (`bsky.app`) is a gallery source in both modes, like the
other sources: **guest** or **sign-in**, at the user's choice.
It talks to the official AT Protocol APIs with a hand-written Dio
client (`lib/shared/data/bluesky.dart`,
`lib/post/data/bluesky.dart`) — no SDK, no scraping.

## Guest vs sign-in

- **Guest** reads the public API
  (`https://public.api.bsky.app/xrpc`): profiles, author feeds,
  single posts, threads, actor search, custom feed generators,
  and the What's Hot feed as home. Hashtag/text search is **not**
  available to guests — `app.bsky.feed.searchPosts` answers 403
  unauthenticated — so a guest search shows a banner explaining
  that sign-in unlocks it instead of a bare failure.
- **Sign-in** uses an identifier (handle, email or DID) plus an
  **app password** (Bluesky Settings → App passwords — never the
  main password) against `com.atproto.server.createSession` on
  `https://bsky.social/xrpc`. The app password is used once for
  that call and is **never stored or logged**; only the DID,
  handle, access JWT and refresh JWT are kept (in the identity's
  headers map, stripped from ordinary Dio requests). The client
  refreshes the access token itself
  (`com.atproto.server.refreshSession`, proactively near expiry
  and once on a 401/`ExpiredToken`, deduplicated across
  concurrent calls). A dead refresh token clears the tokens,
  keeps DID/handle for re-login, marks the session expired
  (amber dot + drawer warning), and public reads fall back to
  guest. Switching the identity back to Guest logs out
  (`deleteSession`, best-effort) and clears the session locally.
- With sign-in, home is the user's timeline
  (`app.bsky.feed.getTimeline`), hashtag/text search works, and
  the heart likes/unlikes (`app.bsky.feed.like` records).
  `fav:<handle>` lists an actor's likes.

## Upload (Submit) and Pools

- **Upload** (signed in only): the Upload page offers Bluesky as
  a target and posts one image by hand —
  `com.atproto.repo.uploadBlob` + `com.atproto.repo.createRecord`
  (`app.bsky.feed.post` with an `app.bsky.embed.images` embed,
  hashtag/link facets, up to 8 record tags, and a self-label
  from the rating picker: suggestive → `suggestive`,
  questionable → `nudity`, explicit → `sexual`). Limits are the
  lexicon's: JPG/PNG/WebP, image blob ≤ 1,000,000 bytes, post
  text ≤ 300 characters; the app does not resize/recompress, an
  oversized file is refused with that message. A guest account
  shows in "Upload to" disabled, saying sign-in unlocks it.
- **Pools** lists custom feeds, like Twitter lists: signed in,
  the account's saved/pinned feeds first
  (`app.bsky.actor.getPreferences` → `getFeedGenerators`), then
  popular feeds (`app.bsky.unspecced.getPopularFeedGenerators`,
  searchable); guests see popular feeds with the saved-feeds
  sign-in limit stated. Tapping a feed opens it (`feed:<uri>`).

Out of scope, deliberately: DMs, follow/unfollow, reposts as an
action, and reports/flags. Those actions are hidden or throw a
readable `UnsupportedError`.

## Search translation

- Empty query: signed-in timeline, guest What's Hot
  (`at://did:plc:z72i7hdynmk6r22z27h6tvur/app.bsky.feed.generator/whats-hot`).
- `order:rank` alone: What's Hot.
- `user:<handle>` (or a bare handle): author feed
  (`getAuthorFeed`, `posts_no_replies`).
- `fav:<handle>`: actor likes (`getActorLikes`).
- `feed:<at-uri>`: custom feed generator (`getFeed`).
- Anything else: text/hashtag search (`searchPosts`, sign-in
  only). `~tag` terms become OR groups; `-term` negations and
  unknown metatags are dropped rather than sent raw.

Pagination is cursor-based with seen-id dedupe across pages
(reposts repeat the original post).

## Mapping to Post

| Post field | Origin |
|---|---|
| id | Stable 31-bit FNV-1a hash of the AT URI (provisional handle+rkey hash for links); a per-run registry maps it back |
| file/sample | First image's `fullsize` (multi-image posts show the first image only — the model is one Post, one image); video HLS `playlist` |
| preview | Image `thumb`, or the video thumbnail |
| description | Record text |
| tags | Rich-text facet hashtags + record tags, all `general` |
| author | Handle (`uploaderName`), DID hash (`uploaderId`) |
| created | Record `createdAt` |
| score/favCount | Like count |
| commentCount | Reply count; replies open from COMMENTS as a comment-style thread (author/text/media, text-only replies without image placeholder), not a post grid |
| source URL | Canonical `https://bsky.app/profile/<handle>/post/<rkey>` |
| rating | **Approximate**, from content labels: `porn`/`sexual` → Explicit, `nudity`/`graphic-media`/`suggestive` → Questionable, no label → Safe. Label coverage is voluntary, so an unlabeled post can still be adult — the UI says so where the pattern allows |

Text-only and quote-only posts have no file and show as text
posts, like Twitter. External embeds use their thumbnail when
present; `recordWithMedia` uses its media.

## Limits and gotchas

- **Numeric ids are hashes**: a post id alone cannot rebuild
  its URL after a restart. Links, References, tag sync, manual
  works and Published Works keep the original bsky.app URL, and
  share/browse use the canonical source URL.
- **No forum, wiki or tag system** (Pools lists custom feeds,
  see above): those pages say so instead of querying bsky.app;
  Wiki/Tags falls back to
  WikiFur/Wikipedia and labels it as such. Hashtag autocomplete
  does not exist; search is free text.
- **Rating is approximate** (see above).
- **First image only** on multi-image posts.
- Video is HLS (`.m3u8`) and plays through the MediaKit/mpv
  player.
