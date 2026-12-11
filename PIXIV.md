# Pixiv source

Pixiv (`pixiv.net`) is a gallery source in both modes: **guest**
for public works or **sign-in** through the website session.
The adapter is hand-written Dio code in
`lib/shared/data/pixiv.dart` and `lib/post/data/pixiv.dart`,
with branches in the shared post, user, account, identity and
studio clients.

Pixiv has no official public reader API for this use. The app
uses the website's own ajax JSON endpoints — the same responses
pixiv.net loads in a browser. It deliberately does **not** use
the unofficial app-API OAuth flow or the official Android app's
embedded/leaked client credentials. No borrowed `client_id` or
`client_secret` is shipped or sent.

Cloudflare challenges datacenter IPs on pixiv.net, so the real
ajax path cannot be proven from the development VM. Fixture and
fake-adapter tests pin the request and response shapes; a phone
on a normal connection is the live proof.

## Guest vs sign-in

- **Guest** reads public, all-ages works where Pixiv's ajax
  endpoints allow it: daily ranking, artwork search, author
  works, artwork detail/pages, user profiles and user search.
- **Sign-in** is the FurAffinity pattern: the user signs in for
  real in an in-app WebView (or the desktop capture window), and
  the app stores the website `PHPSESSID` cookie in the identity
  headers. The identity username is the numeric Pixiv user id
  from `pixiv.net/users/<id>`; the session cookie also embeds
  that id as `<userId>_<token>` and is preferred when present.
- R18/R18G works and bookmarks need sign-in. The heart adds or
  removes a public bookmark through the website ajax endpoints,
  using the page CSRF token (`api.token` in `#__NEXT_DATA__`,
  sent as `x-csrf-token`). `fav:<userId>` and Favorites list
  public bookmarks.
- Capture never auto-saves or auto-closes (phone batch A,
  2026-12-07): Pixiv mints `PHPSESSID` for guests too, and the
  old auto-save closed before confirmation settled, storing a
  session whose browser check was already expired. The check
  button stays opaque/disabled until the capture is complete —
  the page's `#__NEXT_DATA__` names the signed-in user
  (`userData.self.pixivId`), the captured `PHPSESSID` is that
  same user's `<userId>_<token>` value, and a `cf_clearance` was
  captured with it — then full color; only the tap saves, after
  re-verifying. Switching back to Guest clears the stored
  session.
- Availability is honest: a guest probe reads ranking ajax; a
  signed-in probe requires the home page to name the signed-in
  user. A username without a session, a dead session or a
  challenge drops the dot to amber and shows the drawer warning
  instead of pretending sign-in still works.

## Requests

| Surface | Website ajax request |
|---|---|
| Home / ranking | `GET /ranking.php?mode=daily&content=illust&format=json&p=<page>` |
| Search | `GET /ajax/search/artworks/<word>` with `word`, `order`, `mode`, `p`, `s_mode=s_tag`, `type=all` (`type=ugoira` for Video), `lang=en` |
| Video (ugoira) | Search with `type=ugoira`; empty query reads `GET /ranking.php?mode=daily&content=ugoira&format=json&p=<page>` |
| Hot R-18 (NSFW only) | `popular.php?mode=r18` resolves in-app; read as `GET /ranking.php?mode=daily_r18&content=illust&format=json&p=<page>`, signed-in only, hidden while NSFW is off |
| Author works | `GET /ajax/user/<id>/profile/top`, then `/ajax/user/<id>/profile/illusts` with repeated `ids[]`, 48 ids per page |
| Bookmarks | `GET /ajax/user/<id>/illusts/bookmarks` with `offset`, `limit=48`, `rest=show` |
| Detail | `GET /ajax/illust/<id>?lang=en` |
| Manga pages | `GET /ajax/illust/<id>/pages?lang=en` |
| User | `GET /ajax/user/<id>?full=1&lang=en` |
| User search | `GET /ajax/search/users/<word>` with `word`, `p`, `s_mode=s_usr`, `lang=en` |
| Bookmark | `POST /ajax/illusts/bookmarks/add` / `/delete` with Referer and `x-csrf-token` |

Ajax reads send `Referer: https://www.pixiv.net/`. A 403 HTML
bot-check page becomes a readable challenge error with sign-in
guidance; an ajax `error: true` body surfaces Pixiv's message.
The ranking response has no `error` field and is accepted as-is.

## Search translation

- Empty query or `order:rank`: daily ranking.
- `type:video` / `type:ugoira` (Gallery Video chip): ugoira
  only — Pixiv hides this behind advanced search. Author and
  bookmark lists keep only `illustType == 2` works.
