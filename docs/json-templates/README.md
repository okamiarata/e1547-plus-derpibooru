# JSON source templates

Generic placeholder JSON for adding your own site to FluffyHoofs
(How to use? > JSON templates, Settings > Dev Tools).

Download the file for your section, replace the placeholder
text with your own items, publish it on your site over https
(same host as your pages), then declare it in Dev Tools:

- `artworks.json` — Gallery (detail `artwork_detail.html?id=<id>`,
  listing `artwork.html?q=` / `artwork.html?filter=`).
  `artist` is optional per item: a multi-artist site puts
  it on each item (string, list, or an object
  `{"name": ..., "avatar": ...}` with the artist profile
  image; a sibling `artistAvatar` field also works;
  `author`/`creator`/`uploader` also read), a personal
  page omits it and declares one artist and their profile
  image for the whole gallery in Dev Tools. On a
  multi-artist site, declare which artist is you in Dev
  Tools (or one root line `"ownerArtist": "Your Name"`
  when the JSON root is an object holding the items):
  Profile then detects only that artist's content.
  Extra images go in `images` (plain URLs or
  `{"src": ..., "alt": ..., "thumbnail": ...}` objects):
  they become the item's child posts and its pool.
- `journal.json` — Feed / journal (entries
  `journal_entry.html?id=<id>`)
- `stories.json` — Fanfics / stories
- `characters.json` — Characters
- `wiki.json` — Wiki / lore
- `products.json` — Shop / materials

Rules for every kind: public https JSON on your host, stable
detail links with `?id=`, listing `?q=` search / `?filter=` category / `?tag=` tag / `?artist=` artist
links, an NSFW signal per item (tag or field), and
`og:title` / `og:image` / `og:description` on detail pages.

Optional likes / sign-in (Gallery): a personal page with no
accounts declares nothing and stays guest read-only. To allow
likes your site needs users + a login page + a session cookie,
then declare in Dev Tools the login URL and a like endpoint
template with `{id}` (https, same host). Contract: POST like /
DELETE unlike (or POST an unlike endpoint), JSON body
`{"id": ..., "liked": true|false}`, idempotent, 401/403 when
signed out, optional JSON reply `{"liked": ..., "likes": n}`.
If you need CSRF, serve a same-host URL returning
`{"csrfToken": "..."}`; the app sends it as `X-CSRF-Token`.
Personalize the gallery JSON for the signed-in session with
per-item `liked` / `likes` (guest JSON omits `liked`).
