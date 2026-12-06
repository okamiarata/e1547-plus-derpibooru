# Reddit guest Gallery

Reddit is a guest-only, read-only Gallery source. It reads public
JSON listings from `old.reddit.com`:

- `/r/<subreddit>/<hot|new|top|rising|controversial>.json`
- `/r/<subreddit>/search.json?q=...&restrict_sr=1`
- `/comments/<base36-id>.json?limit=1`
- `/user/<username>/submitted.json`
- `/user/<username>/about.json`
- `/users/search.json`

The add/edit form stores the home subreddit as per-identity config
(`X-Reddit-Subreddit`, stripped before HTTP requests). The default
is `r/furry`. Search syntax:

- empty: configured subreddit, hot
- `r/<name>` or `subreddit:<name>`: another subreddit
- plain words: search inside the selected subreddit
- `order:hot|new|top|rising|controversial`
- `top:hour|day|week|month|year|all`
- `user:<name>` / `uploader:<name>`: submitted posts
- `id:<base36>`: one post
- `parent:<base36>`: gallery child images
- `rating:s` / `rating:e`: filter by Reddit's `over_18` flag

Pagination uses Reddit's `after` cursor and dedupes post ids across
pages. Requests are serialized with at least one second between
starts. HTTP 403 and HTML bot-wall answers become a readable
blocked error; HTTP 429 honors a short `Retry-After` once and then
surfaces a rate-limit error.

## Media and rating

`over_18: true` maps to explicit (`e`); otherwise safe (`s`).
Reddit has no questionable tier in this adapter.

Only clean media URLs are used:

- direct `i.redd.it` image/GIF/video URLs
- `preview.images[].source` and clean `resolutions`
- gallery `media_metadata[].s` and clean `p` previews
- hosted-video `fallback_url` MP4, with the clean preview poster

The blurred `preview.images[].variants.obfuscated`,
`variants.nsfw`, and gallery `media_metadata[].o` entries are never
used. Any URL carrying a `blur` query parameter is rejected.

Multi-image galleries use one Post per image: page 0 is the
submission and later pages are synthetic children, so the detail
relationships strip pages through them. Self/link posts remain
readable text posts when they have no direct media.

## Limits

Guest JSON was verified on Okami's phone for SFW and NSFW
subreddits, but Reddit can block datacenter or other connections.
That is why availability can show amber even though the source is
configured correctly.

No OAuth credentials are shipped or invented. Votes, saves,
comments, pools, forum, wiki, upload, flags, and reports are not
available in the app for this guest source. OpenRSS Reddit is only
a possible future fallback; its feed was frozen and is not the
transport used here.
