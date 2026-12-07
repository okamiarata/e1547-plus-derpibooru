# FurPic — Custom Host compatibility only

FurPic compatibility is **not a preset and not a
recommended source**. The app does not list it in the source
presets, Gallery recommendations or Feeds recommendations,
and it does not onboard or promote it. It only activates
when a user manually types `furpic.net` as a Custom Host;
adding it is that user's own decision and responsibility,
including checking the site's current terms. The add form
forces Guest (no account, no sign-in, no API key), the
identity status follows the guest-source rules, and stale
auth headers are stripped. The source shows the generic
globe icon; no FurPic asset is bundled.

Reads are guest JSON only, sequential and at human pace
(one request at a time, 36 pictures per page like the web
app). The app never posts, likes, comments, counts views,
uploads, edits or touches Drive/accounts, and links back
to the origin on every post.

## Reads

- empty search / home — drawings + photos, newest first
- `type:drawing` / `type:photo` / `type:all`
- `user:<name>` / `artist:<name>` / `uploader:<name>` —
  resolves the username/display name (or a raw author UUID)
  through the guest user lookup, then `authorId=`
- `character:<name>` / `fursuit:<name>` — same resolution
  to `characterId=` / `fursuitId=`; names match exactly
  (any of the published language names), never guessed
- `order:new|old|views|likes`
- `id:<snowflake>` — one picture
- plain words and `tag:` are a readable error: the picture
  list has no text or tag search (the server ignores those
  parameters), so the app says so instead of showing an
  unfiltered list

Pages are offset-based; the known total caps the last page
so the API's offset+limit overflow error is never
requested, and ids are deduped across the walk. A picture
id in the app is a stable hash of the site's snowflake
(the snowflake itself is too large for a post id); the
canonical `/pictures/<snowflake>` link is kept in sources.

## Rating

The site's terms forbid uploading adult (R18) material and
the JSON publishes no rating/adult flag, so every post is
`Rating.s` and `rating:q`/`rating:e` say so honestly.
Moderation there is reactive (report, then removal), so a
rule-breaking post could exist briefly with no signal the
app could filter on. That caveat is part of the decision
to add the host manually.

## Links and studio surfaces

`furpic.net/pictures/<snowflake>` resolves in-app on a
FurPic Custom Host identity and through the shared
publication-link resolver for References, manual works and
template image fields. Other FurPic paths (lists,
profiles, events, Drive) are not post links and do not
resolve. Published/manual URLs prefer the stored canonical
source; `uploaderSearchTag` is `user:<name>`. Character
tag sync from a picture link syncs its character/artist
tags. Subscribed-tag (New Submissions) searches return
nothing from this source: there is no tag search to run.

## Limits

Favorites, votes, comments, pools, forum, wiki, flags,
reports, upload and post editing are guarded with readable
errors; the guest source is read-only. User lists do not
exist (search pictures by `user:` instead). A 403, 404 or
429 becomes a readable error instead of a generic load
failure.

Phone verification is still needed: guest JSON answered
plain requests from the development VM, but the phone
network, the app's HTTP stack and Cloudflare behaviour on
the phone are unproven for this host.
