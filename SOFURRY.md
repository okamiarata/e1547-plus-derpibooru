# SoFurry — official preset, guest + PAT/OAuth

SoFurry is an **official preset** (`https://sofurry.com`). Its AUP
contemplates API applications, the official API at
`https://api.sofurry.com` accepts a per-user Personal Access Token
(PAT), and OAuth discovery publishes an authorization-code flow
with PKCE. No credential is embedded in the app or repo: the OAuth
application id is a public identifier, there is no client secret
anywhere, and a PAT is always the user's own.

## Sign-in

- **Guest** (complete setup): author gallery, likes, folders and
  submission detail through the site's public JSON, including
  Writing submissions.
- **PAT** (functional sign-in): the user creates a token in
  SoFurry Settings → Personal Access Tokens
  (`https://www.sofurry.com/settings/pat-create`) and enters it
  with their handle. The app validates it against
  `GET https://api.sofurry.com/v1/user/me` (Bearer) and stores it
  in the identity headers map, stripped from ordinary HTTP
  headers like the Bluesky/DeviantArt sessions.
- **OAuth PKCE attempt**: authorize at
  `https://developer.sofurry.com/oauth/authorize`, redirect
  `fluffyhoof://oauth/sofurry`, S256 challenge, scopes
  `openid profile email` (`stafftools` is published by discovery
  but deliberately not requested). Discovery
  (`developer.sofurry.com/.well-known/openid-configuration`,
  checked 2026-12-07) lists token-endpoint auth methods
  `client_secret_basic` / `client_secret_post` only — no
  public-client `none` — so the code exchange sends no secret and
  may be refused. That refusal is reported honestly ("SoFurry
  OAuth asked for a client secret… sign in with a Personal Access
  Token instead"); OAuth only becomes real if SoFurry allows
  public PKCE clients. The secret is never embedded or asked for
  in chat.

Home is the global browse grid and plain words are global
text search, guest or signed in (the PAT/OAuth Bearer is sent
first when signed in, so home/search/detail see what the
account sees). Favourites are your likes, and the Pools page
lists your own folders (`GET /v1/folders`).

## Gallery reads (guest JSON)

| What | Request |
|---|---|
| Author gallery | `GET /api/profile?handle=<handle>&tab=gallery&page=<0-based>&per_page=24` |
| Likes | `GET /api/profile?handle=<handle>&tab=likes&page=…` |
| Folder | `GET /api/profile?handle=<handle>&tab=folder&folder_id=<id>&page=…` |
| Detail | `GET /s/<submission-id>.data` (Remix/devalue-packed, unpacked in-app; Bearer first when signed in) |
| Browse/search | site browse/search JSON routes tried in order: `/api/browse`, `/browse.data`, `/api/search`, `/search.data`, `/api/submissions` (`page` 0-based, `per_page=24`, text as `q`/`search`/`s-q`) |
| Profile | `GET /u/<handle>/gallery.data?_routes=profile` |

Search translation: empty query is the global home, plain
words are global text search, `user:`/`uploader:`/`artist:`
author gallery, `fav:`/`likes:` likes (`fav:me` = signed-in
user), `folder:<handle>/<folder-id>` one folder,
`id:<submission-id>` one submission, `rating:s|q|e` and
`type:writing` client-side filters.

## Honest limits

- **Browse/search routes**: the exact browse/search JSON
  route is not documented by SoFurry, so the app tries the
  site's candidate JSON routes in order and uses the first
  answering with a submission list (phone proof pending).
- **Adult**: hidden from guests by the site (404). A refused read
  is retried once with the PAT/OAuth Bearer, but whether that
  unlocks Adult is unverified and never promised. Rating maps
  Clean `0` → Safe, Mature `10` → Questionable, Adult `20` →
  Explicit.
- **Read-only in the app**: no like/vote/comment/upload wiring in
  this build (the official API does support upload; it is simply
  not wired here). Likes are readable (`fav:`), not writable.
- **Writing**: Short Story / Book submissions import as gallery
  posts — cover, title/body text found in the payload, tags,
  word count when present, canonical source link — including by
  pasted link in References/templates. There is no fanfic/story
  system yet.
- Multi-file submissions are a parent plus one child post per
  extra file. The download endpoint is never used to dodge
  `allowDownloads`, privacy or rating.
