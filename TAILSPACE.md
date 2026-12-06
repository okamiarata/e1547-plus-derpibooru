# Tailspace — Custom Host compatibility only

Tailspace compatibility is **not a preset and not a
recommended source**. The app does not list it in the source
presets, Gallery recommendations or Feeds recommendations,
and it does not onboard or promote it. It only activates
when a user manually types `tailspace.com` as a Custom Host;
adding it is that user's own decision and responsibility,
including checking the site's current terms. The add form
forces Guest (no account, no sign-in, no API key), the
identity status follows the guest-source rules, and stale
auth headers are stripped. The source shows the generic
globe icon; no Tailspace asset is bundled.

Reads are guest HTML/JSON-LD only, sequential and at human
pace. The app never calls the site's `/api/` paths (its
robots.txt disallows them), never posts, votes, favorites,
comments, uploads or edits, and links back to the origin on
every post.

## Reads

- empty search / home — `/browse` (latest updated first)
- plain words — text search (`search=`; underscores become
  spaces)
- `user:<name>` / `artist:<name>` / `uploader:<name>` —
  `/artist/<name>` comics (first page; artist pagination is
  unverified, so later pages are empty rather than guessed)
- `id:<id>` — one comic already seen this run; comic URLs
  carry the title, not the numeric id, so an unseen id
  cannot be rebuilt and says so instead of guessing
- `parent:<comicId>` — the comic's pages as child posts
- `tag:<numericId>` — the site's tag filter (tag ids come
  from detail tag links; a tag name cannot be resolved to an
  id without the disallowed API, so `tag:<name>` degrades to
  a text search)
- `rating:q` — Safe-ish only (`sfwOnly=true`);
  `rating:e` — Explicit only, filtered client-side;
  `rating:s` is a readable error (see below)
- `order:updated|trending|score|pages|random` — the site's
  verified sort slugs

Browse pages hold 60 comics, deduped by comic id across the
walk; ad cards (links to `pics.tailspace.com/pi/…`, not
`/c/…`) are skipped.

## Rating

Tailspace has two tiers: **Safe-ish** maps to `Rating.q`
and **Explicit** maps to `Rating.e`; never `Rating.s` —
Safe-ish still allows nudity and suggestive
content. On browse cards only Safe-ish carries a badge, so
a card without one is Explicit. The public RSS feed
(`/rss/comics`) carries no per-item rating, so RSS items
are always `Rating.e`; the RSS parser exists only so a
feed/link a user adds manually resolves — no Tailspace feed
is recommended or seeded.

## Comics: parent + child pages

A comic is one parent Post (the plain numeric comic id,
cover `thumbnail-3x.jpg`, sample/preview `thumbnail-2x.webp`)
and every page is a child Post with a synthetic id
`100000000 + comicId * 1000 + pageIndex + 1` (room for 999
pages). The parent carries `relationships.children`, each
child carries `parentId`, the detail strip opens the pages
as a swipeable gallery (`parent:<id>`), and `get()` of a
child id resolves the comic detail and returns that page.
Page files are the full `<hash>.jpg`; sample/preview are
`<hash>-mini.jpg` (the full-size webp does not exist).

List cards carry no date, so a list post is a partial
(epoch date): opening it fetches `/c/<title>`, whose
JSON-LD and visible text fill in the author, category,
rating, stars total as `score` (the site has no public
favorites count), comment count, dates, description and
tags (keywords plus category), and the page children. A
fetched detail is never overwritten by a later list card.
No dimensions or file size are published, so posts carry
placeholder dimensions and size 0.

Creator posts (`/browse-posts`, `/artist/<name>/post/<id>`)
are not implemented: they are a possible v2, and their
links do not resolve in-app.

## Links and studio surfaces

`tailspace.com/c/<title>` resolves in-app on a Tailspace
Custom Host identity and through the shared
publication-link resolver for References, manual works and
template image fields (comic URLs carry no numeric id, so a
provisional id is registered for the run and resolves to
the canonical URL); `/artist/<name>` resolves to the artist
profile and the `user:<name>` comic search. Published and
manual URLs prefer the stored canonical source; a numeric
id alone cannot rebuild a title URL, so an unseen comic
falls back to the browse page rather than inventing
`/c/<id>`. `uploaderSearchTag` is `user:<name>`. Character
tag sync from a comic link syncs the comic's tags.
Subscribed-tag (New Submissions) searches read each tag as
a text search, sequentially.

## Limits

Favorites, votes, comments, pools, forum, wiki, flags,
reports, upload and post editing are guarded with readable
errors; the guest source is read-only. Artist lists do not
exist (search comics by artist instead). Requests are
sequential paged reads; a 404, 403 or 429 becomes a
readable error instead of a generic load failure.

Phone verification is still needed: guest browse/detail
answered plain requests from the development VM, but the
phone network and the app's HTTP stack are unproven for
this host, as are artist pagination and very long comics.
