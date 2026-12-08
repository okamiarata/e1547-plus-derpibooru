# Feeds mode + Useful Pages

Feeds mode (round 24, W3, 2026-12-03/04) is the fourth drawer mode:
subscribed RSS/Atom/JSON feeds — fandom news, YouTube channels,
podcasts — read locally, plus wiki article search (WikiFur, MLP
Fandom wiki), and the Useful Pages list in the drawer. **Read-only,
manual refresh only**: nothing is fetched in the background, no
account, no key, nothing is uploaded anywhere. Feed URLs from
[RSS-Bridge](https://github.com/RSS-Bridge/rss-bridge) (a public
instance that turns sites without a feed into one) paste in like
any other feed URL — see [RSS-Bridge](#rss-bridge).

## What it is

| Piece | Where | How |
|---|---|---|
| Feeds page + feeds Home | `lib/studio/widget/feeds.dart` (`FeedsPage`, `FeedsManagePage`) | Aggregated items of the subscribed feeds, grouped by feed, newest first; manual refresh; tap opens the link in the browser / matching app |
| Feeds search | `lib/studio/widget/feeds_search.dart` (`FeedsSearchPage`) | Three tabs: **Feed items** (local filter over the subscribed feeds), **Wikis** (remote MediaWiki search) and **Fanfics** (Fimfiction import by URL/ID — see FANFICS.md) |
| Wiki search | `lib/studio/data/wiki.dart` (`WikiClient`, `wikiSites`) | One anonymous `GET` per wiki, no key: `action=query&generator=search&prop=extracts\|info` |
| Feed fetching + parsing | `lib/studio/data/feed_client.dart`, `lib/studio/data/feed_parser.dart` | Dio fetch, `xml` package parser (`parseFeed` dispatcher: RSS 2.0, Atom, RDF, JSON Feed) |
| Storage | `lib/app/data/storage.dart` (`feedsTablesV16Sql`) | Tables `feeds` and `useful_pages`, schema v16, same version as W2's studio tables |
| Repositories | `lib/studio/data/feed_repository.dart` | `FeedRepository`, `UsefulPagesRepository` — raw SQL, same pattern as `CharacterRepository` |
| Useful Pages | `lib/studio/widget/useful_pages.dart` (`UsefulPagesPage`) | Drawer entry just above Settings and About, in every mode; local list, starts empty |
| Navigation | `lib/app/data/navigation.dart` | `/` (feeds) → `FeedsPage(manage: false)`, `/search` (feeds) → `FeedsSearchPage`, `/feeds` → `FeedsPage`, `/useful-pages` → `UsefulPagesPage` |

The placeholder is gone: `lib/studio/widget/feeds_placeholder.dart`
was deleted and its three builders replaced. The mode branch W1 built
in `navigation.dart` is untouched.

## Feeds

A subscription is a URL + a category, stored in the `feeds` table
(`url` is unique). Adding fetches the feed once: a bad URL, a page
that is not a feed, or a feed that cannot be read is rejected with
its error instead of being saved, and the feed's own title becomes
the subscription name. The title re-syncs on every manual refresh
(a feed that renames itself renames its group header).

Categories (picked at add time, not detected): **News, Music, Videos,
Projects, Games, Community, General**. The Feeds page shows filter
chips for the categories actually in use. Item kind is detected per
item instead (see below) — category is the user's label for the feed,
kind is what the item is.

Items are never stored: every open / refresh fetches each feed once
and keeps the items in memory. One dead feed shows its error as a
card and never hides the others.

### The parser

`parseFeed` dispatches on the document itself: a body starting
with `{` is JSON Feed, anything else goes to `parseFeedXml` and is
routed by root element — `rss` → RSS 2.0, `feed` → Atom,
`RDF` → RDF (RSS 1.0). The XML side is namespace-agnostic
(matched by local name, so `media:content`, `content:encoded`,
`dc:date`, `yt:videoId` work whatever prefix the feed uses):

- RSS: title, link (or guid), description or `content:encoded`,
  `pubDate` (RFC 822, parsed by hand — `HttpDate.parse` only
  accepts a `GMT` zone, while real feeds carry numeric offsets
  like `+0000`) / `dc:date`, enclosure.
- Atom: title, `link rel="alternate"`, summary or content (or the
  `media:group` description, which YouTube feeds carry),
  `published` / `updated` (ISO 8601). Enclosures in Atom are
  `link rel="enclosure"` links — that is the shape RSS-Bridge's
  Atom output uses, and the kind detection reads them.
- RDF: the channel holds the title and the items are siblings of
  the channel under the root; items read like RSS items
  (title, link, description, `dc:date`). The format is
  effectively dead, but FeedKit still parses it and supporting
  it cost one branch, so it stays.
- JSON Feed 1.0: `title`, `items[]` with `id` / `url` /
  `external_url`, `title`, `summary` / `content_text` /
  `content_html`, `date_published` / `date_modified`, and
  `attachments[]` with `url` + `mime_type` (the kind signal, like
  an RSS enclosure). The version is not checked — a JSON object
  with an `items` list parses, whatever claims to be JSON Feed.
  This is the format RSS-Bridge emits with `format=Json`.
- Summaries are plain text: HTML in descriptions is stripped and
  the entities that survive XML parsing (CDATA content arrives
  literally) are decoded.
- Dates that cannot be read sort last instead of failing the feed.

Errors are `FeedParseException` with a message written for the UI
("That URL did not return an RSS or Atom feed", "The feed at …
answered with HTTP 404", "Could not reach …"), never a stack trace.

## The reader (in-app, 2026-12-04)

Feeds are no longer a list of links to the browser: tapping an
item opens it **inside the app**, with images, video and audio.

- **Excerpts without CSS.** `_plainText` strips `<style>` and
  `<script>` blocks *with their content* before stripping tags —
  a MailPoet newsletter style (`@media screen and (max-width:
  480px) {.mailpoet_button {width:100%!important;}}`) used to
  leak into the FurryRefuge subtitles as raw text.
- **Full content.** The parser keeps `FeedItem.content` (full
  HTML), `mediaUrl` and `imageUrl` — no schema change, items
  are still fetched live, never stored.
- **`FeedReaderPage`** (`lib/studio/widget/feed_reader.dart`):
  mobile/macOS render sanitized HTML in an embedded
  `webview_flutter` view (scripts, `on*` attributes and
  `javascript:` URLs stripped, loaded with `baseUrl` = the
  article link); Windows/Linux open a `desktop_webview_window`
  with a temp HTML file. YouTube items show the embed iframe,
  audio/video enclosures get players. "Open in browser" stays
  as an app-bar action. If the embedded view cannot load, the
  page falls back to the article URL.
- **Cards, not grid or list (round 25).** Feed items render
  as Cards in one merged chronological stream: header image
  (the item's first image), the feed's favicon + name, the
  full title, a text preview, the feed's original tags next to
  the manually added ones (marked with a pencil), a note at
  the bottom when one was added, and the like heart + "+"
  quick-save (Watch Later, Mark as read, Edit, Open in
  browser) writing to `feed_marks`. The old grid/list toggle
  is gone; `Settings.feedLayout` stays stored but dormant.
  The source selector (app bar, like the gallery's) filters
  the stream to All or one subscribed feed; the category
  chips compose with it. Favorites (`/feeds/favorites`, with
  a Watch Later filter) and History (`/feeds/history`) are
  drawer entries in the feeds group.
- **Drawer.** In feeds mode the drawer shows the 7 feed
  categories as their own entries (`/feeds/news`, `/music`,
  `/videos`, `/projects`, `/games`, `/community`, `/general`
  — the same page pre-filtered) plus a **Wiki** entry
  (`/feeds/wiki`, the search page on its wikis tab).

## Multimedia feeds (H2)

The mode supports multimedia feeds through the same RSS/Atom pipe —
no separate adapters, no keys. Per-item kind is detected from the
XML and shown as an icon + label on the item:

| Kind | Detected from |
|---|---|
| Video | `yt:videoId`, `media:content` with `medium="video"` or a video MIME type, a video enclosure, or a youtube.com / youtu.be link |
| Audio | `media:content` / enclosure with an audio MIME type or `medium="audio"` |
| Article | everything else |

Tapping an item opens it in the in-app reader (above), which
plays its audio/video; "Open in browser" is still available
from the reader.

### Vias investigated

| Via | Verdict | Why |
|---|---|---|
| **YouTube channel RSS** (`youtube.com/feeds/videos.xml?channel_id=…`) | ✅ implemented | No key, no account. Every public channel has one; 15 latest uploads as Atom with `yt:videoId`, `media:group` description/thumbnail, publish date, views/likes. Verified against the documented structure (multiple sources, checked Nov 2026). The add-feed form also converts a pasted `youtube.com/channel/UC…` URL or a `playlist?list=PL…` / watch URL with `list=…` into the feed URL. |
| **YouTube playlist RSS** (`…?playlist_id=…`) | ✅ implemented | Same endpoint, same parser. `UU…` (all uploads), `UULF…` (no Shorts) variants work too — paste the feed URL. |
| **Podcast RSS** (generic RSS 2.0 with enclosures) | ✅ implemented | Any podcast feed URL works; audio/video enclosures and `media:content` decide the kind. |
| **SoundCloud RSS** (`feeds.soundcloud.com/…/sounds.rss`) | ⚠️ partially | The feed itself is plain RSS and parses fine — but the URL only exists in the owner's SoundCloud Settings → Content, per account, with per-track opt-in, and a username cannot be resolved to a feed URL without the API. So: paste the feed URL from your own SoundCloud settings and it works; there is no "add a SoundCloud user" flow. Via RSS-Bridge, a SoundCloud username *can* be followed (see below). |
| **Bandcamp** | ✅ via RSS-Bridge | No public RSS per artist/label — but `BandcampBridge` exists: by tag, by band, by label, or by album. Paste the bridge URL as a feed. |
| **Spotify** | ❌ not implemented | No RSS; needs the Web API + OAuth. No RSS-Bridge bridge either. |
| **Twitch** | ✅ via RSS-Bridge | No RSS natively; needs the Helix API + a client ID — but `TwitchBridge` does it for you (channel videos, by type). Paste the bridge URL as a feed. |
| **Mastodon** | ✅ via RSS-Bridge | No per-user feed natively — `MastodonBridge` reads a user's ActivityPub outbox by `@user@instance`. The furry community is large on Mastodon, so this is the main social source. |
| **itch.io** | ❌ not implemented | No documented per-creator RSS feed, and no RSS-Bridge bridge found. |
| **Vimeo** | ❌ not investigated | No fandom need surfaced; same "paste the feed URL" path would apply if a feed exists. |

Limits: YouTube feeds carry only the 15 latest uploads, no duration
and no live status. `@handle` / `/user/` / `/c/` channel pages
resolve in the app itself: the add form reads the channel page
and takes the channel ID from its canonical link (no API key,
verified live 2026-12-05 on `youtube.com/@okamiarata`).
Thumbnails are shown as the card header image.

Telegram channels are a guest Feeds source through the
public `t.me/s/<channel>` preview — saved channels in the
second dropdown, optional NSFW mark at add time, no channel
preloaded. See TELEGRAM.md.

## RSS-Bridge

[RSS-Bridge](https://github.com/RSS-Bridge/rss-bridge) is a PHP app
that generates RSS/Atom/JSON feeds from sites that have none. **No
code change was needed to support it**: a bridge URL is just a feed
URL — paste it in the add-feed form like any other. Bridge output
is Atom (or JSON Feed with `format=Json`, also parsed), and the
parser was checked against the real output: RSS-Bridge's Atom
entries use a `rel="alternate"` link, a `rel="enclosure"` link per
enclosure, `published`/`updated`, `content` type html and
`media:thumbnail` — all handled. **No own server in this round**:
the user uses a public instance.

How to use it:

1. Open a public instance — the official one is
   `https://rss-bridge.org/bridge01/` (the full list of public
   instances is at
   `https://rss-bridge.github.io/rss-bridge/General/Public_Hosts.html`).
2. Pick a bridge, fill in its parameters, choose format **Atom**.
3. Copy the URL it generates and paste it in FluffyHoof as a feed
   URL. The feed's title becomes the subscription name, same as
   any other feed.

Bridges relevant to furry/brony sources (parameters verified
against the bridge sources at master, 2026-12-04; the official
instance's YoutubeBridge output was verified live the same day):

| Bridge | What it covers | Example (against `https://rss-bridge.org/bridge01/`) |
|---|---|---|
| **YoutubeBridge** | Videos by channel ID (`c`), by username (`u`), **by custom name (`custom` — also resolves `@handle` / custom names; the app resolves those itself now, so this is a fallback)**, by playlist ID (`p`), search result (`s`); 10 newest videos, optional duration filters | `?action=display&bridge=YoutubeBridge&context=By+custom+name&custom=GoogleDevelopers&format=Atom` |
| **SoundcloudBridge** | Tracks/albums/playlists/reposts/likes/all by username (`u`, `t`); 10 newest | `?action=display&bridge=SoundcloudBridge&u=furryfm&t=tracks&format=Atom` |
| **TwitchBridge** | Channel videos (`channel`, `type` = all/archive/highlight/upload/…; default archive) | `?action=display&bridge=TwitchBridge&channel=criticalrole&type=archive&format=Atom` |
| **BandcampBridge** | New releases by tag (`tag`), by band (`band`), by label (`label`), by album (`band`+`album`); `type` = releases/changes/tracks, `limit` | `?action=display&bridge=BandcampBridge&context=By+band&band=aesoprock&type=releases&limit=5&format=Atom` |
| **MastodonBridge** (listed as "ActivityPub") | Recent statuses from any Mastodon/Pleroma/Misskey account (`canusername` = `@user@instance`) | `?action=display&bridge=MastodonBridge&canusername=@sebsauvage@framapiaf.org&format=Atom` |
| **RedditBridge** | Posts from a user/subreddit | ⚠️ treat as a bridge to spring 2027 only: Reddit's native `.rss` died Nov 2026, and the bridge reads the unauthenticated old.reddit JSON API, which Reddit says loses access after 12 Jan 2027 (public API ends by Mar 2027) |
| **RumbleBridge, TikTokBridge, TelegramBridge, YouTubeCommunityTabBridge, CssSelectorBridge, XPathBridge, FeedMergeBridge, FilterBridge** | More sources / generic scraping and feed combining | see the bridge list on the instance — same paste-as-a-feed flow |

Caveats:

- A public instance is a shared service: it can be slow, rate-limited
  or down, and its cache means items appear with a delay (most
  bridges cache 5–15 min). A bridge that fails shows its error as
  the feed's error card, like any dead feed.
- Some bridges are fragile by construction: SoundcloudBridge scrapes
  a client_id out of SoundCloud's widget JS (breaks when SoundCloud
  changes it); TwitchBridge uses a hardcoded public client ID for
  Twitch's GraphQL API (revocable); MastodonBridge cannot read
  instances with Authorized Fetch enabled unless the instance
  operator configures signing. These are upstream limits, not app
  bugs — if a bridge breaks, the feed just errors until the bridge
  is fixed upstream.
- **No FurAffinity / Derpibooru / e621 bridge exists** (searched —
  nothing relevant). Those sources are already covered in-app by
  their own modes/adapters, not through Feeds.
- `format=Json` works too (JSON Feed) — same paste-as-a-feed flow.

## Wiki search (H3)

Searches articles on MediaWiki wikis with a public `api.php`, one
anonymous GET, no key:

`GET {apiUrl}?action=query&generator=search&gsrsearch={query}&gsrlimit=10&prop=extracts|info&exintro&explaintext&exchars=300&inprop=url&format=json`

The generator form returns the plain-text extract (summary) and the
canonical URL in the same call. Results show title, summary and wiki
name; tap opens the article in the browser. One failing wiki shows
its error as a card and never hides the others.

| Wiki | API | Summaries? |
|---|---|---|
| **WikiFur (English)** — `en.wikifur.com` | `w/api.php`, verified live 2026-12-04 | ✅ extracts work |
| **WikiFur (Español)** — `es.wikifur.com` | `w/api.php`, verified live 2026-12-04 (`list=search`; same farm as EN) | ✅ same endpoint shape |
| **MLP Wiki (Fandom)** — `mlp.fandom.com` | `api.php`, verified live 2026-12-04 | ❌ Fandom answers `prop=extracts` with "Unrecognized value for parameter" — TextExtracts is disabled there. Results show title + link only. |

### Wikis that did not make it

- **FurryRefuge**: not a wiki at all — a Minecraft server and a
  retro-ROM community (`git.furryrefuge.com`). No MediaWiki API to
  search. Not implemented.
- **FurryDatos**: no wiki by that name could be found (web search
  returns nothing relevant). Not implemented — if Okami has a URL
  for it, the client is generic over `apiUrl`/`articleUrl`, so
  adding it is one `WikiSite` entry.
- **Wikipedia / other general wikis**: out of scope — the search is
  for fandom wikis (furry/brony), not general reference.

## Reference repos (Okami's follow-up)

Three repos were studied as references for this mode. None of them
is a dependency — the parser is still the `xml` package plus
`dart:convert`, and the fetcher is still Dio.

### jpmonette/feed (JS generator for RSS 2.0 / Atom 1.0 / JSON Feed)

Used as the **format reference**: what fields a feed can carry, so
the parser knows what to expect. What was taken:

- JSON Feed 1.0 as a format to support — `version`, `title`,
  `home_page_url`, `feed_url`, `items[]` with `id`, `url`,
  `title`, `content_html` / `content_text`, `summary`,
  `date_published` / `date_modified`, `image`, and
  `attachments[]` with `url` + `mime_type` (+ `duration`). The
  parser implements all of these except `image` (thumbnails are
  parsed but not shown — see Limits).
- RSS 2.0 confirmations: `guid` as a link fallback, `enclosure`
  with `url` / `type` / `length` / `title` / `duration`,
  `author[]`, `category[]`, `content` (HTML). All already handled
  or safely ignorable.
- Atom confirmations: the same entry fields, plus `author`,
  `category`, `contributor`, `enclosure`.

Left out: the generator itself (the app only *reads* feeds, never
publishes them), and the feed-level options that only matter when
generating (`generator`, `hub`, `ttl`, `docs`, `stylesheet`,
`podcast` channel metadata, `feedLinks`). None of those change
what the parser does with an incoming feed.

### RSS-Bridge/rss-bridge (PHP feed generator)

Used as the **source-expansion reference**: the bridges are the
way the mode reaches sites with no feed of their own. What was
taken: the whole section above — YoutubeBridge (incl. the
`custom` context that also resolves `@handle`),
SoundcloudBridge, TwitchBridge, BandcampBridge, MastodonBridge,
and the documented caveats. The Atom output shape was read from
`AtomFormat.php` and verified live against the official instance,
and the parser's Atom enclosure-link handling exists because of
it.

Left out: setting up our own RSS-Bridge server (explicitly out of
scope this round — public instances only), and writing a bridge
for FurAffinity / Derpibooru / e621 (none exists upstream, and
those sources already have their own in-app modes).

### nmdias/FeedKit (Swift RSS / Atom / JSON parser)

Used as the **parsing reference**: how a universal feed parser
detects and models formats. What was taken:

- The universal-`Feed` idea: detect the format from the document
  itself instead of from the URL or the Content-Type — that is
  `parseFeed`'s dispatcher.
- RDF (RSS 1.0) support: FeedKit still parses it, so the parser
  does too (the earlier "RDF rejected" decision was reversed).
- JSON Feed support: FeedKit's `JSONFeed`/`JSONFeedItem` models
  (contentText/contentHtml, attachments, tags) line up with what
  `parseFeedJson` implements.
- The namespace list as a checklist: Atom, Dublin Core,
  Syndication, Content, Media RSS, iTunes, YouTube, Podcast.
  The parser already handled the ones that carry item data
  (Dublin Core dates, `content:encoded`, Media RSS, YouTube);
  the rest carry metadata the app does not use.

Left out: everything Swift-specific (the code was not ported,
only the structure); the feed-level metadata models (channel
image, language, ttl, iTunes channel fields, Podlove chapters,
Geo RSS, Comment API) — the app keeps only the feed title and
the items; and FeedKit's `FeedData`/`FeedImage`/`FeedAuthor`
rich models, which the list UI does not need.

## Search: tabs, not one list (H4)

Home is the aggregated feed items (same page as `/feeds`, without
the manage button). Search is two tabs, deliberately, because the
two searches work differently:

- **Feed items**: fetches the subscribed feeds once per query and
  filters locally (title, summary, feed name) with the same
  every-word-must-match rule as the creator search
  (`studioMatchesQuery`). A dead feed contributes nothing here —
  its error lives on the Feeds page.
- **Wikis**: remote search per selected wiki (All wikis, or one
  wiki via chips). Switching tabs with a query typed searches the
  new tab automatically.

## Useful Pages (I)

A local list in the drawer just above Settings and About, in **all**
modes (`/useful-pages`, group `_drawerSettingsGroup`). v1: add /
edit / delete, title + URL + category (**Furry / Brony / Other**),
category filter chips when more than one category is in use. The
list **starts empty — no seed entries**: Okami said it will be
configured later. Since 2026-12-04 it is a 2-column grid with the
site's favicon on each card and a description per page (see
PHILOMENA.md); tapping a page opens its URL in the browser.

## Tests

- `test/studio/data/feed_parser_test.dart` — RSS (Flayrah-shaped),
  Atom (YouTube-shaped), podcast kinds, JSON Feed, RDF, the
  `parseFeed` dispatcher, RSS-Bridge-shaped Atom (incl. Atom
  enclosure links), error cases, YouTube URL conversion, the seven
  categories.
- `test/studio/data/feed_client_test.dart` — fetch through a stubbed
  Dio, HTTP / empty / connection errors as readable messages, JSON
  Feed fetched through the client.
- `test/studio/data/wiki_test.dart` — parser on the WikiFur and
  Fandom fixture JSONs (shapes of the live responses verified
  2026-12-04), the wiki list, client search + error through a
  stubbed Dio.
- `test/studio/data/feed_repository_test.dart` — CRUD for both
  tables on an in-memory database (fresh-install `onCreate` runs
  the v21 SQL), unique-URL rule, category fallbacks.
- `test/studio/widget/feeds_widget_test.dart` — empty states of
  `FeedsPage` (with and without the manage button),
  `UsefulPagesPage`, and the `FeedsSearchPage` tabs; the
  grid/list toggle and the drawer category entries.
- `test/studio/widget/feed_reader_test.dart` — the in-app
  reader: sanitized HTML, YouTube embed, audio/video
  enclosures, fallback to the article URL.
- `test/app/data/navigation_feeds_test.dart` — the feeds
  drawer entries (7 categories + Wiki) and their routes.

Fixtures live in `test/studio/data/fixtures/feeds/` — including
`json-feed.json` (JSON Feed shaped on RSS-Bridge's Json output),
`rdf-feed.xml`, and `atom-rssbridge.xml` (Atom shaped on the live
RSS-Bridge YoutubeBridge output, verified 2026-12-04).

## What Okami must test

- Add the Flayrah feed (`https://www.flayrah.com/rss.xml`) and
  Dogpatch Press (`https://dogpatch.press/feed/`) and refresh —
  items, dates and summaries should read right.
- Add a YouTube channel: paste the channel page URL and confirm
  the app builds the feed URL; paste a `@handle` URL and confirm
  it resolves to the same feed.
- Add a podcast feed with audio enclosures; confirm audio items
  show the music icon and open the episode link.
- Add a feed through RSS-Bridge: on
  `https://rss-bridge.org/bridge01/` pick YoutubeBridge, context
  "By custom name", custom name `GoogleDevelopers`, format Atom,
  and paste the generated URL — confirm the 10 latest videos
  show up. Try the same with `format=Json` to confirm JSON Feed
  works.
- Wiki search: "wolf" on WikiFur EN (summaries), "Twilight
  Sparkle" on the MLP wiki (titles + links, no summaries — that
  is the Fandom limit, not a bug).
- Reader: open an article from the FurryRefuge feed — the
  subtitle must not contain raw CSS; images, video or audio in
  the article must play inside the app, not in the browser.
- Grid/list: switch the Feeds page to grid, confirm the cards
  show images (or kind icons), switch back, close and reopen
  the app — the choice must stick.
- Drawer in feeds mode: the 7 categories (News, Music, Videos,
  Projects, Games, Community, General) plus Wiki, each opening
  the right filtered view.
- Useful Pages: add / edit / delete a page, confirm it opens in
  the browser, and confirm the entry sits just above Settings in
  every mode.
- Kill the network (airplane mode) and refresh the feeds: each
  feed should show its own readable error, and the app should not
  crash. Real-device only — the VM's datacenter IP may be
  challenged by some hosts.

## Limits

- Manual refresh only: no background fetch, no notifications, no
  read/unread state, no offline cache of items.
- YouTube: 15 latest uploads per channel feed; `@handle` /
  `/user/` / `/c/` pages resolve in-app by reading the channel
  page.
- SoundCloud: paste-your-own-feed-URL only, or follow a username
  through RSS-Bridge's SoundcloudBridge (fragile client_id
  scraping — see the RSS-Bridge caveats).
- RSS-Bridge feeds depend on the public instance being up and on
  the bridges working upstream; a bridge that breaks shows its
  error as the feed's error card.
- Fandom wikis return no summaries (TextExtracts disabled).
- Wiki search is capped at 10 results per wiki per query.
- The reader needs a WebView: on desktop it uses the system
  webview window; if that cannot open, the article URL is the
  fallback.
