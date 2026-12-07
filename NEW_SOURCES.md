# New sources: DeviantArt, yerf, anthro.art, db.fursuit.me

Bluesky (guest + app-password sign-in, official AT Protocol
API) is documented separately in `BLUESKY.md`. Pixiv (guest
public works + website-session sign-in for R18/bookmarks,
website ajax only, no borrowed app-API credentials) is
documented separately in `PIXIV.md`. DeviantArt (guest RSS +
official OAuth sign-in, public client + PKCE, no secret) is
documented separately in `DEVIANTART.md`; the RSS section below
is the guest half.

New read-only guest sources added in round 24 (2026-12-03), workstream J.
The research that drove this is
`~/workspace/goals/e1547-derpibooru-philomena-adapter/hidden_files/round24-new-sources-research.md`;
the endpoints below were verified live against the real sites that
day, and the fixtures in `test/post/data/fixtures/deviantart/` and
`test/post/data/fixtures/yerf/` are trimmed from those live captures
(CDN tokens redacted).

Both new sources follow the Twitter pattern from round 23, not the
FurAffinity one: branches inside the shared clients (`PostClient`,
`UserClient`, `TagClient`, `CommentClient`, `PoolClient`,
`AccountClient`), no `Client*` subclasses of their own, guest-only
identities (the add form hides Sign in, the status dot is always
green), and readable `UnsupportedError`s everywhere an action does
not exist.

## DeviantArt — public RSS + oEmbed (guest), OAuth (signed in)

Update (2026-12-07): the registered application is a **public**
client, so OAuth needs no `client_secret` in the APK — PKCE
authenticates the flow. Signed-in galleries, collections,
favourites, the watched feed, fave and Sta.sh upload go through
the official API; see `DEVIANTART.md`. The guest adapter below
is unchanged, and text search stays on RSS either way.

What the guest adapter uses is the public RSS backend, which
answers without any auth:

| What | Request |
|---|---|
| Gallery by user | `GET https://backend.deviantart.com/rss.xml?q=gallery:<user>&type=deviation&offset=<n*60>` — 60 deviations per page |
| Text search | `GET https://backend.deviantart.com/rss.xml?type=deviation&q=sort:time <terms> meta:all` |
| Detail | `GET https://backend.deviantart.com/oembed?url=<canonical-deviation-URL>` (JSON by default) |

Guest reads never contact `www.deviantart.com` itself.

### Mapping to Post

| Post field | Origin |
|---|---|
| id | Numeric deviation id from the canonical URL (`.../art/<slug>-<id>`) |
| title/description | RSS `title` (the RSS `<description>` is usually empty, just a thumbnail, so the title stands in); oEmbed `title` on detail |
| file/sample | RSS `media:content` (the "pre" image, ~894 px in the captured fixture); oEmbed `url` on detail when the RSS had none |
| preview | Largest RSS `media:thumbnail` (300w); oEmbed `thumbnail_url` on detail |
| author | RSS `media:credit` (name; the second credit is the avatar URL `a.deviantart.net/avatars/...`) / oEmbed `author_name` |
| created | RSS `pubDate` (RFC 822) / oEmbed `pubdate` (ISO) |
| rating | RSS `media:rating` / oEmbed `safety`: `nonadult` → Safe, `mature` → Questionable, anything else → Explicit |
| tags | oEmbed `tags` (comma-separated string), all `general` — the RSS `media:keywords` is empty |
| score/favCount | oEmbed `community.statistics.favorites` (0 in lists) |
| commentCount | oEmbed `community.statistics.comments` (0 in lists) |
| source URL | Canonical deviation URL (`link`) |

### Search translation (`deviantArtSearchQuery`)

- `user:<name>` alone → the user's gallery.
- `user:<name>` with other terms → text search with the documented
  `by:<name>` author scope.
- `order:` tokens are dropped: the RSS ignores ordering anyway.
- A leading `-` stays a `-`; a leading `~` is dropped (no per-token
  OR in the RSS — an OR search becomes an AND search).
- Any other `name:value` metatag is dropped.
- Empty query → the identity's own gallery when it has a username,
  otherwise no posts (there is no "everything" feed in the RSS).

### Limits and gotchas

- **Search results are not chronological** despite `sort:time`:
  the captured search's first result is from 2013. Search is for
  exploring by term, not for a chronological feed.
- **No tags in lists**: tags only arrive with the per-deviation
  oEmbed call (one extra request per detail open).
