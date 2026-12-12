# WildDream Art Gallery

WildDream Art is a Gallery source with guest browsing and an
optional website session for favorites. The site has no public
API: reads are HTML pages, and it is an all-ages (SFW)
community — its terms reject R18 works, with non-General
rating labels only for edge content (slight blood / horror /
sex implication). Reads:

- `/Art/index/index?sort=newest&page=N` — newest works (empty
  search; verified live to list the newest artworks)
- `/Art/index/index?sort=<sort>&keyword=<q>&page=N` —
  keyword/tag search, sent verbatim (a tag click on the site
  is exactly this search; there is no separate tag URL).
  `order:rank` / `order:popular` map to `sort=popular_week`;
  `popular_month` / `popular_all` pass through by name
  (sorts and `page=N` verified in HAR captures 2026-12-11)
- `/art/userpage/gallery?userpagename=<name>&sort=dateline&page=N`
  — `user:` / `uploader:` / `artist:` search (`sort=favcount`
  for `order:rank`)
- `/art/userpage/fav?userpagename=<name>&page=N` —
  `fav:<name>` / `fav:me` favorites (the site's own paged
  form; canonical page `/art/userpage/fav/userpagename/<name>`)
- `/Art/view/<id>` — artwork detail; `id:<id>` opens one
  directly

Guest is a complete setup: no account and no API key are
needed to browse. Signing in adds a username plus a website
session captured in a WebView from the site's own login page
(`https://link.wilddream.net/wdlogin`), saved only when the
user taps the lit checkmark (opaque until the signed-in nav's
`/Art/login/logout` entry proves the login; never auto-save,
never auto-close). The session unlocks favorites: the heart
toggle (`GET /art/artwork/addfav/artworkid/<id>` /
`deletefav/artworkid/<id>`, answering the text `1`), the
detail's favorited state (the `favbutton_md`/`sm` button:
"Favorite" with an empty star vs "Favorited already",
`btn-success`, `onclick` unfav), and the own favorites list
marked favorited. Without a session but with a username, a
public favorites read is attempted and a failure says to
connect the session. Disconnecting (Edit account, or Guest +
Save) clears the stored cookies. A username without a session
shows the warning dot; guest and connected are green. Follow
(`addwatch`/`deletewatch`), comments and uploading exist on
the site but are not implemented in the app.

## Transport: www first, mirror fallback, session www-only

`www.wilddream.net` is the canonical host (preset host and
every source link), but it answered HTTP 403 to the
development VM — an intermittent anti-bot wall. The
mirror/static host `static.zjuapa.com` served the identical
live site on every probe (2026-12-06/07) and is where the
site's own image URLs point. Guest reads therefore try www
first and fall back to the mirror on an HTTP error, a network
error, or a 200 wall/error page; the host that answered is
remembered for the run so a walled www is not retried first
on every page. Artwork media URLs are normalized to the
mirror host so images load even when www walls the loader.
If both hosts fail, the error names each host and its exact
failure (e.g. `www.wilddream.net: HTTP 403;
static.zjuapa.com: HTTP 403`) instead of a generic load
failure. The mirror's official status is unconfirmed, which
is why it is only a fallback and never the canonical link
host.

The website session cookie only ever travels to
`www.wilddream.net`: signed-in reads try www first (the
mirror can only answer as guest, and its request explicitly
carries no cookie), the favorite toggle is www-only with no
fallback, and a Dio interceptor strips the cookie from every
other host (mirror, login subdomain, media, linked sites).

Phone 2026-12-11: www answered HTTP 403 to the bare Dio
reads (Favorites and the like toggle) while the mirror
served guest pages — the FurAffinity lesson. Reads now go
in the HAR browser-navigation shape (Accept, Accept-Language,
same-origin Referer, sec-fetch-*; the toggle in its ajax
shape from the artwork page), the agent is the captured
WebView agent or a browser agent (never the app agent), and
a walled signed www attempt retries once with the
transport/clearance cookies stripped, keeping only the
session. Whether that passes www from the phone is still a
phone test.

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
read in the app. Publish times carry no timezone and are
treated as UTC+8.

Pagination is the site's own `page=N` on the index, gallery
and favorites query forms (HAR 2026-12-11; the earlier `?p=2`
probe was simply the wrong parameter). `hasNextPage` is
honest: a pagination link beyond the current page (or a live
"Next page" link), or a full 48-work index page.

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
(`/user/<name>`, the gallery path) map to the profile and the
`user:` gallery search, and character tag sync from an
artwork link syncs its alt-text tags. Subscribed-tag (New
Submissions / Timeline follows) searches read each tag as a
verbatim keyword search, sequentially.

## Limits

Comments, votes, forum, wiki, flags, reports, upload
and post editing are not available in the app for this source
and are guarded with readable errors; the drawer sections
that stay visible (Wiki / Tags, Forum) show their
guarded empty states. Pools are the site's Collection
(Comic) folders (HAR 2026-12-11): the Pools page lists own
folders plus folders of artists on the Comic index
(typeid=8), and a folder opens as `user:<name> folder:<id>`. upload targets never include a
WildDream identity, and the Timeline reads followed tags
through the keyword search above. User lists do not exist
(search works by `user:` instead), and a user with no works
cannot be confirmed from their gallery. Requests are
sequential reads; a 404, 403 or 429 on both hosts becomes the
exact two-host error above. The session cookie's name is not
known in advance (HAR captures redact it), so the whole
captured jar is stored and any non-transport cookie counts
as a session locally — whether it is still alive is proven
only by the site (a dead session makes the favorite toggle
answer something other than `1`, which surfaces as a
reconnect hint).

Phone verification is still needed: Dio reachability of www
vs the mirror from the phone, the WebView login capture and
manual save, the heart toggle and favorites list with a real
session, the full-size image URL, a non-General rating
example, and whether list/detail raw HTML carries dimensions
or counts the text extraction dropped.
