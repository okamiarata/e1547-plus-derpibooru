# WildDream Art guest Gallery

WildDream Art is a guest-only, read-only Gallery source. The
site has no public API: reads are guest HTML pages, and it is
an all-ages (SFW) community — its terms reject R18 works, with
non-General rating labels only for edge content (slight blood /
horror / sex implication). Reads:

- `/Art/index/index?sort=newest` — newest works (empty search;
  verified live to list the newest artworks)
- `/Art/index/index?sort=newest&keyword=<q>` — keyword/tag
  search, sent verbatim (a tag click on the site is exactly
  this search; there is no separate tag URL)
- `/art/userpage/gallery/userpagename/<name>/sort/dateline` —
  `user:` / `uploader:` / `artist:` search
- `/Art/view/<id>` — artwork detail; `id:<id>` opens one
  directly

No account, no sign-in and no API key: the add form forces
Guest, the identity status is green, and stale auth headers
are stripped. Login on the site would only unlock comments,
favorites, watching and uploading, none of which this source
uses.

## Transport: www first, mirror fallback

`www.wilddream.net` is the canonical host (preset host and
every source link), but it answered HTTP 403 to the
development VM — an intermittent anti-bot wall. The
mirror/static host `static.zjuapa.com` served the identical
live site on every probe (2026-12-06/07) and is where the
site's own image URLs point. Reads therefore try www first
and fall back to the mirror on an HTTP error, a network
error, or a 200 wall/error page; the host that answered is
remembered for the run so a walled www is not retried first
on every page. Artwork media URLs are normalized to the
mirror host so images load even when www walls the loader.
If both hosts fail, the error names each host and its exact
failure (e.g. `www.wilddream.net: HTTP 403;
static.zjuapa.com: HTTP 403`) instead of a generic load
failure. The mirror's official status is unconfirmed, which
is why it is only a fallback and never the canonical link
host. Whether plain Dio reaches either host from a phone is
still a phone test.

## Media, rating, pagination

List thumbnails are
`/Public/uploads/artwork/<uid>/thumb/<id>.webp`; the detail
preview is the same path with `preview/` instead of `thumb/`.
The full-size URL pattern is unverified, so the preview
stands in as `file`/`sample` rather than guessing a URL that
may 404. No dimensions or file size are exposed in the
extracted pages, so posts carry placeholder 400x400
dimensions (real `width`/`height` attributes are used when
present) and size 0.

List posts are always General -> Safe (`s`). On the detail
page, a General rating label is `s` and any other label maps
to Questionable (`q`) until a real non-General example is
observed; `rating:q`/`rating:e` therefore cannot filter list
pages and say so. Favorites are the score surrogate
(`score = favCount`, detail only); there is no comment count
visible to guests. Publish times carry no timezone and are
treated as UTC+8.

Pagination is unverified: `?p=2` returned the identical first
page live, and no next-page link was observed. Reads are a
single honest page — page 2+ is empty instead of a duplicate
loop — until a phone test proves the real paging mechanism.

## Tags and the Chinese glossary

Detail tags live in the main image's alt text
(`<title> by <author>, <tag1>, <tag2>, ...`), not in the
page's Tag section; list items usually carry no tags until
the detail fetch fills them. Tags are mostly Chinese and
keyword search matches them verbatim, so queries are never
translated. A curated glossary for the top tags glosses post
tag chips in Spanish (`狼 · lobo`, `龙 · dragón`,
`猫 · gato`, ...) while the searchable chip value stays the
raw Chinese tag; series/character names stay untranslated.
Tag lists/previews/aliases are not available, and
autocomplete returns nothing.

## Links and studio surfaces

`wilddream.net/Art/view/<id>` (also `www.` and the mirror
host) resolves in-app on a WildDream identity, and through
the shared publication-link resolver for References, manual
works and template image fields. Published/manual URLs
round-trip through `parsePublishedPostUrl` /
`manualPublishedUrl` to the canonical www URL,
`uploaderSearchTag` is `user:<name>`, artist links
(`/user/<name>`, the gallery path) map to the profile and
the `user:` gallery search, and character tag sync from an
artwork link syncs its alt-text tags. Subscribed-tag (New
Submissions / Timeline follows) searches read each tag as a
verbatim keyword search, sequentially.

## Limits

Favorites, comments, votes, pools, forum, wiki, flags,
reports, upload and post editing need an account (or do not
exist in the app for this source) and are guarded with
readable errors; the drawer sections that stay visible
(Pools, Wiki / Tags, Forum) show their guarded empty states,
upload targets never include a WildDream identity, and the
Timeline reads followed tags through the keyword search
above. User lists do not exist (search works by `user:`
instead), and a user with no works cannot be confirmed from
their gallery. Requests are sequential guest reads; a 404,
403 or 429 on both hosts becomes the exact two-host error
above.

Phone verification is still needed: Dio reachability of www
vs the mirror from the phone, the real pagination mechanism,
the full-size image URL, a non-General rating example, and
whether list/detail raw HTML carries dimensions or counts
the text extraction dropped.