- **No favs/likes, no upload, no comments, no profile beyond name
  + avatar.** The app's fav stays local-only for this source.
- **Image URLs carry `?token=`** and probably expire: never cache
  them long-term — store the deviation id (and its canonical URL
  while the app runs) and re-resolve through RSS/oEmbed.
- **No id → URL lookup**: the detail fetch needs the canonical URL
  from the cached list post, so a deviation only opens from a
  gallery or a search in the same run. Opening one from a bare id
  throws a readable error saying so.
- **Mature content**: the research expected the anonymous RSS to be
  `nonadult`-only, but the live gallery capture contains `adult`
  items too — mature content *does* reach the RSS, and any rating
  other than `nonadult` is mapped to NSFW (see the table above).
  What is still unverified is whether the RSS *excludes* some
  mature works, or shows them all.
- **No `dc:creator`** in the live RSS (the research said there was
  one): the author comes from `media:credit` only.
- **Reliability**: the RSS backend is a legacy, undocumented
  endpoint that third parties report as occasionally unavailable;
  a failed fetch says so plainly ("try again later"). No rate
  limit is documented; requests are spaced like the other
  scraping sources, never parallel-batched.
- DA requires a `User-Agent` and gzip on requests: the app's agent
  is sent by default, and Dio handles gzip.

### What is tested, what is not

- Pure parsing is tested against the live fixtures
  (`test/post/data/deviantart_test.dart`): gallery/search RSS
  mapping, oEmbed merge, date/rating/link parsing, search
  translation, preset + green status, and the no-network client
  paths (empty query, uncached detail, unsupported actions).
- The networked search/detail fetches are **not** covered by a
  local-server test: the RSS/oEmbed bases are fixed constants
  (`backend.deviantart.com`), so no local stand-in can serve them
  — the same caveat as the Nitter search path. They still need a
  **real-device live check** (gallery, search, detail with tags).

## yerf — Yerf Historical Archive

Yerf was a furry art community (1996–2004, restored 2005–2006,
abandoned 2007); the site today is a frozen archive of ~50 000
all-ages images by 590 artists (counted in the live index capture),
kept by GreenReaper. Plain static HTML, no API, no auth, no
accounts, no search, no favs, no comments, and a permissive
`robots.txt` (only `/*&` and `/*?sort_by` are disallowed).

| What | Request |
|---|---|
| Front page (24 featured works) | `GET https://yerf.metafur.org/` (`ul.thumbs.front > li`) |
| Artist index (590 artists) | `GET https://yerf.metafur.org/yerfartists` (`div#artists a[href="<slug>"]`) — note: `/artists` is wrong (HTTP 500) |
| Artist gallery (30 works/page) | `GET https://yerf.metafur.org/<slug>?page=<N>` (`ul.thumbs.gallery > li`) |
| Thumbnail | `https://yerf.metafur.org/thumb/<w>/<h>/<slug>/<file>` (max 180 px per side in the gallery markup) |
| Full image | `https://yerf.metafur.org/<slug>/<file>` — direct, stable, no token |

### Mapping to Post

| Post field | Origin |
|---|---|
| id | Stable FNV-1a 32-bit hash of `<slug>/<file>` (see `yerfPostId`) — yerf has no numeric ids |
| title/description | The work's free-text description on the artist page (the front page has none) |
| file/sample | The full image (`/<slug>/<file>`); works are small (the captured one is 600 px wide) |
| preview | The gallery thumbnail (`/thumb/<w>/<h>/<slug>/<file>`) |
| author | Thumbnail `alt` text (`"<file> by <Artist Name>"`), falling back to the gallery page `<title>` |
| created | The work's `div.info` date link (`/date/YYYY-MM-DD`); front-page works have no date (epoch) |
| rating | Always Safe — the whole archive is all-ages by definition |
| tags | None — the archive has no tag system |
| score/favCount | None — there are no favs or likes |
| source URL | The artist's gallery URL |

### Search (there is none)

The site has no search, so a query is an artist lookup:
empty query → the front page (page 1 only); `user:<slug>` or a
single token → that artist's gallery (`?page=<N>`); anything else
(several terms) → a readable error saying yerf has no search and
to use a single artist name. The artist index is parsed and
exposed as `PostClient.yerfArtists()` (implemented + tested, no
UI lists it in v1 — the search box takes an artist slug directly).

### Limits and gotchas

