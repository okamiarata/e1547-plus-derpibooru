# Tailspace — Custom Host compatibility only

Tailspace compatibility is **not a preset and not a
recommended source**. The app does not list it in the source
presets, Gallery recommendations or Feeds recommendations,
and it does not onboard or promote it. It only activates
when a user manually types `tailspace.com` as a Custom Host;
adding it is that user's own decision and responsibility,
including checking the site's current terms. Public reads
work as guest; the personal feed, Favorites and like/save
sync use the manually saved website session (saved only
when the user taps the checkmark), with cookies sent only
to tailspace.com. The source shows the generic globe icon;
no Tailspace asset is bundled.

Reads are HTML/JSON-LD and the routes' own `.data`
answers, sequential and at human pace. The site's `/api/`
paths (its robots.txt disallows them) are used only under
the Tailspace-only exception the user authorised
2026-12-10: the like/bookmark toggles below and the
personal feed's own pagination endpoint. The app never
posts, comments, uploads or edits, and links back to the
origin on every post.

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
- `tag:<numericId>` — the comics tag filter (tag ids come
  from detail tag links); posts filter by tag name instead
  (`browse-posts.data?tag=solo`, HAR 2026-12-10), so an
  unknown `tag:<name>` reads posts only rather than sending
  comics an unfiltered browse. `-tag:<numericId>` excludes
  by id on both surfaces; `-tag:<name>` excludes posts by
  name (`browse-posts.data?excludeTag=solo`, HAR 2026-12-10)
  and filters comics locally, never as an account blacklist
- `category:male|female|intersex|mix` — comic category
  filter (`c=Male` etc., HAR 2026-12-10); selecting more
  than one sums them by repeating `c=` in selection order,
  and a categorized search reads comics only
- `rating:q` — Safe-ish only (comics `sfwOnly=true`,
  posts `rating=safe`, HAR 2026-12-10);
  `rating:e` — Explicit only (posts `rating=explicit`;
  comics filtered client-side);
  `rating:s` is a readable error (see below)
- `order:updated|recent|trending|score|quality|your_score|most_pages|fewest_pages|random`
  — the site's verified sort slugs; Updated (comics) and
  Recent (posts) are the browse defaults and send no `sort`
  parameter (HAR 2026-12-10), Trending
  sends `sort=trending` on both comics and posts
  (`browse-posts.data?sort=trending`), Quality sends
  `sort=average-score (quality)`, comics Your score
  (`order:your_score`) sends `sort=your-score` on comics
  only, comics Most pages (`order:most_pages`) sends
  `sort=most-pages` on comics only, comics Fewest pages
  (`order:fewest_pages`) sends `sort=fewest-pages` on
  comics only, comics Random (`order:random`) sends
  `sort=random` on comics only, posts Most liked
  (`order:most_liked`) sends `sort=most-liked` on posts
  only, and surface-only sorts are not sent to the other
  browse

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
read as posts with synthetic ids offset from comic ids;
their links resolve in-app on a Tailspace identity.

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
`/c/<id>`. `uploaderSearchTag` is `user:<name>`. The public
profile link `/user/<name>` (HAR 2026-12-10, data from
`/user/<name>.data`) also resolves to the in-app user.
Character
tag sync from a comic link syncs the comic's tags.
Subscribed-tag (New Submissions) searches read each tag as
a text search, sequentially.

## Like, save, rate, Favorites, follows, blacklist

With the saved website session (HARs 2026-12-10):

- Post like/unlike toggles `POST /api/post-toggle-like.data`
  with form field `postId`; the answer carries
  `success` plus `data: {liked, likeCount}`. `success`
  stays true on unlike while `liked` goes false, so the
  app reads `liked`/`likeCount`, never `success` as the
  liked state.
- Comic save/unsave toggles `POST /api/toggle-bookmark.data`
  with form field `comicId`; the answer is success-only
  (`data: null`), with no bookmarked state or count. The
  comic parent's `favCount` is its stars total and is not
  nudged by saving/unsaving.
- Comic rate is `POST /api/update-your-stars.data` with
  `stars` + `comicId` (captured `stars=3`), also
  success-only. It is **not** mapped to the app's binary
  up/down vote: stars are a graded personal rating, the
  post `score` is the site's stars total, and no 5-star
  surface exists in the app, so rate is documented only
  and voting stays guarded for Tailspace.
- Favorites merges liked posts and saved comics. The
  liked hub (`/user/<name>/liked.data`) previews comics,
  pages, posts and following with counts; the sections
  read `/user/<name>/liked/comics.data` (comics with
  `totalCount`/`numberOfPages`/`page`) and
  `/user/<name>/liked/posts.data` (posts with
  `hasMorePosts`, `yourLike`, `likeCount`). The app reads
  the HTML sections and follows the landing page's own
  liked-posts link; liked pages are not merged in.
- Follows read `/user/<name>/liked/following.data`
  (followed creators with post/comic/follower counts).
  There is no follow-import surface in the app; the
  personal feed already covers followed creators, so this
  is documented only.
- Tag blacklist lives in account settings
  (`/me/account.data?section=tag-blacklisting`,
  `blacklistedTags`, null in the capture) and the tag
  picker reads `/api/tags.data` (550 tags). Neither is
  adopted: `/api/tags` is outside the authorised `/api/`
  exception, and the app never writes a real blacklist to
  the account. Filtering stays local/ephemeral in
  FluffyHoof (`excludeTag=` query exclusions and the
  app's own NSFW/AI blacklist settings).
- Other `/api/` calls in the HARs are site chrome and are
  not adopted: `session-sync`, `get-update-flags`,
  `get-notifications`, `reading-progress`,
  `creator-hovercard`, `search-post-tags`, `tags` and
  `set-theme` (the Show tags / Safe-ish switches write a
  `uiPref` there; the app keeps those choices local and
  sends `sfwOnly=true` only as an ephemeral query).

Surface split: home, browse comics/posts (orders,
ratings, categories, search, tags, finished, pagination),
comic/post detail, artist/user/collection and Favorites
are Gallery surfaces — their links resolve to Gallery
search/detail on the manually added Custom Host. Only
the personal feed (`/browse-feed`) is a Feeds surface,
subscribed as the virtual `tailspace://feed` with Cards
that open the exact post or the comic pool; pasting its
link in the custom-feed form converts to that
subscription, and pasting a Gallery link there answers
honestly instead of subscribing dead HTML. The public
`/rss/comics` route remains a manual feed URL only, never
recommended or seeded.

## Limits

Votes (binary), comments, forum, wiki, flags, reports,
upload and post editing are guarded with readable errors.
Artist lists do not exist (search comics by artist
instead). Requests are sequential paged reads; a 404, 403
or 429 becomes a readable error instead of a generic load
failure.

Phone verification is still needed for the like/save
toggles, Favorites merge and feed pagination on the
phone network and the app's HTTP stack, as are artist
pagination and very long comics.
