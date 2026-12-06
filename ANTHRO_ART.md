# anthro.art guest Gallery

anthro.art is a guest-only, read-only Gallery source. The site has
no public API: list data is embedded JSON in the HTML
(`let postsData = '{...}'`, plus a site-wide top-tags `tagsData`
blob), detail pages embed `createPostViewer({...})` JSON plus
server-rendered `.p-info` HTML, and pagination is the 0-based
`pageno=` parameter (app page 1 sends no `pageno`, page 2 sends
`pageno=1`). Reads:

- `/posts/` — newest first (empty search)
- `/posts/?tags=<tag>` — tag search, sent verbatim like the site's
  own search box (multi-tag behaviour is unverified)
- `/<username>/gallery/` — `user:` / `uploader:` / `artist:` search
- `/p/<id>/` — post detail; `id:<id>` search opens one directly

No account, no sign-in and no API key: the add form forces Guest,
the identity status is green, and stale auth headers are stripped.
Guests only receive Everyone+Teen posts — Adult/Explicit tiers are
excluded server-side — so this is effectively an SFW source until
a logged-in adapter exists (out of scope).

## Media and rating

List thumbnails (`thumbnails/<imageId>-<userId>-<hash>_325.<ext>`)
derive the full image by stripping `_325` and swapping
`thumbnails/` for `images/`; the non-CDN Spaces host is normalized
to the `.cdn.` host the site's own `cdnReplace()` uses. No
dimensions or file size are exposed, so posts carry placeholder
400x400 dimensions and size 0 (yerf precedent).

Rating is two-step. List items only carry `isNsfw` (0/1): flagged
is explicit (`e`), otherwise safe (`s`) — Teen collapses to Safe
in lists, but nothing 18+ is ever shown as Safe. The detail
page's `viewType` upgrades the cached list post: 1 Everyone ->
`s`, 2 Teen -> `q`, 3 Adult / 4 Explicit / 5 Explicit-G -> `e`.
`rating:s` / `rating:e` filter from `isNsfw`; `rating:q` cannot
filter list pages (Teen is detail-only) and says so.

The list payload has no artist, date or tags, so list posts have
no uploader name, an epoch date and the title in the description;
the detail merge fills in author, date, description and counts.

## Tags are honest

Per-post tags are searchable but are not exposed on the detail
page or in any embedded JSON. Posts therefore carry no tags, and
character tag sync from an anthro.art link fails with that
explanation instead of inventing tags from the title, author or
community. The only tag data parsed is the site-wide top-tags
`tagsData` blob; tag lists/previews/aliases are not available,
and autocomplete returns nothing.

## Links and studio surfaces

`anthro.art/p/<id>/` (also `www.`) resolves in-app on an
anthro.art identity, and through the shared publication-link
resolver for References, manual works and template image fields.
Published/manual URLs round-trip through `parsePublishedPostUrl`
/ `manualPublishedUrl`, `uploaderSearchTag` is `user:<name>`, and
artist-page links (`/<username>/`, `/<username>/gallery/`) map to
the `user:` gallery search.

## Limits

Favorites, reblogs, comments, votes, pools, forum, wiki, flags,
reports, upload and post editing need an account (or do not exist
in the app for this source) and are guarded with readable errors.
Comics are ordinary post series: comic pages surface as posts,
with no dedicated comic reader or Pools section. Multi-image
(`multiContent`) and video (`isVideo`/`videoUrl`) posts were not
observed live; a video URL is used when present, multi-image
shape is unverified. NSFW tiers 3-5 rest on the site's own
`viewTypeText` mapping, not a live guest sample, because guests
never receive them.

There is no bundled `assets/icon/favicons/anthro.art.png` (no
favicon source in the repo, and none was invented), so the source
shows the generic globe icon; add the host to `faviconHosts`
together with a real icon file when one is available.

Requests are sequential paged reads of robots-allowed pages; a
404, 403 or 429 becomes a readable error instead of a generic
load failure.