- **No numeric ids**: the id is a hash, so it cannot be turned
  back into a URL — like DeviantArt, the detail page only works
  for a work already listed in this run (the client caches listed
  posts by id, the same pattern as FurAffinity's fav-link cache).
- **Frozen archive**: no new works, no follows, no interaction of
  any kind. The value is the historical catalogue (Chakat Goldfur
  etc.), not a feed.
- **Dates exist after all**: the research said works had no dates,
  but the live pages link each work's date as `/date/YYYY-MM-DD`
  in `div.info` — `createdAt` is real.
- **Courtesy**: the site's footer says all work is © its
  respective artist — the app credits the artist and links the
  archive page, as with other sources. Do not bulk-download the
  archive (4.5 GB): fetch on demand, by navigation.
- **No favs/likes, no upload, no comments, no tags.** The app's
  fav stays local-only for this source.

### What is tested

Everything, against the live fixtures plus a local HTTP server
(`test/post/data/yerf_test.dart`): front-page and gallery mapping
(including dates, descriptions and the next-page link), the artist
index, id stability, link parsing, preset + green status, and the
client end to end (front page, artist gallery by slug and by
`user:`, multi-term search error, cached detail, artist profile,
unsupported actions).

## anthro.art — implemented (guest)

anthro.art is **implemented** as a guest-only, read-only source
(see `ANTHRO_ART.md`): public listing data is embedded as JSON
in the HTML, pagination is 0-based (`pageno=`), thumbnails
derive the full image by removing the `_325` suffix, detail
rating is `viewType` 1–5 while list items carry `isNsfw`, and
guests only receive Everyone+Teen content server-side. Phone
verification is still needed for NSFW rating tiers, multi-image
works, video and any future login behavior.

## db.fursuit.me — implemented (guest)

db.fursuit.me is **implemented** as a guest-only, read-only
source (see `FURSUIT_ME.md`): browse/search/detail are plain
HTML, pagination is offset arithmetic, everything is safe,
and multi-photo suits are a parent Post plus child-photo
Posts (`parent:<id>` opens the extra photos). Phone
verification is still needed for original-photo sizes on
mobile data and any Cloudflare behaviour on the phone
network.

## Tailspace — Custom Host compatibility only (not a preset)

Tailspace is **not** a preset and **not** a recommended
Gallery or Feeds source (see `TAILSPACE.md`). Compatibility
exists only for a user who manually adds `tailspace.com`
as a Custom Host, at their own decision and
responsibility: guest HTML/JSON-LD reads, comics as a
parent Post plus child page Posts, Safe-ish as
`Rating.q` and Explicit as `Rating.e` (never safe), and
no `/api/` calls. Phone verification is still needed for
guest browse/detail on the phone network.

## FurPic — Custom Host compatibility only (not a preset)

FurPic is **not** a preset and **not** a recommended
Gallery or Feeds source (see `FURPIC.md`). Compatibility
exists only for a user who manually adds `furpic.net`
as a Custom Host, at their own decision and
responsibility: guest JSON reads, sequential and
human-paced, `Rating.s` (adult uploads are forbidden by
its terms and no rating flag is published), and no
account, likes, comments or Drive. Phone verification is
still needed for guest browse/detail on the phone network.

## What is left pending

- **DeviantArt OAuth** (blocked): Okami has not decided whose
  registered app the fork uses, or where the `client_secret`
  lives. Until then the RSS adapter above is the ceiling: no
  collections/favs, no upload, no mature-content guarantees.
- **DeviantArt live check on a real device**: gallery, search and
  detail fetches from the app (the RSS backend passed from this
  VM, but Cloudflare/rate-limit behavior on a phone is unproven),
  plus what the RSS returns for an author with mature works and
  how long the image `?token=` values live.
- **yerf on a real device**: parsing is verified against live
  HTML, but the client flow (front page → artist gallery →
  detail) has only run against the local test server.
- **anthro.art**: implemented guest-only; phone verification is
  still needed for NSFW tiers, multi-image works and video.
- **db.fursuit.me**: implemented guest-only; phone verification
  is still needed for multi-photo detail, search filters and
  original-photo loading.
- **Tailspace**: Custom Host compatibility only, no preset;
  phone verification is still needed for guest browse/detail
  on the phone network.
- **FurPic**: Custom Host compatibility only, no preset;
  phone verification is still needed for guest JSON
  browse/detail on the phone network.
- **Mapping checks**: the philomena mapping script checks for
  these sources are *not* in this round — see the report for the
  list to add (the parent agent owns `tool/philomena_mapping_check.py`
  and `PHILOMENA.md`).
