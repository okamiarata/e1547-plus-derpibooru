# FurryAPI (api.furry.ist) Random Image, inside Fursuit Database

FurryAPI is not a Gallery source: no catalogue, search,
pagination or per-photo metadata (no author, date, title,
tags or original-post link), so there is no preset and no
source of its own. It is one section of the Fursuit Database
source — the drawer entry **Random Image**, visible only in
viewer mode while the db.fursuit.me identity is active.

The page asks for one random 4K fursuit photo per request:

```
GET https://api.furry.ist/furry-img/?format=json&mode=large
-> {"url":"https://api.furry.ist/large/00001055.webp",
    "type":"large","filename":"00001055.webp"}
```

`mode` is always explicit, picked from the orientation at
fetch time (`large` horizontal in landscape, `box` vertical in
portrait, never the server-side `auto` guess). Refresh fetches
another photo; tapping the photo opens the shared Gallery
media viewer. The catalogue behind the endpoint is never
enumerated. Requests go through a plain Dio with no identity,
cookies or auth headers, so the active source's session is
never sent to this third-party API. Failures show the exact
HTTP status/body or parse problem, with a retry.

The photos are works their creators published on X and the
copyright stays with each creator; the API declares no licence
and has no photo-to-creator mapping, so every photo carries
the generic credit «Foto vía FurryAPI» with a visible link to
https://api.furry.ist/thank/ (the creators page).
