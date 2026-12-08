# Telegram Channels (Feeds, guest)

Telegram channels are a Feeds source, read as guest from the
public web preview `https://t.me/s/<channel>` — no account, no
bot token, no MTProto session, and no channel is preloaded:
the user adds every channel.

- A second dropdown in the Feeds app bar (Telegram icon, next
  to the feed source selector) lists the saved channels: tap
  one to filter the stream to it, delete one with its trash
  button, or add another with an optional NSFW checkbox
  (Telegram carries no rating signal, so the mark is the
  user's own label, stored on the subscription, schema v27,
  and shown on the card and in the reader).
- The add-feed dialog offers the same thing as the "Telegram
  channel" resolver card, and a pasted `t.me/<channel>` link
  in the manual URL form becomes its preview feed URL.
- Adding fetches the preview first: a private, restricted or
  nonexistent channel redirects away from `/s/`, and that is
  an exact "has no public preview" error — never a saved dead
  feed. HTTP 429 is an exact rate-limit error.
- Requests are human-paced: one preview at a time, starts at
  least a second apart, however many channels are subscribed.
  Manual refresh only, like every feed.
- Posts keep their text and media: text-only posts have no
  header image (never a placeholder), photo posts carry every
  photo (preview-sized 320px thumbnails — Telegram serves no
  full-size photo URL in the preview), video posts carry the
  direct MP4. Tapping a card opens the reader; tapping media
  inside the reader opens the media viewer.
- Limits: latest preview page only (no history walking, no
  search), grouped albums read as their photo wraps, and
  polls/documents/stickers show an honest "open it in
  Telegram" note instead of invented media.
