# db.fursuit.me (Fursuit Database) guest Gallery

db.fursuit.me is a guest-only, read-only Gallery source. The
site is a classic PHP database of real fursuits (live since
2005, still active) with no public API: browse/search/detail
are HTML pages. Guests can read everything — browse, search,
suit pages, photos — so there is no account, no sign-in and
no API key: the add form forces Guest, the identity status
is green, and stale auth headers are stripped. Everything
is SFW, so every post is `Rating.s`.

Reads:

- `/?c=browse&browsemode=full&suitlist_sort=6&suitlist_sortdesc=1`
  — latest added first (empty search / home)
- plain words — `fursuit_name` contains search
- `species:<name>` — `fursuit_species[]` filter
- `maker:<name>` / `builder:<name>` / `artist:<name>` —
  `fursuit_builders[]` filter
- `owner:<nick>` / `user:<nick>` / `uploader:<nick>` —
  `fursuit_owners[]` filter
- `id:<id>` — one suit; `parent:<suitId>` — its extra photos
- `/?c=viewsuit&id=<n>` — suit detail

Pagination is offset arithmetic (`suitlist_start =
(page - 1) * suitlist_limit`, limit 32 by default, always
sent explicitly because search otherwise defaults to 15),
deduped by suit id across the walk. `filternophoto=y` keeps
photo-less suits out of the grid, and the parser also skips
any card without a real photo.

## Multi-photo: parent suit + child photos

A suit has ~4.5 photos (directional F/H/L/R/B slots plus
Other photos). The suit is one parent Post — the plain suit
id, main photo (the detail header / list-card photo, else
the head slot) — and every extra photo is a child Post with
a synthetic id `1000000 + suitId * 100 + photoIndex + 1`
(photo order F, H, L, R, B, then Other), so child ids can
never collide with real suit ids. The parent carries
`relationships.children`, each child carries `parentId`, the
detail strip opens the children as a swipeable gallery
(`parent:<id> order:id`), and `get()` of a child id resolves
the suit detail and returns that photo.

List cards carry no date, Views or photo count, so a list
post is a partial (epoch date): opening it fetches the
detail, which fills in Added (the database date; Created is
the suit's real-world date and is often empty or a
placeholder), Views as `score` (the site's only counter —
there are no votes or favorites), the description and the
children. A fetched detail is never overwritten by a later
list card.

## Media and tags

Thumbnails (`thumbs/suits/<id>/c_<name>_120.jpg`,
`t_<name>_70.jpg`, `c_<name>_50.jpg`) derive the full-size
original (`img/suits/<id>/<name>.jpg`) by dropping the
prefix and size suffix; names with spaces are URL-encoded
and the optional `?v=` cache-buster is dropped. There is no
intermediate sample tier: the grid uses the 120px preview,
the detail loads the original (recent suits can be several
MB). No dimensions or file size are published, so posts
carry 120x120 placeholder dimensions and size 0.

Tags are built from suit fields, normalized to underscores:
species (`red_panda`), builders as artist tags
(`dhc_donthugcacti`), and general tags (species, special
types like `3d_eyes`, `partial_fursuit`/`fullsuit`,
`performing`). The owner nick is the uploader. Gender is a
description line only, never a tag, and personal user data
the site publishes (birthdate, country/city, last login,
gender) is never read into posts, tags or user profiles —
only the nick. Character tag sync from a suit link syncs
the built tags. Subscribed-tag (New Submissions) searches
read each tag as a species filter.

## Links and studio surfaces

`db.fursuit.me/?c=viewsuit&id=<n>` (also `/index.php?...`)
resolves in-app on a Fursuit Database identity, and through
the shared publication-link resolver for References, manual
works and template image fields; `?c=viewuser&nick=<nick>`
resolves to the owner profile and to the `user:<nick>` suit
search. Published/manual URLs round-trip (a child id maps
back to its suit URL), and `uploaderSearchTag` is
`user:<nick>`.

## Limits

Favorites, votes, comments, pools, forum, wiki, flags,
reports, upload and post editing do not exist for this
guest source and are guarded with readable errors. Builders
and users have no dedicated sections (builder suits are a
`maker:` search, owner suits a `user:` search). There is no
bundled `assets/icon/favicons/db.fursuit.me.png` (no favicon
source in the repo, and none was invented), so the source
shows the generic globe icon; add the host to
`faviconHosts` together with a real icon file when one is
available.

Requests are sequential paged reads; a 404, 403 or 429
becomes a readable error instead of a generic load failure.
The site's `robots.txt` asks crawlers not to index search
and some browse filters (`use=reference`, `ai-train=no`):
the app reads at human pace with a link back to the origin
on every post, and does not train on the photos.
