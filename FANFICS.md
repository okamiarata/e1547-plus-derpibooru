# Fanfics — phase 1 (Fimfiction)

Feeds mode has a **Fanfics** section (`/feeds/fanfics`, third tab of
the feeds search) and Stories has an **Import fanfic** button. Both
import a Fimfiction story by URL or numeric ID into a local Story
(kind Fan Fic) with one chapter per remote chapter.

## How it works

- Metadata comes from the unauthenticated Fimfiction API v1
  (`GET https://www.fimfiction.net/api/story.php?story=<id>`):
  title, author, synopsis, rating, status, word count, cover and
  the chapter list (id, title, words, link). Verified live
  2026-12-07. An invalid id answers HTTP 200 with
  `{"error":"Invalid story id"}` — the body is checked.
- Import is preview-then-apply: fetch, review the Card, import.
- Schema v26 stores author/author URL, source, source URL,
  external id, rating and word count on the story, and the
  external id + source URL on each chapter. Re-importing the same
  URL refreshes the same story; **Update fanfic** on the story
  detail inserts only the chapters that are not imported yet.
- Mature imports as NSFW, so the hide-NSFW switch guards it.
- Tapping a chapter opens the chapter reader (previous/next,
  edit, source link) instead of the editor.

## Honest limits (phase 1)

- **No fanfic search**: Fimfiction has no proven search endpoint;
  its web search is HTML behind Cloudflare.
- **No chapter text in-app**: chapter/story HTML downloads answer
  403 "Just a moment..." (Cloudflare) to plain HTTP, verified live
  2026-12-07. Imported chapters carry honest metadata blocks plus
  the link to read the chapter on Fimfiction. No Cloudflare
  bypass is attempted. Phase 2 depends on a phone/WebView check.
- **No Furry Writers' Guild** (a guild blog, not a fiction host;
  it stays an RSS feed) and **no Wattpad** (its terms forbid
  scraping — needs an explicit decision first).
- The API v1 returns no tags/characters, so the cast starts empty.

Code: `lib/studio/data/fanfic.dart` (client, parser, import/update),
`lib/studio/widget/fanfics.dart` (tab, import form, chapter reader).
Tests: `test/studio/data/fanfic_test.dart`,
`test/studio/widget/fanfics_test.dart`.