- `pixiv:popular-r18`: the exclusive NSFW popular section,
  shown in the drawer as Hot R-18 only for Pixiv with NSFW on.
- `user:<id>`, `uploader:<id>` or `artist:<id>`: author works.
  Pixiv authors are numeric; a non-numeric artist name falls
  back to a word search.
- `fav:<id>`: that user's public bookmarks.
- `id:<n>`: one artwork.
- `parent:<id>`: the artwork's later manga pages, in reading
  order.
- `rating:s` selects Pixiv `safe` mode; `rating:q` and
  `rating:e` select `r18` mode; `-rating:e` / `-rating:q`
  select `safe`.
- `order:score` / `order:favcount` select popular order;
  `order:id` selects oldest first; the default is newest first.
- Other terms join as search words. Underscores become spaces,
  `-term` stays an exclusion, `~` OR markers are dropped, and
  unknown metatags are dropped rather than searched raw.
- New Submissions (`byTags`) fetches each subscribed tag
  separately and merges newest-first with dedupe, capped at 40
  tags. Joining the tags into one Pixiv search would silently
  turn subscriptions into an AND search.

## Mapping to Post

| Post field | Origin |
|---|---|
| id | Illust id for page 0; synthetic `illustId * 1000 + page` for later manga pages |
| file/sample | Detail original/regular URL; list items derive the master1200 sample from the cropped thumbnail |
| preview | List thumbnail or detail small/thumb URL |
| description | Title plus description; detail HTML is stripped to plain text |
| tags | List tags, or detail tags plus English translations when present; spaces become underscores |
| author | Numeric `userId` and display `userName` |
| created | `createDate` / `updateDate` when present; ranking items have no date until detail loads |
| score/favCount | Detail like/bookmark counts; list items do not carry them |
| commentCount | Detail comment count; comments themselves are not implemented |
| source URL | Canonical `https://www.pixiv.net/artworks/<id>` |
| rating | `xRestrict`: 0 all-ages → Safe; 1 R18 and 2 R18G → Explicit. Pixiv has no questionable tier |

The model remains one Post, one image. A multi-page work's first
page is the illust itself; later pages are child posts addressed
by synthetic ids, so the relationships strip and `parent:<id>`
page through the manga in order. Canonical/share/manual URLs
decode a synthetic page id back to the artwork URL.

Ugoira works carry ext `ugoira`: Video chip, play badge in the
grid, poster frame in the detail, and the description says so.
There is no frame-zip animation player, so the detail never
pretends the poster is a playable video file.

User profiles keep the numeric id as `User.name`, because
uploads search by `user:<id>`; the display name rides in
`levelString`. Favorites search by `fav:<id>`.

## Images and Referer

Artwork and avatar files live on `i.pximg.net` (and related
`*.pximg.net` hosts), which reject hotlinks without
`Referer: https://www.pixiv.net/`. The shared
`mediaHttpHeaders` helper supplies that header, the shared image
cache interceptor applies it to cached downloads, and direct
`Image.network` surfaces pass it explicitly. That covers grids,
detail/viewer images, covers, References, manual works and task
downloads that go through the app cache.

## Links and studio reuse

`pixiv.net/artworks/<id>` and `pixiv.net/users/<id>` links,
including locale prefixes such as `/en/artworks/<id>`, resolve
in-app on the Pixiv source. The same parser backs References,
tag sync, manual works, Published Works, artist contacts and
New Submissions. A Pixiv contact method resolves only from a
positive numeric user id; an artist-page contact URL maps to the
`user:<id>` gallery search.

## Limits and guards

- **No upload**: Pixiv shows in "Upload to" disabled, with the
  reason — Pixiv has no official upload API for third-party
  apps, and the unofficial wrappers (azuline's pixiv-api)
  authenticate with the official app's borrowed client
  credential, which the app does not adopt. Posting stays on
  pixiv.net.
- **No pools, forum, wiki or tag system**: those surfaces say so
  instead of querying Pixiv. Wiki/Tags falls back to
  WikiFur/Wikipedia and labels it as such. Tag autocomplete is
  empty; artwork search is the tag surface.
- **No comments, votes, edit, report or flag actions**: detail
  hides or omits them, and the clients throw readable errors.
- **Bookmarks are public bookmarks only** (`restrict: 0`,
  `rest=show`). Private bookmarks are not read or written.
- **Ranking is the daily all-ages illust ranking**. R18 ranking
  is not requested.
- **List counts are sparse**: likes, bookmarks and comments
  arrive on detail, not in search/author/bookmark lists.
- **Session proof is phone-dependent**: capture, Cloudflare
  behavior, R18 visibility and bookmark writes need a real
  signed-in phone session to confirm end to end.
