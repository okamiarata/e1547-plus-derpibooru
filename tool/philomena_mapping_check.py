#!/usr/bin/env python3
"""Verify the Philomena (Derpibooru) adapter against the live API.

This script replicates EXACTLY the logic in the Dart adapter so the
mapping can be checked without Flutter installed:

- ``translate_e621_query_to_philomena`` mirrors
  ``translateE621QueryToPhilomena`` in ``lib/shared/data/philomena.dart``.
- ``philomena_post_from_json`` mirrors ``PhilomenaPost.fromJson`` in
  ``lib/post/data/philomena.dart``.
- ``philomena_tag_from_json`` mirrors ``PhilomenaTag.fromJson`` in
  ``lib/tag/data/json.dart``.
- ``philomena_tag_category_name`` / ``philomena_category_id`` mirror
  the tag-category helpers in ``lib/shared/data/philomena.dart``,
  and ``philomena_post_tags_by_category`` mirrors the tag grouping
  in ``PhilomenaPost.fromJson`` (``lib/post/data/philomena.dart``).
- ``philomena_sort_from_query`` / ``philomena_pool_tags`` mirror
  the sort and pool helpers in ``lib/shared/data/philomena.dart``.
- ``philomena_pool_from_tag`` / ``philomena_pool_page_pattern``
  mirror the Pools-page mapping in ``lib/pool/data/philomena.dart``
  and ``PoolClient._pagePhilomena``.
- ``philomena_tag_image_date`` mirrors ``philomenaTagImageDate``
  in ``lib/shared/data/philomena.dart`` (pool start/last-update
  dates come from the pool's images, since tags carry no dates).
- ``philomena_filter_id_for_host`` mirrors
  ``philomenaFilterIdForHost`` in ``lib/shared/data/philomena.dart``
  (the "Everything" filter id is per host: 56027 on Derpibooru,
  2 on Tantabus).
- ``philomena_tag_info_from_json`` /
  ``philomena_tag_display_description`` mirror
  ``PhilomenaTagInfo`` in ``lib/tag/data/philomena.dart``.
- ``philomena_forum_from_json`` / ``philomena_forum_topic_from_json``
  / ``philomena_forum_post_from_json`` mirror the forum models in
  ``lib/topic/data/philomena.dart``.
- ``philomena_markup_blocks`` / ``philomena_markup_inline`` /
  ``philomena_link_target`` mirror the forum post rendering in
  ``lib/topic/widget/philomena_markup.dart``.
- ``philomena_user_from_json`` mirrors ``PhilomenaUser.fromJson``
  in ``lib/user/data/json.dart``.
- ``philomena_comment_from_json`` mirrors
  ``PhilomenaComment.fromJson`` in ``lib/comment/data/json.dart``.
- ``twitter_search_query`` mirrors ``twitterSearchQuery`` in
  ``lib/shared/data/twitter.dart`` (Twitter/X read-only source:
  Nitter search + FxTwitter profiles/tweets/trends, see
  ``TWITTER.md``). Live FxTwitter checks run at the end; the Nitter
  live check asserts the VM-expected bot challenge (403), the same
  pattern as the FurAffinity ``/submit/`` check — search itself is
  only provable on a real device. Round 24 adds the Twitter lists
  in Pools (``twitterListsFromHtml`` in
  ``lib/post/data/twitter.dart``, ``searchTwitterLists`` /
  ``twitterListTimeline`` in ``lib/pool/data/client.dart``):
  static symbol checks plus live ``f=lists`` and ``/i/lists/{id}``
  checks against the default instance, and a live check that the
  per-user lists page is still "Unsupported feature" in Nitter.

Run from the repo root: ``python3 tool/philomena_mapping_check.py``.
Exit code is 0 only if every check passes. Network access to
derpibooru.org and tantabus.ai is required; nothing is uploaded
and no login is used.
"""

from __future__ import annotations

import json
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime

BASE = "https://derpibooru.org"
TANTABUS_BASE = "https://tantabus.ai"
HEADERS = {"User-Agent": "e1547-philomena-check/1.0"}

CHECKS = 0
FAILURES: list[str] = []


def check(name: str, ok: bool, detail: str = "") -> None:
    global CHECKS
    CHECKS += 1
    status = "ok  " if ok else "FAIL"
    print(f"[{status}] {name}" + (f" — {detail}" if detail else ""))
    if not ok:
        FAILURES.append(name)


# ---------------------------------------------------------------------------
# Query translation (mirrors lib/shared/data/philomena.dart)
# ---------------------------------------------------------------------------

_SCORE_RE = re.compile(r"^score:(>=|<=|>|<|=)?(-?\d+)$")


def _translate_token(token: str) -> str:
    prefix = ""
    body = token
    if body.startswith("-"):
        prefix = "-"
        body = body[1:]
    if not body:
        return token
    if body == "rating:s":
        return prefix + "safe"
    if body == "rating:q":
        return prefix + "questionable"
    if body == "rating:e":
        return prefix + "explicit"
    m = _SCORE_RE.match(body)
    if m:
        op, value = m.group(1) or "", m.group(2)
        translated = {
            ">=": f"score.gte:{value}",
            "<=": f"score.lte:{value}",
            ">": f"score.gt:{value}",
            "<": f"score.lt:{value}",
        }.get(op, f"score:{value}")
        return prefix + translated
    if body.startswith("order:") and body[len("order:"):] in PHILOMENA_SORT_ORDERS:
        return ""
    return token


def translate_e621_query_to_philomena(tags: str) -> str:
    tokens = [t for t in re.split(r"\s+", tags) if t]
    return ",".join(t for t in (_translate_token(t) for t in tokens) if t)


# e621 order: values -> Philomena sf/sd (mirrors philomenaSortOrders /
# philomenaSortFromQuery in lib/shared/data/philomena.dart).
PHILOMENA_SORT_ORDERS = {
    "id": ("created_at", "asc"),
    "id_desc": ("created_at", "desc"),
    "score": ("score", "desc"),
    "score_asc": ("score", "asc"),
    "favcount": ("faves", "desc"),
    "favcount_asc": ("faves", "asc"),
    "commentcount": ("comment_count", "desc"),
    "commentcount_asc": ("comment_count", "asc"),
}


def philomena_sort_from_query(tags: str) -> dict:
    sort = {}
    for token in re.split(r"\s+", tags):
        body = token[1:] if token.startswith("-") else token
        if body.startswith("order:"):
            order = PHILOMENA_SORT_ORDERS.get(body[len("order:"):])
            if order is not None:
                sort = {"sf": order[0], "sd": order[1]}
    return sort


def fur_affinity_search_params(tags: str) -> dict:
    """Python mirror of `furAffinitySearchParams` in
    lib/shared/data/furaffinity.dart: e621-style tag query ->
    FurAffinity `/search/` parameters. No live checks are possible
    for FurAffinity (Cloudflare blocks this machine), so the Dart
    fixture tests are the parser's ground truth and this mirror
    only pins the translation."""
    ratings = {"general", "mature", "adult"}
    order_by, order_direction = "date", "desc"
    author = None
    keywords = []
    for token in tags.split():
        prefix, body = "", token
        if body.startswith("-"):
            prefix, body = "-", body[1:]
        elif body.startswith("~"):
            body = body[1:]
        if not body:
            continue
        if body in ("rating:s", "rating:q", "rating:e"):
            rating = {"rating:s": "general", "rating:q": "mature",
                      "rating:e": "adult"}[body]
            if prefix == "-":
                ratings.discard(rating)
            else:
                ratings = {rating}
            continue
        if body.startswith("order:"):
            order = body[len("order:"):]
            if order == "id":
                order_by, order_direction = "date", "asc"
            elif order == "id_desc":
                order_by, order_direction = "date", "desc"
            elif order in ("score", "favcount"):
                order_by, order_direction = "popularity", "desc"
            elif order in ("score_asc", "favcount_asc"):
                order_by, order_direction = "popularity", "asc"
            continue
        if body.startswith("score:"):
            continue
        if body.startswith("uploader:"):
            author = body[len("uploader:"):]
            continue
        if ":" in body:
            continue
        keywords.append(("!" + body) if prefix == "-" else body)
    operators = []
    if author:
        operators.append(f"@lower {author}")
    if keywords:
        operators.append("@keywords " + " ".join(keywords))
    params = {
        "q": " ".join(operators),
        "order-by": order_by,
        "order-direction": order_direction,
        "range": "all",
        "mode": "extended",
    }
    for rating in sorted(ratings):
        params[f"rating-{rating}"] = "1"
    return params


def twitter_search_query(tags: str) -> tuple[str, str]:
    """Python mirror of `twitterSearchQuery` in
    lib/shared/data/twitter.dart: e621-style tag query -> Nitter
    search (`q`, `f`). No live checks are possible for Nitter
    search (every instance challenges this machine's datacenter
    IP), so the Dart fixture tests are the parser's ground truth
    and this mirror only pins the translation."""
    f = "tweets"
    terms: list[str] = []
    or_terms: list[str] = []
    for token in tags.split():
        body = token
        negated = False
        orred = False
        if body.startswith("-"):
            negated, body = True, body[1:]
        elif body.startswith("~"):
            orred, body = True, body[1:]
        if not body:
            continue
        if body.startswith("user:"):
            handle = body[len("user:"):]
            if handle:
                terms.append(("-" if negated else "") + f"from:{handle}")
            continue
        if body.startswith("order:"):
            if body[len("order:"):] in ("score", "favcount", "rank"):
                f = "top"
            continue
        if ":" in body:
            continue
        term = ("-" + body) if negated else body
        if orred:
            or_terms.append(term)
        else:
            terms.append(term)
    if or_terms:
        terms.append("(" + " OR ".join(or_terms) + ")")
    q = " ".join(terms)
    if len(q) > 500:
        raise ValueError(
            "That search is too long for Nitter (over 500 characters).",
        )
    return q, f


def philomena_pool_tags(tags) -> list:
    return [t for t in tags if t.startswith("comic:") or t.startswith("series:")]


def philomena_pool_page_pattern(name, namespace) -> str:
    # Mirrors the pattern() helper in PoolClient._pagePhilomena.
    if name is None or not name.strip():
        return f"{namespace}:*"
    return f"{namespace}:*{name.strip()}*"


def philomena_pool_from_tag(tag: dict) -> dict:
    # Mirrors PhilomenaPool.fromTag (lib/pool/data/philomena.dart).
    return {
        "id": tag["id"],
        "name": tag["name"],
        "post_count": tag.get("images") or 0,
        "post_ids": [],
        "description": "",
        "active": True,
    }


def philomena_gallery_from_json(data: dict) -> dict:
    # Mirrors PhilomenaGallery.fromJson (lib/pool/data/philomena.dart).
    # Tantabus runs an older Philomena and still answers user/user_id
    # where Derpibooru answers creator/creator_id.
    return {
        "id": data.get("id") or 0,
        "title": data.get("title") or "",
        "creator": data.get("creator") or data.get("user") or "",
        "creator_id": data.get("creator_id") or data.get("user_id") or 0,
        "description": data.get("description") or "",
        "thumbnail_id": data.get("thumbnail_id"),
    }


def philomena_comment_from_json(data: dict) -> dict:
    # Mirrors PhilomenaComment.fromJson (lib/comment/data/json.dart).
    # No score, votes or warnings exist on Philomena; anonymous
    # comments (user_id null) get creator id 0 and hidden ones
    # (body null) an empty body with hidden set.
    body = data.get("body")
    return {
        "id": data["id"],
        "postId": data["image_id"],
        "body": body if body is not None else "",
        "createdAt": data.get("created_at") or data["updated_at"],
        "updatedAt": data["updated_at"],
        "creatorId": data.get("user_id") or 0,
        "creatorName": data.get("author") or "Anonymous",
        "score": 0,
        "vote": None,
        "warning": None,
        "hidden": body is None,
        "avatarUrl": data.get("avatar"),
    }


def philomena_gallery_search_q(title=None, description=None,
                               creator=None, image_id=None) -> str:
    # Mirrors PoolClient.searchGalleries (lib/pool/data/client.dart):
    # the field names come from Philomena.Galleries.Query — title
    # takes a *...* wildcard, description is a plain phrase, the
    # creator field is `user:` (lowercase, exact) and the included
    # image is `image_ids:`. Clauses join with commas (AND).
    clauses = []
    if title and title.strip():
        clauses.append(f"title:*{title.strip()}*")
    if description and description.strip():
        clauses.append(f"description:{description.strip()}")
    if creator and creator.strip():
        clauses.append(f"user:{creator.strip().lower()}")
    if image_id is not None:
        clauses.append(f"image_ids:{image_id}")
    return ",".join(clauses) if clauses else "*"


def philomena_gallery_sort(galleries: list, order: str | None) -> list:
    # Mirrors the client-side sort in PoolClient.searchGalleries: the
    # API always answers creation date, newest first, so oldest first
    # reverses the page and the name orders sort by title.
    result = list(galleries)
    if order == "created_asc":
        return result[::-1]
    if order == "name_asc":
        result.sort(key=lambda g: (g.get("title") or "").lower())
    if order == "name_desc":
        result.sort(key=lambda g: (g.get("title") or "").lower(),
                    reverse=True)
    return result


def philomena_tag_dates_or(images: list, tags: list) -> dict:
    # Mirrors philomenaTagDatesOr (lib/shared/data/philomena.dart):
    # `||` mixes the tags in global creation order, so the first image
    # carrying a tag IS that tag's newest (or oldest) image. Image
    # tags come back in their original spaced form.
    wanted = set(tags)
    dates = {}
    for image in images:
        created = image.get("created_at")
        if not created:
            continue
        for tag in image.get("tags") or []:
            if tag in wanted and tag not in dates:
                dates[tag] = created
        if len(dates) == len(wanted):
            break
    return dates


def philomena_tag_image_date(images: list, newest: bool) -> str | None:
    # Mirrors philomenaTagImageDate (lib/shared/data/philomena.dart):
    # the per_page=1 search is already sorted by created_at in the
    # requested direction, so the first image's date is the pool's
    # newest (or oldest) image date. The `newest` flag only documents
    # which direction the caller asked for.
    if not images:
        return None
    return images[0].get("created_at")


PHILOMENA_FILTER_IDS = {"derpibooru.org": 56027, "tantabus.ai": 2}


def philomena_filter_id_for_host(host: str) -> int | None:
    # Mirrors philomenaFilterIdForHost (lib/shared/data/philomena.dart):
    # a full URL or bare hostname normalises to its host, and the
    # "Everything" filter id is looked up per host.
    name = host.strip().lower()
    parsed = urllib.parse.urlparse(name)
    if parsed.netloc:
        name = parsed.netloc
    else:
        name = name.split("/")[0]
    if name.startswith("www."):
        name = name[4:]
    return PHILOMENA_FILTER_IDS.get(name)


def philomena_tag_info_from_json(tag: dict, aliases=(), implied_tags=(),
                                implied_by_tags=(), aliased_tag=None,
                                associated_user_id=None,
                                associated_user_name=None) -> dict:
    # Mirrors PhilomenaTagInfo.fromJson (lib/tag/data/philomena.dart).
    # Aliases and implied tags arrive as slugs; the caller passes the
    # resolved names in.
    return {
        "id": tag["id"],
        "name": tag["name"],
        "slug": tag["slug"],
        "description": tag.get("description") or "",
        "short_description": tag.get("short_description") or "",
        "images": tag.get("images") or 0,
        "category": tag.get("category"),
        "namespace": tag.get("namespace"),
        "name_in_namespace": tag.get("name_in_namespace"),
        "aliased_tag": aliased_tag,
        "aliases": list(aliases),
        "implied_tags": list(implied_tags),
        "implied_by_tags": list(implied_by_tags),
        "associated_user_id": associated_user_id,
        "associated_user_name": associated_user_name,
    }


def philomena_tag_display_description(description: str) -> str:
    # Mirrors PhilomenaTagInfo.displayDescription: image references
    # (>>1234s embeds) are dropped, since the app cannot render them.
    import re as _re
    return _re.sub(r"\s+", " ",
                   _re.sub(r">>\d+s?", "", description)).strip()


def philomena_forum_from_json(data: dict) -> dict:
    # Mirrors PhilomenaForum.fromJson (lib/topic/data/philomena.dart).
    return {
        "short_name": data["short_name"],
        "name": data["name"],
        "description": data.get("description") or "",
        "topic_count": data.get("topic_count") or 0,
        "post_count": data.get("post_count") or 0,
    }


def philomena_forum_topic_from_json(forum: str, data: dict) -> dict:
    # Mirrors PhilomenaForumTopic.fromJson.
    return {
        "forum": forum,
        "slug": data["slug"],
        "title": data["title"],
        "author": data.get("author") or "",
        "post_count": data.get("post_count") or 0,
        "view_count": data.get("view_count") or 0,
        "sticky": bool(data.get("sticky")),
        "locked": bool(data.get("locked")),
        "last_replied_at": data.get("last_replied_to_at"),
    }


def philomena_forum_post_from_json(data: dict) -> dict:
    # Mirrors PhilomenaForumPost.fromJson; the id arrives as a string.
    raw_id = data["id"]
    post_id = raw_id if isinstance(raw_id, int) else int(raw_id)
    return {
        "id": post_id,
        "author": data.get("author") or "",
        "avatar_url": data.get("avatar"),
        "body": data.get("body") or "",
        "created_at": data["created_at"],
    }


# ---------------------------------------------------------------------------
# Forum post markup (mirrors lib/topic/widget/philomena_markup.dart)
# ---------------------------------------------------------------------------

MARKUP_EMBED_PATTERN = re.compile(r"^>>(\d+)([tsp])?$")
MARKUP_IMAGE_PATTERN = re.compile(r"^!\[([^\]]*)\]\(([^)\s]+)\)$")
MARKUP_INLINE_PATTERN = re.compile(
    r"!\[([^\]]*)\]\(([^)\s]+)\)"
    r"|\[([^\]]+)\]\(([^)\s]+)\)"
    r"|>>(\d+)([tsp])?"
    r"|\*\*([^*]+)\*\*"
    r"|\*([^*]+)\*"
    r"|\|\|([^|]+)\|\|"
    r"|`([^`]+)`"
    r"|~~~~([^~]+)~~~~"
    r"|(https?://\S+)"
)


def philomena_markup_absolute_url(url: str) -> str:
    if url.startswith("//"):
        return "https:" + url
    return url


def philomena_markup_inline(text: str) -> list:
    # Mirrors _PhilomenaMarkupState._parseInline: returns tokens as
    # dicts {"kind": ..., "text": ..., "href": ...}.
    tokens = []
    cursor = 0
    for m in MARKUP_INLINE_PATTERN.finditer(text):
        if m.start() > cursor:
            tokens.append({"kind": "text",
                           "text": text[cursor:m.start()]})
        cursor = m.end()
        if m.group(1) is not None:
            alt = m.group(1)
            tokens.append({"kind": "link",
                           "text": alt if alt else "image",
                           "href": philomena_markup_absolute_url(m.group(2))})
        elif m.group(3) is not None:
            tokens.append({"kind": "link", "text": m.group(3),
                           "href": m.group(4)})
        elif m.group(5) is not None:
            tokens.append({"kind": "link", "text": m.group(0),
                           "href": "/images/" + m.group(5)})
        elif m.group(7) is not None:
            tokens.append({"kind": "bold", "text": m.group(7)})
        elif m.group(8) is not None:
            tokens.append({"kind": "italic", "text": m.group(8)})
        elif m.group(9) is not None:
            tokens.append({"kind": "spoiler", "text": m.group(9)})
        elif m.group(10) is not None:
            tokens.append({"kind": "code", "text": m.group(10)})
        elif m.group(11) is not None:
            tokens.append({"kind": "strike", "text": m.group(11)})
        elif m.group(12) is not None:
            tokens.append({"kind": "link", "text": m.group(12),
                           "href": m.group(12)})
    if cursor < len(text):
        tokens.append({"kind": "text", "text": text[cursor:]})
    return tokens


def philomena_markup_blocks(body: str) -> list:
    # Mirrors _PhilomenaMarkupState._parseBlocks.
    lines = body.replace("\u00a0", " ").split("\n")
    blocks = []
    i = 0
    while i < len(lines):
        trimmed = lines[i].strip()
        if not trimmed:
            i += 1
            continue
        if trimmed == ">" or trimmed.startswith("> "):
            quote_lines = []
            while i < len(lines):
                quote = lines[i].strip()
                if quote == ">":
                    quote_lines.append("")
                    i += 1
                elif quote.startswith("> "):
                    quote_lines.append(quote[2:])
                    i += 1
                else:
                    break
            while quote_lines and quote_lines[-1] == "":
                quote_lines.pop()
            blocks.append({"type": "quote",
                           "tokens": philomena_markup_inline(
                               "\n".join(quote_lines))})
            continue
        embed = MARKUP_EMBED_PATTERN.match(trimmed)
        if embed is not None:
            blocks.append({"type": "embed", "id": int(embed.group(1))})
            i += 1
            continue
        image = MARKUP_IMAGE_PATTERN.match(trimmed)
        if image is not None:
            blocks.append({"type": "image", "alt": image.group(1),
                           "url": philomena_markup_absolute_url(
                               image.group(2))})
            i += 1
            continue
        paragraph_lines = []
        while i < len(lines):
            line = lines[i].strip()
            if not line:
                break
            if line == ">" or line.startswith("> "):
                break
            if MARKUP_EMBED_PATTERN.match(line):
                break
            if MARKUP_IMAGE_PATTERN.match(line):
                break
            paragraph_lines.append(line)
            i += 1
        blocks.append({"type": "paragraph",
                       "tokens": philomena_markup_inline(
                           " ".join(paragraph_lines))})
    return blocks


def philomena_link_target(href: str, host: str = "derpibooru.org") -> tuple:
    # Mirrors _PhilomenaMarkupState._openLink: returns
    # ("topic", forum, slug), ("image", id), ("profile", name) or
    # ("external", url).
    uri = urllib.parse.urlparse(href)
    is_local = href.startswith("/") or uri.hostname == host
    if is_local:
        m = re.search(r"/([^/]+)/([^/]+)/post/(\d+)", href)
        if m is not None:
            return ("topic", m.group(1), m.group(2))
        m = re.search(r"/images/(\d+)", href)
        if m is not None:
            return ("image", int(m.group(1)))
        m = re.search(r"/profiles/([^/?#]+)", href)
        if m is not None:
            return ("profile", urllib.parse.unquote(m.group(1)))
    return ("external", philomena_markup_absolute_url(href))


# ---------------------------------------------------------------------------
# Post parser (mirrors lib/post/data/philomena.dart)
# ---------------------------------------------------------------------------

VIDEO_EXTS = {"webm", "mp4", "mov"}


def _rating(tags: list[str]) -> str:
    if "explicit" in tags:
        return "e"
    if "questionable" in tags or "suggestive" in tags:
        return "q"
    return "s"


def philomena_post_from_json(data: dict) -> dict:
    # Deleted / hidden images come back sparse (no tags, no
    # representations); tolerate missing fields like the Dart parser.
    tags = data.get("tags") or []
    file = (data.get("representations") or {}).get("full")
    width = data.get("width") or 0
    height = data.get("height") or 0
    mime_type = data.get("mime_type") or ""
    ext = data.get("format") or (
        mime_type.split("/")[-1] if "/" in mime_type else "jpg"
    )
    is_video = mime_type.startswith("video/") or ext in VIDEO_EXTS
    source_urls = [
        s for s in (data.get("source_urls") or []) if isinstance(s, str)
    ]
    source_url = data.get("source_url") or ""
    return {
        "id": data["id"],
        "file": file,
        "sample": (data.get("representations") or {}).get("medium")
        or (data.get("representations") or {}).get("large"),
        "preview": (data.get("representations") or {}).get("thumb"),
        "width": width,
        "height": height,
        "ext": ext,
        "size": data.get("size") or data.get("orig_size") or 0,
        "variants": {f"{width}x{height}": file}
        if (is_video and file)
        else None,
        "tags": {"general": tags},
        "uploaderId": data.get("uploader_id") or 0,
        "uploaderName": data.get("uploader"),
        "createdAt": data.get("created_at") or data.get("updated_at")
        or "1970-01-01T00:00:00Z",
        "updatedAt": data.get("updated_at"),
        "score": data.get("score") or 0,
        "vote": None,
        "isDeleted": data.get("deletion_reason") is not None,
        "rating": _rating(tags),
        "favCount": data.get("faves") or 0,
        "isFavorited": False,
        "commentCount": data.get("comment_count") or 0,
        "description": data.get("description") or "",
        "sources": source_urls
        if source_urls
        else ([source_url] if source_url else []),
        "pools": [],
        "relationships": {
            "parentId": data.get("duplicate_of"),
            "hasChildren": False,
            "hasActiveChildren": False,
            "children": [],
        },
    }


# ---------------------------------------------------------------------------
# API-key auth + interactions (mirrors lib/shared/data/philomena.dart
# and PhilomenaPost.applyInteractions in lib/post/data/philomena.dart)
# ---------------------------------------------------------------------------


def philomena_api_key(headers: dict | None) -> str | None:
    key = (headers or {}).get("X-Philomena-Api-Key", "").strip()
    return key or None


def philomena_auth_query(headers: dict | None) -> dict:
    key = philomena_api_key(headers)
    return {"key": key} if key else {}


def parse_philomena_interactions(data) -> dict:
    """Mirrors parsePhilomenaInteractions: image id -> (faved, vote)."""
    if not isinstance(data, list):
        return {}
    result: dict[int, tuple[bool, int | None]] = {}
    for entry in data:
        if not isinstance(entry, dict):
            continue
        image_id = entry.get("image_id")
        if not isinstance(image_id, int):
            continue
        itype = entry.get("interaction_type")
        value = entry.get("value") or ""
        current = result.get(image_id, (False, None))
        if itype == "faved":
            result[image_id] = (True, current[1])
        elif itype == "voted":
            vote = {"up": 1, "down": -1}.get(value)
            result[image_id] = (current[0], vote)
    return result


def apply_interactions(posts: list[dict], interactions: dict) -> list[dict]:
    """Mirrors PhilomenaPost.applyInteractions."""
    if not interactions:
        return posts
    out = []
    for post in posts:
        interaction = interactions.get(post["id"])
        if interaction is None:
            out.append(post)
        else:
            updated = dict(post)
            updated["isFavorited"], updated["vote"] = interaction
            out.append(updated)
    return out


def philomena_tag_from_json(data: dict) -> dict:
    return {
        "id": data["id"],
        "name": data["name"],
        "count": data.get("images") or 0,
        "category": philomena_category_id(data.get("category")),
    }


# Mirror of philomenaCategoryId / philomenaTagCategoryName in
# lib/shared/data/philomena.dart: Philomena's own category strings
# (origin, oc, character, ...) -> e621 category ids, and tag names
# -> e621 category names by namespace.
def philomena_category_id(category) -> int:
    return {
        "origin": 1,  # artist
        "oc": 4,  # character
        "character": 4,
        "species": 5,
        "content-official": 3,  # copyright
        "content-fanmade": 3,  # copyright
        "error": 6,  # invalid
    }.get((category or "").strip().lower(), 0)


def philomena_tag_category_name(tag: str) -> str:
    colon = tag.find(":")
    if colon <= 0:
        return "general"
    namespace = tag[:colon].strip().lower()
    # Tantabus names its artists `creator:` (Derpibooru uses `artist:`).
    if namespace in ("artist", "creator", "colorist", "editor",
                     "photographer"):
        return "artist"
    if namespace == "oc":
        return "character"
    if namespace in ("series", "comic", "fanfic", "video", "art pack"):
        return "copyright"
    return "general"


def philomena_post_tags_by_category(tags) -> dict:
    grouped = {}
    for tag in tags:
        grouped.setdefault(philomena_tag_category_name(tag), []).append(tag)
    return grouped


def philomena_user_from_json(data: dict) -> dict:
    """Mirror of PhilomenaUser.fromJson in lib/user/data/json.dart:
    a profile's inner `user` object -> e1547 User fields."""
    return {
        "id": data["id"],
        "name": data["name"],
        "avatar_url": data.get("avatar_url"),
        "about": {"bio": data.get("description")},
        "stats": {
            "created_at": data.get("created_at"),
            "level": data.get("role"),
            "post_upload_count": data.get("uploads_count"),
            "forum_post_count": data.get("topics_count"),
            "comment_count": data.get("comments_count"),
        },
    }


def parse_character_publication_link(link: str) -> tuple | None:
    """Mirror of parseCharacterPublicationLink in
    lib/studio/data/tag_sync.dart: a publication link -> (host,
    kind, post id), or None when the link is not a supported
    publication."""
    from urllib.parse import urlparse

    uri = urlparse(link.strip())
    if not uri.hostname:
        return None
    host = uri.hostname.lower()
    if host.startswith("www."):
        host = host[4:]
    segments = [s for s in uri.path.split("/") if s]
    if len(segments) < 2:
        return None
    try:
        post_id = int(segments[1])
    except ValueError:
        return None
    if host in {"derpibooru.org", "furbooru.org", "ponybooru.org",
                "tantabus.ai"} and segments[0] == "images":
        return (host, "philomena", post_id)
    if host in {"e621.net", "e926.net", "blep.art"} \
            and segments[0] == "posts":
        return (host, "e621", post_id)
    if host == "furaffinity.net" and segments[0] == "view":
        return (host, "furaffinity", post_id)
    return None


def flatten_e621_post_tags(post: dict) -> list:
    """Mirror of flattenE621PostTags in lib/studio/data/tag_sync.dart:
    an e621-family post's `tags` category map -> bare tag names,
    de-duplicated in first-seen order."""
    tags = post.get("tags")
    if not isinstance(tags, dict):
        return []
    result = []
    seen = set()
    for value in tags.values():
        if isinstance(value, list):
            for tag in value:
                name = str(tag)
                if name and name not in seen:
                    seen.add(name)
                    result.append(name)
    return result


# ---------------------------------------------------------------------------
# Live API helpers
# ---------------------------------------------------------------------------


def get_json(path: str, params: dict, base: str = BASE) -> dict:
    # urllib consistently truncates Derpibooru's chunked responses
    # mid-body (IncompleteRead ~9.7 KB in); curl reads them fine.
    import subprocess

    url = base + path + "?" + urllib.parse.urlencode(params)
    out = subprocess.run(
        ["curl", "-s", "-w", "\n%{http_code}", "--max-time", "30",
         "-A", HEADERS["User-Agent"], url],
        capture_output=True, timeout=40, check=True,
    )
    body, _, code = out.stdout.decode("utf-8").rpartition("\n")
    status = int(code)
    if status >= 400:
        raise urllib.error.HTTPError(url, status, body, {}, None)
    return json.loads(body)


def http_status(method: str, path: str, base: str = BASE) -> int:
    """HTTP status of a request, via curl (urllib truncates the
    chunked error bodies Derpibooru returns for these)."""
    import subprocess

    out = subprocess.run(
        ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}",
         "-X", method, "--max-time", "30",
         "-A", HEADERS["User-Agent"], base + path],
        capture_output=True, timeout=40, check=True,
    )
    return int(out.stdout.decode("utf-8"))


def post_upload_status(base: str = BASE) -> int:
    """HTTP status of an upload POST with a bogus API key, via curl.

    No file is sent and nothing is uploaded: the request must fail
    at authentication (401) or at the bot wall (403). Any 404 would
    mean the upload route does not exist on that host.
    """
    import subprocess

    out = subprocess.run(
        ["curl", "-s", "-o", "/dev/null", "-w", "%{http_code}",
         "-X", "POST", "--max-time", "30",
         "-A", HEADERS["User-Agent"],
         "-F", "key=bogus-api-key-for-check",
         "-F", "image[tag_input]=safe, test",
         base + "/api/v1/json/images"],
        capture_output=True, timeout=40, check=True,
    )
    return int(out.stdout.decode("utf-8"))


def check_post(post: dict, label: str, expect_rating: str | None = None,
               expect_video: bool | None = None) -> None:
    for field in ("file", "sample", "preview"):
        check(f"{label}: {field} present",
              bool(post[field]), str(post[field])[:80])
    check(f"{label}: tags non-empty", bool(post["tags"]["general"]),
          f"{len(post['tags']['general'])} tags")
    check(f"{label}: size > 0", post["size"] > 0, str(post["size"]))
    try:
        datetime.fromisoformat(post["createdAt"].replace("Z", "+00:00"))
        created_ok = True
    except ValueError:
        created_ok = False
    check(f"{label}: createdAt parseable", created_ok, post["createdAt"])
    check(f"{label}: ext non-empty", bool(post["ext"]), post["ext"])
    if expect_rating is not None:
        check(f"{label}: rating == {expect_rating}",
              post["rating"] == expect_rating,
              f"got {post['rating']}, tags={post['tags']['general'][:6]}")
    if expect_video is True:
        check(f"{label}: variants set for video",
              post["variants"] is not None, str(post["variants"]))
    if expect_video is False:
        check(f"{label}: variants null for image",
              post["variants"] is None, str(post["variants"]))


def main() -> int:
    # --- query translation (offline, mirrors the Dart unit cases) ---
    cases = {
        "twilight_sparkle safe": "twilight_sparkle,safe",
        "rating:s": "safe",
        "rating:q": "questionable",
        "rating:e": "explicit",
        "-rating:s": "-safe",
        "score:>=20": "score.gte:20",
        "score:<=5": "score.lte:5",
        "score:>10": "score.gt:10",
        "score:<3": "score.lt:3",
        "score:42": "score:42",
        "score:>=20 rating:s": "score.gte:20,safe",
        "": "",
    }
    for raw, expected in cases.items():
        got = translate_e621_query_to_philomena(raw)
        check(f"translate {raw!r} -> {expected!r}", got == expected, got)

    # --- auth + interactions (offline, mirrors the Dart helpers) ---
    check("auth query with key",
          philomena_auth_query({"X-Philomena-Api-Key": "abc123"})
          == {"key": "abc123"})
    check("auth query without key is empty",
          philomena_auth_query({}) == {}
          and philomena_auth_query(None) == {})
    check("auth query trims/ignores blank key",
          philomena_api_key({"X-Philomena-Api-Key": "  "}) is None)
    sample_interactions = [
        {"image_id": 10, "user_id": 7, "interaction_type": "faved",
         "value": ""},
        {"image_id": 11, "user_id": 7, "interaction_type": "voted",
         "value": "up"},
        {"image_id": 12, "user_id": 7, "interaction_type": "voted",
         "value": "down"},
        {"image_id": 13, "user_id": 7, "interaction_type": "hidden",
         "value": ""},
        {"image_id": "bad", "interaction_type": "faved", "value": ""},
    ]
    parsed = parse_philomena_interactions(sample_interactions)
    check("parse interactions: faved/voted up/voted down",
          parsed.get(10) == (True, None)
          and parsed.get(11) == (False, 1)
          and parsed.get(12) == (False, -1),
          str(parsed))
    check("parse interactions: hidden + malformed ignored",
          13 not in parsed and "bad" not in parsed, str(parsed))
    check("parse interactions: non-list -> empty",
          parse_philomena_interactions(None) == {})
    posts = [
        {"id": 10, "isFavorited": False, "vote": None},
        {"id": 11, "isFavorited": False, "vote": None},
        {"id": 99, "isFavorited": False, "vote": None},
    ]
    applied = apply_interactions(posts, parsed)
    check("apply interactions: faved + vote set, others untouched",
          applied[0]["isFavorited"] is True and applied[0]["vote"] is None
          and applied[1]["vote"] == 1
          and applied[2]["isFavorited"] is False
          and applied[2]["vote"] is None, str(applied))
    check("apply interactions: empty map returns posts unchanged",
          apply_interactions(posts, {}) is posts)

    # --- API-key shape (offline, mirrors the login form validator in
    # lib/identity/widget/input.dart) ---
    # Derpibooru keys are 15 random bytes, Base64 URL-safe encoded
    # (Philomena `put_api_key`): exactly 20 chars of A-Za-z0-9_-.
    # e621 keys are 24 or 32 alphanumerics. The old single validator
    # rejected every real Derpibooru key, so the login form showed
    # "API key is a 24 or 32-character sequence" for a correct key.
    philomena_key_re = re.compile(r"^[A-Za-z0-9_-]{20}$")
    e621_key_re = re.compile(r"^[A-Za-z0-9]{24,32}$")
    derpibooru_key = "Ab3dEf6hIj9kLm2n_p-q"  # 20 chars, with - and _
    e621_key = "1ca1d165e973d7f8d35b7deb7a2ae54c"  # 32 hex chars
    check("Derpibooru key shape: 20 chars, URL-safe Base64",
          len(derpibooru_key) == 20
          and bool(philomena_key_re.match(derpibooru_key)),
          derpibooru_key)
    check("Derpibooru key fails the e621 validator (the reported bug)",
          not bool(e621_key_re.match(derpibooru_key)),
          "e621 validator wants 24-32 alphanumerics")
    check("e621 key fails the Philomena validator",
          not bool(philomena_key_re.match(e621_key)))
    check("Philomena validator rejects a 24-char key",
          not bool(philomena_key_re.match("-" * 24)))

    # --- website session helpers (offline, mirrors the Dart helpers
    # in lib/shared/data/philomena.dart) ---
    # The JSON API has no fave/vote endpoints (POST
    # /api/v1/json/images/:id/fave is a 404, verified live below),
    # so writes go to the website's HTML endpoints with a session
    # cookie + CSRF token. Session cookie names come from
    # Philomena's endpoint.ex / user_auth.ex.
    session_cookie_names = {"_philomena_key", "user_remember_me",
                            "user_totp_auth"}

    def parse_cookie_header(header):
        result = {}
        if not header:
            return result
        for pair in header.split(";"):
            if "=" not in pair:
                continue
            name, value = pair.split("=", 1)
            name, value = name.strip(), value.strip()
            if name:
                result[name] = value
        return result

    def _stored_cookie_header(headers):
        # Mirror of the Dart helper: the header is stored under
        # HttpHeaders.cookieHeader (lowercase `cookie`), and the
        # lookup is case-insensitive.
        if not headers:
            return None
        for key, value in headers.items():
            if key.lower() == "cookie":
                return value
        return None

    def has_philomena_web_session(headers):
        cookies = parse_cookie_header(_stored_cookie_header(headers))
        return any(n in cookies for n in session_cookie_names)

    def refresh_philomena_session_cookies(current, set_cookie_values):
        if not set_cookie_values:
            return None
        updated = {}
        for raw in set_cookie_values:
            if "=" not in raw:
                continue
            name, rest = raw.split("=", 1)
            name = name.strip()
            if name not in session_cookie_names:
                continue
            updated[name] = rest.split(";", 1)[0].strip()
        if not updated:
            return None
        cookies = parse_cookie_header(current)
        changed = False
        for name, value in updated.items():
            if cookies.get(name) != value:
                cookies[name] = value
                changed = True
        if not changed:
            return None
        return "; ".join(f"{k}={v}" for k, v in cookies.items())

    csrf_re = re.compile(r'<meta\s+name="csrf-token"\s+content="([^"]+)"')

    def parse_philomena_csrf_token(html):
        m = csrf_re.search(html)
        return m.group(1) if m else None

    check("session: cookie names are the Philomena ones",
          session_cookie_names
          == {"_philomena_key", "user_remember_me", "user_totp_auth"})
    check("session: parse Cookie header",
          parse_cookie_header("_philomena_key=abc; cf_clearance=x")
          == {"_philomena_key": "abc", "cf_clearance": "x"})
    check("session: parse ignores malformed pairs",
          parse_cookie_header("nonsense; a=b") == {"a": "b"})
    check("session: has session with remember-me cookie",
          has_philomena_web_session(
              {"Cookie": "user_remember_me=tok123"}))
    check("session: stored lowercase cookie header is seen (regression)",
          has_philomena_web_session(
              {"cookie": "_philomena_key=XCP.abc; other=1"})
          and has_philomena_web_session(
              {"COOKIE": "_philomena_key=XCP.abc"})
          and not has_philomena_web_session(
              {"cookie": "other=1"}))
    check("session: no session without session cookies",
          not has_philomena_web_session(
              {"Cookie": "cf_clearance=x; anubis=y"})
          and not has_philomena_web_session({}))
    check("session: refresh replaces rotated remember-me, keeps CF",
          refresh_philomena_session_cookies(
              "_philomena_key=old; cf_clearance=x",
              ["user_remember_me=newtok; Max-Age=31536000; Path=/; "
               "SameSite=Lax"])
          == "_philomena_key=old; cf_clearance=x; "
             "user_remember_me=newtok")
    check("session: refresh ignores non-session Set-Cookie",
          refresh_philomena_session_cookies(
              "_philomena_key=old", ["cf_clearance=x; Path=/"]) is None)
    check("session: refresh returns None when nothing changed",
          refresh_philomena_session_cookies(
              "_philomena_key=same",
              ["_philomena_key=same; Path=/"]) is None)
    check("session: refresh returns None with no Set-Cookie",
          refresh_philomena_session_cookies("_philomena_key=a", []) is None
          and refresh_philomena_session_cookies("_philomena_key=a", None)
          is None)
    layout_html = ('<html><head><meta name="csrf-token" '
                   'content="abc123TOKEN==" /></head></html>')
    check("session: CSRF token parsed from layout meta",
          parse_philomena_csrf_token(layout_html) == "abc123TOKEN==")
    check("session: CSRF token missing on challenge page",
          parse_philomena_csrf_token(
              "<html><title>Making sure you're not a bot!</title></html>")
          is None)

    # --- browser user agent (offline, mirrors the Dart helpers) ---
    # Anubis denies the app's agent on HTML pages outright, so the
    # capture WebView keeps its native browser agent and Dio uses
    # the same one (read back with navigator.userAgent when the
    # session is captured). Stored under its own header name, like
    # the API key, and never sent as a header.
    def philomena_browser_user_agent(headers):
        agent = ((headers or {}).get("X-Philomena-User-Agent") or "").strip()
        return agent or None

    check("session: browser UA read from its header",
          philomena_browser_user_agent(
              {"X-Philomena-User-Agent":
               "Mozilla/5.0 (Linux; Android 14) Chrome/139.0"})
          == "Mozilla/5.0 (Linux; Android 14) Chrome/139.0")
    check("session: no browser UA without capture",
          philomena_browser_user_agent({}) is None
          and philomena_browser_user_agent(
              {"X-Philomena-User-Agent": "  "}) is None)

    # --- session refresh: the API mints an anonymous session on
    # every search, so a response must never bootstrap a session
    # the app does not already hold (that loop rebuilt the whole
    # client on every search: home-grid flicker + framework errors
    # right after login). Only a stored session may be refreshed. ---
    def refresh_cookies(current, set_cookie_values):
        # Mirror of refreshPhilomenaSessionCookies, with the guard.
        session_names = {"_philomena_key", "user_remember_me",
                         "user_totp_auth"}

        def parse(header):
            out = {}
            if not header:
                return out
            for pair in header.split(";"):
                if "=" not in pair:
                    continue
                name, value = pair.split("=", 1)
                if name.strip():
                    out[name.strip()] = value.strip()
            return out

        if not set_cookie_values:
            return None
        current_cookies = parse(current)
        if not any(n in current_cookies for n in session_names):
            return None
        updated = {}
        for raw in set_cookie_values:
            if "=" not in raw:
                continue
            name, rest = raw.split("=", 1)
            name = name.strip()
            if name in session_names:
                updated[name] = rest.split(";")[0].strip()
        if not updated:
            return None
        cookies = dict(current_cookies)
        changed = False
        for name, value in updated.items():
            if cookies.get(name) != value:
                cookies[name] = value
                changed = True
        if not changed:
            return None
        return "; ".join(f"{k}={v}" for k, v in cookies.items())

    check("session: anonymous API mint is ignored (no stored session)",
          refresh_cookies(None, ["_philomena_key=XCP.abc; path=/;"])
          is None
          and refresh_cookies("", ["_philomena_key=XCP.abc; path=/;"])
          is None)
    check("session: stored session is refreshed on rotation",
          refresh_cookies("_philomena_key=old; other=1",
                          ["_philomena_key=new; path=/;"])
          == "_philomena_key=new; other=1")
    check("session: unchanged stored session is not rewritten",
          refresh_cookies("_philomena_key=same",
                          ["_philomena_key=same; path=/;"]) is None)

    # --- source checks: the Dart code must use the website endpoints,
    # never the (non-existent) JSON API fave/vote routes ---
    from pathlib import Path
    root = Path(__file__).resolve().parent.parent
    post_client = (root / "lib/post/data/client.dart").read_text()
    dio_src = (root / "lib/client/data/dio.dart").read_text()
    philomena_src = (root / "lib/shared/data/philomena.dart").read_text()
    session_src = (root / "lib/identity/widget/session.dart").read_text()
    identity_src = (root / "lib/identity/widget/identity.dart").read_text()
    cookie_src = (root / "lib/account/widget/cookie.dart").read_text()
    web_src = (root / "lib/post/data/philomena_web.dart").read_text()
    webview_src = (root / "lib/post/widget/philomena_webview.dart").read_text()
    app_src = (root / "lib/app/widget/app.dart").read_text()
    check("source: no JSON API fave route in PostClient",
          "/api/v1/json/images/$id/fave" not in post_client
          and "/api/v1/json/images/$id/vote" not in post_client)
    check("source: PostClient writes to /images/:id/:action",
          "PhilomenaWebExecutor.write" in post_client
          and "'/images/$id/$action'" in post_client)
    check("source: website write sends x-csrf-token + x-requested-with",
          "'x-csrf-token'" in web_src
          and "'x-requested-with': 'xmlhttprequest'" in web_src)
    check("source: PostClient guards writes with web-session check",
          "hasPhilomenaWebSession(identity.headers)" in post_client
          and "_throwIfPhilomenaNoWebSession" in post_client)
    check("source: website write does not follow redirects",
          "redirect: 'manual'" in web_src)
    check("source: Dio persists rotated Philomena session cookies",
          "refreshPhilomenaSessionCookies" in dio_src
          and "setCookieHeader" in dio_src
          and "onHeadersChanged" in dio_src)
    check("source: session cookie names in philomena.dart",
          all(n in philomena_src
              for n in ("_philomena_key", "user_remember_me",
                        "user_totp_auth")))
    check("source: session section opens /sessions/new in WebView",
          "/sessions/new" in session_src
          and "captureAllCookies: true" in session_src
          and "useDefaultUserAgent: true" in session_src)
    check("source: session section wired into IdentityPage",
          "PhilomenaWebSessionSection" in identity_src)
    check("source: CookieCapturePage supports capture-all mode",
          "captureAllCookies" in cookie_src
          and "initialUrl" in cookie_src
          and "useDefaultUserAgent" in cookie_src
          and "navigator.userAgent" in cookie_src
          and "runJavaScriptReturningResult" in cookie_src)
    check("source: Dio uses the captured browser UA on Philomena hosts",
          "philomenaBrowserUserAgent(identity.headers)" in dio_src
          and "philomenaBrowserUserAgentHeader" in dio_src
          and "philomenaBrowserUserAgentHeader" in philomena_src)
    check("source: Dio ignores session cookies on API responses",
          "'/api/v1/json'" in dio_src
          and "startsWith('/api/v1/json')" in dio_src)
    check("source: session refresh needs a stored session first",
          "philomenaSessionCookieNames.any(current.containsKey)"
          in philomena_src)
    check("source: session lookup is case-insensitive on the header",
          "_storedCookieHeader" in philomena_src
          and "headers?['Cookie']" not in philomena_src)
    check("source: PostClient writes go through the hidden WebView",
          "PhilomenaWebExecutor.write" in post_client
          and "_philomenaCsrfToken" not in post_client)
    check("source: hidden WebView executor uses fetch + JS channel",
          "PhilomenaWebResult" in web_src
          and "addJavaScriptChannel" in webview_src
          and "redirect: 'manual'" in web_src
          and "fetch(" in web_src)
    check("source: hidden WebView mounted at app root for Philomena",
          "PhilomenaWebViewHost" in app_src
          and "Offstage" in webview_src
          and "isPhilomenaHost" in webview_src)
    # --- desktop website helper: the same writes in a native
    # browser window (desktop_webview_window), not the embedded
    # widget, which has no Windows/Linux implementation ---
    desktop_src = (root / "lib/post/data/philomena_desktop.dart").read_text()
    desktop_capture = (
        root / "lib/identity/widget/desktop_session.dart"
    ).read_text()
    pubspec_src = (root / "pubspec.yaml").read_text()
    debian_control = (root / "linux/packaging/debian-control").read_text()
    rpm_spec = (root / "linux/packaging/e1547.spec").read_text()
    desktop_workflow = (
        root / ".github/workflows/philomena-desktop.yml"
    ).read_text()
    release_workflow = (
        root / ".github/workflows/philomena-release.yml"
    ).read_text()
    tag_widget = (root / "lib/tag/widget/philomena.dart").read_text()
    check("source: desktop WebView dep + gate",
          "desktop_webview_window:" in pubspec_src
          and "philomenaDesktopWebView" in philomena_src
          and "Platform.isWindows || Platform.isLinux" in philomena_src
          and "Platform.isWindows" in philomena_src
          and "Platform.isLinux" in philomena_src)
    check("source: desktop executor uses a hidden native window",
          "desktop_webview_window" in desktop_src
          and "WebviewWindow.create" in desktop_src
          and "openHidden: true" in desktop_src
          and "isWebviewAvailable" in desktop_src
          and "evaluateJavaScript" in desktop_src)
    check("source: desktop executor posts results through the bridge",
          "PhilomenaWebResult" in desktop_src
          and "window.desktopWebview.postMessage" in desktop_src
          and "addJavaScriptHandler" in desktop_src
          and "redirect: 'manual'" in desktop_src
          and "'x-csrf-token'" in desktop_src
          and "fetch(" in desktop_src)
    check("source: PostClient branches writes to the desktop executor",
          "PhilomenaDesktopWebExecutor.write" in post_client
          and "philomenaDesktopWebView" in post_client
          and "PhilomenaWebExecutor.write" in post_client)
    check("source: desktop session capture saves browser cookies",
          "getAllCookies" in desktop_capture
          and "savePhilomenaDesktopWebSession" in desktop_capture
          and "/sessions/new" in desktop_capture
          and "HttpHeaders.cookieHeader" in desktop_capture
          and "philomenaBrowserUserAgentHeader" in desktop_capture)
    check("source: session section + first add open the desktop "
          "capture on desktop",
          "PhilomenaDesktopSessionCapturePage" in session_src
          and "PhilomenaDesktopSessionCapturePage" in identity_src
          and "philomenaDesktopWebView" in session_src
          and "philomenaDesktopWebView" in identity_src)
    check("source: mobile hidden WebView not mounted on desktop",
          "philomenaDesktopWebView" in webview_src
          and "if (!philomenaWebViewSupported || philomenaDesktopWebView)"
          in webview_src)
    check("source: tag links read through the desktop executor "
          "on desktop",
          "PhilomenaDesktopWebExecutor.readTagPage" in tag_widget
          and "philomenaDesktopWebView" in tag_widget)
    check("source: desktop executor swallows the async-script "
          "evaluate error and waits for the bridge answer",
          "PlatformException" in desktop_src
          and "Unsupported result type" in desktop_src
          and "waiting for the bridge answer instead" in desktop_src
          and "pending.future.timeout" in desktop_src)
    check("source: Linux packaging pulls WebKitGTK for the desktop "
          "WebView",
          "libwebkit2gtk-4.1-0" in debian_control
          and "libwebkit2gtk-4.1.so.0" in rpm_spec
          and "libwebkit2gtk-4.1-dev" in desktop_workflow
          and "libwebkit2gtk-4.1-dev" in release_workflow
          and "libsoup-3.0-dev" in desktop_workflow
          and "libsoup-3.0-dev" in release_workflow)
    user_client = (root / "lib/user/data/client.dart").read_text()
    user_json = (root / "lib/user/data/json.dart").read_text()
    user_model = (root / "lib/user/data/user.dart").read_text()
    account_client = (root / "lib/account/data/client.dart").read_text()
    check("source: User model carries a direct avatar URL",
          "avatarUrl" in user_model
          and "String? get avatarUrl => null" in user_model)
    check("source: PhilomenaUser maps profile to User",
          "PhilomenaUser" in user_json
          and "avatar_url" in user_json
          and "uploads_count" in user_json)
    check("source: UserClient loads Philomena profiles by id",
          "/api/v1/json/profiles/$id" in user_client
          and "PhilomenaUser.fromJson" in user_client
          and "philomenaUserIdByName" in user_client)
    check("source: AccountClient pulls the Philomena avatar",
          "philomenaUserIdByName" in account_client
          and "avatar_url" in account_client
          and "traits.value.copyWith(avatar:" in account_client)
    identity_page = (root / "lib/identity/widget/identity.dart").read_text()
    session_src = (root / "lib/identity/widget/session.dart").read_text()
    check("source: website session offered right after adding "
          "a Philomena account",
          "philomenaWebSessionCapturePage" in session_src
          and "pushReplacement" in identity_page
          and "philomenaWebSessionCapturePage" in identity_page
          and "isPhilomenaHost(active.host)" in identity_page)
    post_philomena = (root / "lib/post/data/philomena.dart").read_text()
    tag_json = (root / "lib/tag/data/json.dart").read_text()
    shared_src = (root / "lib/shared/data/philomena.dart").read_text()
    check("source: post tags grouped by namespace category",
          "philomenaTagCategoryName" in shared_src
          and "tagsByCategory" in post_philomena
          and "philomenaTagCategoryName(tag)" in post_philomena)
    check("source: Philomena sample is the medium representation, "
          "not the full-res large",
          "post('representations', 'medium')" in post_philomena
          and "Derpibooru's `large` representation is the original" in post_philomena
          and "sample: sample," in post_philomena)
    # --- round 6: two-phase pools, pacing, 501 backoff, galleries,
    # web-session warning, sort chips ---
    pool_client = (root / "lib/pool/data/client.dart").read_text()
    pool_tile = (root / "lib/pool/widget/tile.dart").read_text()
    pools_widget = (root / "lib/pool/widget/pools.dart").read_text()
    drawer_src = (root / "lib/user/widget/drawer.dart").read_text()
    check("source: Dio paces Philomena searches (500 ms slot)",
          "philomenaSearchSlot" in dio_src
          and "startsWith('/api/v1/json/search')" in dio_src)
    check("source: search throttle + 501 backoff + OR dates live in "
          "philomena.dart",
          "philomenaSearchSlot" in shared_src
          and "philomenaRetryDelay" in shared_src
          and "philomenaTagDatesOr" in shared_src
          and "statusCode == 501" in shared_src)
    check("source: PostClient retries use the 501-aware delay",
          "philomenaRetryDelay(attempt, error)" in post_client)
    check("source: pools page dates in two phases (OR + background fill)",
          "philomenaTagDatesOr" in pool_client
          and "_fillPhilomenaPoolDates" in pool_client
          and "philomenaPoolDatesVersion" in pool_client)
    check("source: pool covers use the small thumbnail",
          "PostImageSize.preview" in pool_tile)
    check("source: galleries search + tile + Pools page tab",
          "searchGalleries" in pool_client
          and "PhilomenaGallery" in pool_client
          and "GalleryTile" in pool_tile
          and "GalleryGrid" in pools_widget)
    check("source: web-session warning under the profile in the drawer",
          "PhilomenaWebSessionWarning" in session_src
          and "PhilomenaWebSessionWarning" in drawer_src)
    check("source: Pools page shows the sort order as visible chips",
          "PoolsPageHeader" in pools_widget
          and "ChoiceChip" in pools_widget
          and "SegmentedButton" in pools_widget)
    # --- round 7: Galleries search sheet mirrors Derpibooru's form ---
    pool_params = (root / "lib/pool/data/params.dart").read_text()
    pool_query = (root / "lib/pool/data/query.dart").read_text()
    pool_query_widget = (root / "lib/pool/widget/query.dart").read_text()
    pool_input = (root / "lib/pool/widget/input.dart").read_text()
    pool_philomena = (root / "lib/pool/data/philomena.dart").read_text()
    check("source: GalleryParams + GalleryOrder + controller in params.dart",
          "class GalleryParams" in pool_params
          and "enum GalleryOrder" in pool_params
          and "class GalleryParamsController" in pool_params
          and "gallery[title]" in pool_params
          and "gallery[image_id]" in pool_params)
    check("source: gallery search builds the website's q clauses",
          "description:${description.trim()}" in pool_client
          and "'user:${creator.trim().toLowerCase()}'" in pool_client
          and "'image_ids:$imageId'" in pool_client
          and "title:*${title.trim()}*" in pool_client)
    check("source: gallery sort is client-side (API hardcodes created desc)",
          "GalleryOrder.createdAsc" in pool_client
          and "result.reversed.toList()" in pool_client
          and "GalleryOrder.nameAsc" in pool_client)
    check("source: galleries page query takes the gallery params",
          "useGalleriesPage({GalleryParams? params})" in pool_query
          and "params?.toQuery()" in pool_query)
    # Regression (2026-12-02): the query key held the GalleryParams
    # object itself, and cached_query stringifies keys with
    # jsonEncode — a plain class with no toJson throws synchronously
    # in build and blanked the whole Galleries page. The key must
    # carry the sorted query map instead.
    check("source: galleries query key is JSON-encodable (no raw params)",
          "params ?? const GalleryParams()" not in pool_query)
    check("source: galleries query builder watches the gallery params",
          "GalleryParamsController" in pool_query_widget
          and "useGalleriesPage(params: controller.value)"
          in pool_query_widget)
    check("source: Galleries tab has its own search sheet (site fields)",
          "class GalleriesPageFab" in pool_input
          and "GalleryParamsController" in pool_input
          and "NumberFilterTag" in pool_input
          and "'Include image'" in pool_input
          and "'Creation date, oldest first'" in pool_input
          and "'Name (A–Z)'" in pool_input)
    check("source: Galleries tab uses the gallery sheet, Pools keeps its own",
          "GalleriesPageFab()" in pools_widget
          and "PoolsPageFab()" in pools_widget
          and "GalleryParamsController()" in pools_widget)
    check("source: gallery creator falls back to user/user_id (old Philomena)",
          "data['user'] as String?" in pool_philomena
          and "data['user_id'] as int?" in pool_philomena)
    check("python mirror: gallery q builder matches the Dart clauses",
          philomena_gallery_search_q(title="luna")
          == "title:*luna*"
          and philomena_gallery_search_q(description="moon butt")
          == "description:moon butt"
          and philomena_gallery_search_q(creator="The_K_Man")
          == "user:the_k_man"
          and philomena_gallery_search_q(image_id=435) == "image_ids:435"
          and philomena_gallery_search_q() == "*"
          and philomena_gallery_search_q(title="luna", creator="The_K_Man")
          == "title:*luna*,user:the_k_man")
    check("python mirror: gallery client-side sort matches the Dart sort",
          [g["title"] for g in philomena_gallery_sort(
              [{"title": "B"}, {"title": "a"}, {"title": "C"}], "name_asc")]
          == ["a", "B", "C"]
          and [g["title"] for g in philomena_gallery_sort(
              [{"title": "B"}, {"title": "a"}, {"title": "C"}], "name_desc")]
          == ["C", "B", "a"]
          and [g["title"] for g in philomena_gallery_sort(
              [{"title": "B"}, {"title": "a"}], "created_asc")]
          == ["a", "B"]
          and [g["title"] for g in philomena_gallery_sort(
              [{"title": "B"}, {"title": "a"}], None)]
          == ["B", "a"])

    # --- round 8: source switcher, status dots, pins, presets ---
    def identity_status(username, host, headers):
        # Mirror of identityStatus() in lib/identity/data/status.dart:
        # local state only, no network calls. A guest is yellow
        # (Okami's call, 2026-12-02).
        name = urllib.parse.urlparse(host).netloc or host
        name = name.lower().removeprefix("www.").split("/")[0]
        if username is None:
            return "warning"
        if name in {"derpibooru.org", "furbooru.org", "ponybooru.org",
                    "tantabus.ai"}:
            key = (headers or {}).get("X-Philomena-Api-Key")
            if not key or not key.strip():
                return "error"
            if not has_philomena_web_session(headers):
                return "warning"
            return "ok"
        if not (headers or {}).get("authorization"):
            return "error"
        return "ok"

    session_headers = {"cookie": "user_remember_me=tok123"}
    check("python mirror: identity status rules",
          identity_status(None, "https://derpibooru.org", {}) == "warning"
          and identity_status(None, "https://e621.net", {}) == "warning"
          and identity_status(
              "okamiarata", "https://derpibooru.org",
              {"X-Philomena-Api-Key": "k" * 20}) == "warning"
          and identity_status(
              "okamiarata", "https://derpibooru.org",
              {"X-Philomena-Api-Key": "k" * 20, **session_headers}) == "ok"
          and identity_status(
              "okamiarata", "https://derpibooru.org", {}) == "error"
          and identity_status(
              "someone", "https://e621.net",
              {"authorization": "Basic abc"}) == "ok"
          and identity_status("someone", "https://e621.net", {}) == "error")
    identity_status_src = (root / "lib/identity/data/status.dart").read_text()
    check("source: identity status helper has the green/yellow/red rules",
          "enum IdentityStatus" in identity_status_src
          and "IdentityStatus identityStatus(Identity identity)"
          in identity_status_src
          and "if (identity.username == null) return IdentityStatus.warning;"
          in identity_status_src
          and "if (philomenaApiKey(identity.headers) == null) {"
          in identity_status_src
          and "if (!hasPhilomenaWebSession(identity.headers)) {"
          in identity_status_src
          and "identity.headers?[HttpHeaders.authorizationHeader] == null"
          in identity_status_src)
    identity_presets_src = (
        root / "lib/identity/data/presets.dart"
    ).read_text()
    check("source: source presets are the seven compatible sites",
          "class SourcePreset" in identity_presets_src
          and "const List<SourcePreset> sourcePresets" in identity_presets_src
          and "SourcePreset(name: 'e621', host: 'https://e621.net')"
          in identity_presets_src
          and "SourcePreset(name: 'e926', host: 'https://e926.net')"
          in identity_presets_src
          and "SourcePreset(name: 'Derpibooru', host: 'https://derpibooru.org')"
          in identity_presets_src
          and "SourcePreset(name: 'Tantabus', host: 'https://tantabus.ai')"
          in identity_presets_src
          and "SourcePreset(name: 'Furbooru', host: 'https://furbooru.org')"
          in identity_presets_src
          and "SourcePreset(name: 'Ponybooru', host: 'https://ponybooru.org')"
          in identity_presets_src
          and "SourcePreset(name: 'blep.art', host: 'https://blep.art')"
          in identity_presets_src
          and "sourcePresetForHost" in identity_presets_src
          and "bool get isPhilomena => isPhilomenaHost(host);"
          in identity_presets_src)
    settings_src = (root / "lib/settings/data/settings.dart").read_text()
    check("source: pinned identities live in Settings, not on Identity",
          "pinnedIdentities" in settings_src
          and "createSetting<List<String>>" in settings_src
          and "key: 'pinnedIdentities'" in settings_src
          and "pinned" not in (root / "lib/identity/data/identity.dart")
          .read_text())
    hosts_src = (root / "lib/shared/data/hosts.dart").read_text()
    check("source: every preset host has a bundled favicon",
          all(
              (root / f"assets/icon/favicons/{host}.png").exists()
              and f"'{host}'" in hosts_src
              for host in ("e621.net", "derpibooru.org", "tantabus.ai",
                           "furbooru.org", "ponybooru.org", "blep.art"))
          # e926 has no favicon of its own: it reuses e621's.
          and "'e926.net': 'e621.net'" in hosts_src)
    favicon_src = (root / "lib/shared/widget/favicon.dart").read_text()
    check("source: SiteFavicon falls back to the globe on a missing asset",
          "errorBuilder" in favicon_src
          and "Icon(Icons.public" in favicon_src)
    switcher_src = (root / "lib/identity/widget/switcher.dart").read_text()
    check("source: switcher button, sheet, pins and footer actions",
          "class IdentitySwitcherButton" in switcher_src
          and "class IdentitySwitcherSheet" in switcher_src
          and "showIdentitySwitcherSheet" in switcher_src
          and "IdentityStatusDot" in switcher_src
          and "Icons.push_pin" in switcher_src
          and "pinnedIdentities" in switcher_src
          and ".activate(identity.id)" in switcher_src
          and "'Add source'" in switcher_src
          and "'Manage accounts'" in switcher_src)
    appbar_src = (root / "lib/shared/widget/appbar.dart").read_text()
    check("source: app bars show the switcher unless opted out",
          "showIdentitySwitcher = true" in appbar_src
          and "child: IdentitySwitcherButton()" in appbar_src
          and "showIdentitySwitcher: false" in
          (root / "lib/identity/widget/identity.dart").read_text()
          and "showIdentitySwitcher: false" in
          (root / "lib/identity/widget/identities.dart").read_text())
    home_src = (root / "lib/post/widget/search/home.dart").read_text()
    check("source: Home title is the switcher (app icon replaced)",
          "title: Center(child: IdentitySwitcherButton())" in home_src
          and "ignoreTitlePointer: false" in home_src
          and "showIdentitySwitcher: false" in home_src
          and "AppIcon()" not in home_src)
    identity_form_src = (root / "lib/identity/widget/form.dart").read_text()
    check("source: add form has the preset picker + Philomena step card",
          "DropdownButtonFormField<Object>" in identity_form_src
          and "'Custom host...'" in identity_form_src
          and "sourcePresetForHost" in identity_form_src
          and "'Two steps to connect'" in identity_form_src
          and "likes and votes need it" in identity_form_src)
    # --- round 9: FluffyHoof rename, About page, fork version check ---
    def semver_key(version: str) -> tuple:
        # Mirror of pub_semver's comparison for the fork's tags:
        # major/minor/patch numerically, then prerelease identifiers
        # (numeric identifiers numerically, alphanumeric lexically,
        # numeric < alphanumeric, a shorter list is lower when it is
        # a prefix of the longer one, and a stable version is higher
        # than its own prerelease). Build metadata is ignored.
        base, _, _ = version.partition("+")
        core, _, pre = base.partition("-")
        parts = tuple(int(p) for p in core.split("."))
        if not pre:
            return (parts, 1, ())
        identifiers = tuple(
            (0, int(p), "") if p.isdigit() else (1, 0, p)
            for p in pre.split(".")
        )
        return (parts, 0, identifiers)

    def fork_version_offered(installed: str, tag: str) -> bool:
        # Mirror of getForkNewVersions' first filter: a candidate is
        # offered only when it compares above the installed version.
        # Tags carry a leading 'v', which Version.parse rejects.
        tag = tag[1:] if tag.startswith("v") else tag
        return semver_key(tag) > semver_key(installed)

    check("python mirror: fork version check offers newer fluffyhoof "
          "tags only",
          fork_version_offered("21.2.1-fluffyhoof.1+109",
                               "v21.2.1-fluffyhoof.2")
          and fork_version_offered("21.2.1-fluffyhoof.1+109",
                                   "v21.2.1-fluffyhoof.10")
          and not fork_version_offered("21.2.1-fluffyhoof.1+109",
                                       "v21.2.1-fluffyhoof.1")
          and not fork_version_offered("21.2.1-fluffyhoof.1+109",
                                       "v21.2.1-derpibooru.5")
          and not fork_version_offered("21.2.1-fluffyhoof.10+109",
                                       "v21.2.1-fluffyhoof.9")
          and fork_version_offered("21.2.1-fluffyhoof.1+109",
                                   "21.2.1-fluffyhoof.2")
          and fork_version_offered("21.2.1-fluffyhoof.1+109", "v21.2.1"))
    pubspec_src = (root / "pubspec.yaml").read_text()
    check("source: fork version is the fluffyhoof prerelease series",
          "version: 21.2.1-fluffyhoof.1+109" in pubspec_src
          and "name: e1547" in pubspec_src)
    manifest_src = (
        root / "android/app/src/main/AndroidManifest.xml"
    ).read_text()
    gradle_src = (root / "android/app/build.gradle.kts").read_text()
    check("source: Android label is FluffyHoof, package unchanged",
          'android:label="FluffyHoof"' in manifest_src
          and 'namespace = "net.e1547"' in gradle_src
          and 'applicationId = "net.e1547"' in gradle_src)
    desktop_src = (root / "linux/packaging/net.e1547.desktop").read_text()
    check("source: Linux desktop entry is FluffyHoof, binary unchanged",
          "Name=FluffyHoof" in desktop_src
          and "Exec=e1547" in desktop_src)
    windows_main_src = (root / "windows/runner/main.cpp").read_text()
    windows_rc_src = (root / "windows/runner/Runner.rc").read_text()
    check("source: Windows title and version info are FluffyHoof",
          'window.Create(L"FluffyHoof"' in windows_main_src
          and 'VALUE "FileDescription", "FluffyHoof"' in windows_rc_src
          and 'VALUE "ProductName", "FluffyHoof"' in windows_rc_src
          and 'VALUE "OriginalFilename", "e1547.exe"' in windows_rc_src)
    about_src = (root / "lib/settings/widget/about.dart").read_text()
    check("source: About page has the fork subtitle, the fork GitHub "
          "tile and the Original Project section",
          "'Fork of e1547 project with more fun, enjoy it and support "
          "the original project'" in about_src
          and "class AboutForkLinks" in about_src
          and "class AboutOriginalProject" in about_src
          and "ExpansionTile(" in about_src
          and "'Original Project'" in about_src
          and "useNewForkVersions()" in about_src
          and "latestForkReleaseUrl()" in about_src
          and "AboutLinks" not in about_src)
    info_src = (root / "lib/settings/data/info.dart").read_text()
    init_src = (root / "lib/app/data/initialize.dart").read_text()
    check("source: AppInfo carries the fork repo",
          "final String? forkGithub;" in info_src
          and "required this.forkGithub" in info_src
          and "forkGithub: 'okamiarata/e1547-plus-derpibooru'" in init_src)
    settings_client_src = (root / "lib/settings/data/client.dart").read_text()
    check("source: version check reads the fork's releases and "
          "strips the leading v from tags",
          "getForkVersions()" in settings_client_src
          and "getForkNewVersions(" in settings_client_src
          and "latestForkReleaseUrl()" in settings_client_src
          and "normalizeReleaseTag" in settings_client_src
          and "tag.startsWith('v') ? tag.substring(1) : tag"
          in settings_client_src
          and "info.forkGithub" in settings_client_src
          and "https://api.github.com/repos/$repo/releases"
          in settings_client_src)
    settings_query_src = (root / "lib/settings/data/query.dart").read_text()
    check("source: fork version query watches the fork releases",
          "useNewForkVersions(" in settings_query_src
          and "getForkNewVersions(beta: beta)" in settings_query_src
          and "'forkVersions'" in settings_query_src)
    for workflow in ("philomena-release.yml", "philomena-desktop.yml"):
        workflow_src = (root / ".github/workflows" / workflow).read_text()
        check(f"source: {workflow} keeps RPM versions hyphen-free",
              "RPMVER=${BASE%%-*}" in workflow_src
              and 'if [ "$PRE" != "$BASE" ]; then RPMREL="$RPMREL.$PRE"; fi'
              in workflow_src
              and "RPMVER=${APPVER%%+*}" not in workflow_src)
    readme_src = (root / "README.md").read_text()
    check("source: README is branded FluffyHoof, credit kept",
          "<h1>FluffyHoof</h1>" in readme_src
          and "This is a fork of [e1547]" in readme_src
          and "This fork — FluffyHoof — tracks upstream e1547" in readme_src)
    # --- round 10: Derpibooru pool reader page ---
    pool_widget_src = (root / "lib/pool/widget/pool.dart").read_text()
    check("source: Philomena pools open a pool reader page with the "
          "reader switch and a Philomena order switch",
          "class PhilomenaPoolPage" in pool_widget_src
          and "PostDisplayController(PostDisplayType.comic)"
          in pool_widget_src
          and "const PoolReaderSwitch()" in pool_widget_src
          and "class PhilomenaPoolOrderSwitch" in pool_widget_src
          and "next['order'] = value ? 'id' : 'id_desc'"
          in pool_widget_src)
    pools_widget_src = (root / "lib/pool/widget/pools.dart").read_text()
    check("source: pool tile opens the Philomena reader page on "
          "Philomena hosts",
          "PhilomenaPoolPage(" in pools_widget_src
          and "tag: item.name.replaceAll(' ', '_')" in pools_widget_src
          and "title: item.name" in pools_widget_src)
    # --- round 11: no donors section in the fork ---
    check("source: About page has no donors section (the fork takes "
          "no money; donors belong to the original project)",
          "AboutDonations" not in about_src
          and "Donor" not in about_src
          and "useDonors" not in settings_query_src
          and "getDonors" not in settings_client_src)
    # --- round 12: theme palettes ---
    theme_src = (root / "lib/app/data/theme.dart").read_text()
    check("source: theme palettes cover sites, Mane 6, Eeveelutions, "
          "Cult of the Lamb, Beastars, Zootopia and more",
          "'Jack'" in theme_src
          and "'Juno'" in theme_src
          and "'Twilight Sparkle'" in theme_src
          and "'Sylveon'" in theme_src
          and "'Derpibooru'" in theme_src
          and "'The Lamb'" in theme_src
          and "get grouped" in theme_src)
    settings_widget_src = (root / "lib/settings/widget/settings.dart").read_text()
    check("source: theme picker shows palette labels grouped by "
          "category",
          "theme.label" in settings_widget_src
          and "AppTheme.grouped" in settings_widget_src)
    check("source: tag categories use Philomena's own strings",
          "philomenaCategoryIds" in shared_src
          and "'origin': 1" in shared_src
          and "philomenaCategoryId" in tag_json)
    check("source: Tantabus is a Philomena host with its own filter",
          "'tantabus.ai'" in shared_src
          and "'tantabus.ai': 2" in shared_src
          and "philomenaFilterIdForHost" in shared_src
          and "'creator'" in shared_src
          and "const int? philomenaFilterId" not in shared_src)
    tag_client_src = (root / "lib/tag/data/client.dart").read_text()
    check("source: creator: tags resolve an associated user",
          "'creator'" in tag_client_src
          and "creatorNamespaces" in tag_client_src)
    post_client = (root / "lib/post/data/client.dart").read_text()
    pools_widget = (
        root / "lib/post/widget/detail/widget/pools.dart"
    ).read_text()
    check("source: pools from comic:/series: tags + oldest-first",
          "philomenaPoolTags" in shared_src
          and "philomenaSortFromQuery" in shared_src
          and "philomenaPool(" in post_client
          and "sf': 'created_at'" in post_client
          and "PhilomenaPoolRelationTile" in pools_widget
          and "philomena_pool" in pools_widget
          and "order:id" in pools_widget)
    pool_client = (root / "lib/pool/data/client.dart").read_text()
    pool_tile = (root / "lib/pool/widget/tile.dart").read_text()
    check("source: Pools page lists comic:/series: tags as pools",
          "PhilomenaPool.fromTag" in pool_client
          and "_pagePhilomena" in pool_client
          and "_getPhilomena" in pool_client
          and "pattern('comic')" in pool_client
          and "pattern('series')" in pool_client
          and "PhilomenaPoolCover" in pool_tile
          and "philomenaPool(" in pool_tile
          and "philomenaTagImageDate" in pool_client
          and "updated_at" in pool_client
          and "created_at" in pool_client
          and "order:id" in
          (root / "lib/pool/widget/pools.dart").read_text())
    check("source: Pools date sorts tolerate a failed date lookup "
          "and default to most recently updated",
          "philomenaTagImageDate" in pool_client
          and "?? 'updated_at'" in pool_client
          and "_fillPhilomenaPoolDates" in pool_client
          and "return null;" in pool_client)
    check("source: Pools tag searches retry transient failures",
          "attempt < 3" in pool_client
          and "Retry a few times" in pool_client
          and "philomenaRetryDelay(attempt, error)" in pool_client)
    post_client = (root / "lib/post/data/client.dart").read_text()
    check("source: Philomena post searches and pool covers retry "
          "transient failures with a growing backoff",
          "A search is a single request" in post_client
          and "A pool cover is one search per visible tile" in post_client
          and post_client.count("attempt < 5") >= 2
          and post_client.count("philomenaRetryDelay(attempt, error)") >= 2
          and "1 << attempt" in shared_src)
    check("source: Dio has a receive timeout, so a stalled search "
          "errors instead of hanging forever",
          "receiveTimeout: const Duration(seconds: 30)" in dio_src
          and "Without a receive timeout Dio waits forever" in dio_src)
    pool_tile = (root / "lib/pool/widget/tile.dart").read_text()
    check("source: Philomena pool tiles show the tag name as-is, "
          "not comma-split",
          "tagToName would split" in pool_tile
          and "pool.name.replaceAll('_', ' ')" in pool_tile)
    flatpak_manifest = (root / "linux/packaging/net.e1547.yaml").read_text()
    check("source: Flatpak bundles mpv from source, no video stub",
          "name: libplacebo" in flatpak_manifest
          and "v7.387.0" in flatpak_manifest
          and "name: mpv" in flatpak_manifest
          and "v0.42.0" in flatpak_manifest
          and "-Dlibmpv=true" in flatpak_manifest
          and "-Dcplayer=false" in flatpak_manifest
          and "-Dmanpage-build=disabled" in flatpak_manifest
          and "name: libass" in flatpak_manifest
          and "0.17.5" in flatpak_manifest
          and "path: libmedia_kit_video_plugin.so" not in flatpak_manifest
          and "cp libmedia_kit_video_plugin.so" not in flatpak_manifest
          and "flatpak-video-stub.c" not in desktop_workflow
          and "flatpak-video-stub.c" not in release_workflow)
    video_widget = (root / "lib/post/widget/shared/video.dart").read_text()
    post_tile = (root / "lib/post/widget/search/widget/tile.dart").read_text()
    check("source: grid tiles show a paused video thumbnail when "
          "the preview is itself a video file",
          "PostVideoThumbnail" in video_widget
          and "post.preview" in video_widget
          and "getVideo(url)" in video_widget
          and "PostVideoThumbnail" in post_tile
          and "_videoPreview(post)" in post_tile
          and ".webm" in post_tile
          and ".mp4" in post_tile)
    topic_client = (root / "lib/topic/data/client.dart").read_text()
    topic_query = (root / "lib/topic/data/query.dart").read_text()
    topic_widget = (root / "lib/topic/widget/philomena.dart").read_text()
    check("source: forums read from the JSON API, topics under forums",
          "philomenaForums" in topic_client
          and "/api/v1/json/forums" in topic_client
          and "philomenaTopics" in topic_client
          and "philomenaTopicPosts" in topic_client
          and "usePhilomenaForums" in topic_query
          and "usePhilomenaTopics" in topic_query
          and "usePhilomenaTopicPosts" in topic_query
          and "PhilomenaForumsPage" in topic_widget
          and "PhilomenaForumTopicsPage" in topic_widget
          and "PhilomenaForumTopicPage" in topic_widget
          and "PhilomenaForumsPage" in
          (root / "lib/topic/widget/search.dart").read_text())
    markup_widget = (root / "lib/topic/widget/philomena_markup.dart").read_text()
    check("source: forum bodies render with Philomena markup",
          "PhilomenaMarkup" in markup_widget
          and "QuoteWrap" in markup_widget
          and "PostThumbnail" in markup_widget
          and "PhilomenaForumTopicPage" in markup_widget
          and "UserLoadingPage" in markup_widget
          and "colorScheme.secondary" in markup_widget
          and "PhilomenaMarkup" in topic_widget
          and "UserLoadingPage" in topic_widget)
    tag_client = (root / "lib/tag/data/client.dart").read_text()
    tag_widget = (root / "lib/tag/widget/philomena.dart").read_text()
    web_executor = (root / "lib/post/data/philomena_web.dart").read_text()
    check("source: tag prompt shows Philomena tag info, not the wiki",
          "philomenaTagInfo" in tag_client
          and "PhilomenaTagInfo" in tag_client
          and "/api/v1/json/search/tags" in tag_client
          and "philomenaUserIdByName" in tag_client
          and "PhilomenaTagInfoDisplay" in tag_widget
          and "PhilomenaTagInfoDisplay" in
          (root / "lib/tag/widget/prompt.dart").read_text()
          and "readTagPage" in web_executor
          and "Associated links:" in web_executor
          and "Associated users:" in web_executor
          and "DOMParser" in web_executor)
    check("source: multi-word tag names search with underscores",
          "replaceAll(' ', '_')" in
          (root / "lib/tag/widget/card.dart").read_text()
          and "replaceAll(' ', '_')" in
          (root / "lib/tag/widget/prompt.dart").read_text()
          and "replaceAll(' ', '_')" in
          (root / "lib/tag/widget/input.dart").read_text())
    check("source: Dio uses dart:io adapter on Philomena hosts",
          "IOHttpClientAdapter()" in dio_src
          and "isPhilomenaHost(identity.host)" in dio_src
          and "dio/io.dart" in dio_src)

    # --- round 13: Derpibooru comments ---
    comment_client_src = (root / "lib/comment/data/client.dart").read_text()
    comment_json_src = (root / "lib/comment/data/json.dart").read_text()
    comment_tile_src = (root / "lib/comment/widget/tile.dart").read_text()
    comment_actions_src = (
        root / "lib/comment/data/actions.dart"
    ).read_text()
    client_src = (root / "lib/client/data/client.dart").read_text()
    check("source: comments list from the Philomena search endpoint, "
          "not the Danbooru one",
          "/api/v1/json/search/comments" in comment_client_src
          and "'image_id:$postId'" in comment_client_src
          and "isPhilomenaHost(identity.host)" in comment_client_src
          and "PhilomenaComment.fromJson" in comment_client_src
          and "attempt < 5" in comment_client_src
          and "philomenaRetryDelay(attempt, error)" in comment_client_src
          and "CommentClient(" in client_src
          and "identity: identity," in client_src)
    check("source: Philomena comment mapping keeps author/body/date/"
          "avatar, anonymous is id 0",
          "class PhilomenaComment" in comment_json_src
          and "pick('image_id')" in comment_json_src
          and "pick('author')" in comment_json_src
          and "pick('avatar')" in comment_json_src
          and "?? 0" in comment_json_src
          and "?? 'Anonymous'" in comment_json_src
          and "hidden: pick('body').asStringOrNull() == null"
          in comment_json_src)
    check("source: comment votes and edits are unavailable on "
          "Philomena hosts",
          "Comment votes are not supported on Philomena hosts"
          in comment_client_src
          and "Editing comments is not supported on Philomena hosts"
          in comment_client_src
          and "!isPhilomenaHost(client.host)" in comment_tile_src)
    check("source: comment posting goes through the website form, "
          "guarded by the website session",
          "'/images/$postId/comments'" in comment_client_src
          and "PhilomenaWebExecutor.write" in comment_client_src
          and "PhilomenaDesktopWebExecutor.write" in comment_client_src
          and "_throwIfPhilomenaNoWebSession" in comment_client_src
          and "hasPhilomenaWebSession" in comment_actions_src)
    check("source: comment tiles render Philomena markup and direct "
          "avatars, and hide votes on Philomena hosts",
          "PhilomenaMarkup(body: comment.body)" in comment_tile_src
          and "comment.avatarUrl != null" in comment_tile_src
          and "UserAvatar(" in comment_tile_src
          and "creatorId == 0" in comment_tile_src
          and "!isPhilomenaHost(client.host)" in comment_tile_src)

    # --- round 14: FurAffinity adapter (HTML scraping, no API) ---
    # No live checks: Cloudflare blocks every request from this
    # machine, so the Dart fixture tests
    # (test/post/data/furaffinity_test.dart, 18 tests against real
    # captured pages) are the parser's ground truth. These checks
    # pin the search translation (mirrored above) and the wiring.
    fa_cases = [
        ("dragon",
         {"q": "@keywords dragon", "order-by": "date",
          "order-direction": "desc", "range": "all", "mode": "extended",
          "rating-general": "1", "rating-mature": "1", "rating-adult": "1"}),
        ("rating:e dragon",
         {"q": "@keywords dragon", "rating-adult": "1"}),
        ("uploader:annetpeas dragon -cat order:score",
         {"q": "@lower annetpeas @keywords dragon !cat",
          "order-by": "popularity", "order-direction": "desc",
          "rating-general": "1", "rating-mature": "1",
          "rating-adult": "1"}),
        ("score:>=20 dragon",
         {"q": "@keywords dragon", "rating-general": "1",
          "rating-mature": "1", "rating-adult": "1"}),
        ("-rating:s dragon",
         {"q": "@keywords dragon", "rating-mature": "1",
          "rating-adult": "1"}),
        ("order:id dragon",
         {"q": "@keywords dragon", "order-by": "date",
          "order-direction": "asc", "rating-general": "1",
          "rating-mature": "1", "rating-adult": "1"}),
        ("~dragon cat",
         {"q": "@keywords dragon cat", "rating-general": "1",
          "rating-mature": "1", "rating-adult": "1"}),
    ]
    for raw, expected in fa_cases:
        got = fur_affinity_search_params(raw)
        got_ratings = {k for k in got if k.startswith("rating-")}
        exp_ratings = {k for k in expected if k.startswith("rating-")}
        check(f"furAffinity translate {raw!r} -> {expected['q']!r}",
              all(got.get(k) == v for k, v in expected.items())
              and got_ratings == exp_ratings,
              str(got))
    fa_shared = (root / "lib/shared/data/furaffinity.dart").read_text()
    check("source: FurAffinity host check, session helpers, search "
          "translation, pacing and challenge detection",
          "isFurAffinityHost" in fa_shared
          and "furAffinitySessionCookieNames = {'a', 'b'}" in fa_shared
          and "hasFurAffinitySession" in fa_shared
          and "furAffinitySearchParams" in fa_shared
          and "furAffinityRequestSlot" in fa_shared
          and "isFurAffinityChallengeHtml" in fa_shared
          and "furAffinityChallengeHelp" in fa_shared
          and "furAffinityRating" in fa_shared
          and "furAffinityFileSize" in fa_shared
          and "furAffinityParseDate" in fa_shared)
    fa_parser = (root / "lib/post/data/furaffinity.dart").read_text()
    check("source: FurAffinity parser maps figures, submissions, "
          "lists and user pages",
          "furAffinityPostFromFigure" in fa_parser
          and "furAffinityListPage" in fa_parser
          and "furAffinitySubmissionPage" in fa_parser
          and "furAffinityLoggedInUser" in fa_parser
          and "furAffinityUserPage" in fa_parser
          and "furAffinitySystemMessage" in fa_parser
          and "furAffinityParseHtml" in fa_parser
          and "data-preview-src" in fa_parser
          and "data-fullview-src" in fa_parser
          and "submission-page-stats" in fa_parser
          and "tag-block" in fa_parser
          and "tag-invalid" in fa_parser
          and "msg/submissions/new~" in fa_parser
          and "favorites" in fa_parser)
    fa_web = (root / "lib/post/data/furaffinity_web.dart").read_text()
    check("source: FurAffinity fav toggle runs in the hidden WebView "
          "as a fallback, with a desktop readiness probe",
          "FurAffinityWebExecutor" in fa_web
          and "toggleFavorite" in fa_web
          and "desktopReadyScript" in fa_web
          and "challenge-platform" in fa_web
          and "navigateAndRun" in fa_web)
    desktop_web = (root / "lib/post/data/philomena_desktop.dart").read_text()
    check("source: desktop executor accepts a readiness probe for "
          "sites without a CSRF meta tag",
          "readyScript" in desktop_web
          and "_waitForCsrf" in desktop_web
          and "_hasCsrf" in desktop_web)
    fa_post_client = (root / "lib/post/data/client.dart").read_text()
    check("source: PostClient branches for FurAffinity (search, "
          "feed, favorites, fav toggle, no votes)",
          "_isFurAffinity" in fa_post_client
          and "_searchFurAffinity" in fa_post_client
          and "_faPagedList" in fa_post_client
          and "_faToggleFavorite" in fa_post_client
          and "_faGetDocument" in fa_post_client
          and "furAffinitySubmissionPage" in fa_post_client
          and "furAffinityListPage" in fa_post_client
          and "_filterFurAffinity" in fa_post_client
          and "_throwIfFurAffinity('Voting')" in fa_post_client
          and "FurAffinityWebExecutor.toggleFavorite" in fa_post_client)
    fa_factory = (root / "lib/client/data/factory.dart").read_text()
    check("source: ClientFactory has a FurAffinity branch (no home "
          "tags, register link, no API-key link)",
          "isFurAffinityHost(identity.host)" in fa_factory
          and "/register/" in fa_factory
          and "isFurAffinityHost(host)" in fa_factory)
    check("source: Dio uses dart:io + the captured browser agent on "
          "FurAffinity, paced at one request per second",
          "isFurAffinityHost(identity.host)" in dio_src
          and "furAffinityRequestSlot()" in dio_src
          and "IOHttpClientAdapter()" in dio_src)
    fa_presets = (root / "lib/identity/data/presets.dart").read_text()
    check("source: FurAffinity preset exists and is not Philomena",
          "SourcePreset(name: 'FurAffinity'" in fa_presets
          and "https://furaffinity.net" in fa_presets
          and "isFurAffinity" in fa_presets)
    fa_status = (root / "lib/identity/data/status.dart").read_text()
    check("source: FurAffinity status is green only with a + b, "
          "warning without (never red)",
          "isFurAffinityHost(identity.host)" in fa_status
          and "hasFurAffinitySession(identity.headers)" in fa_status)
    fa_session = (root / "lib/identity/widget/session.dart").read_text()
    check("source: FurAffinity website session capture, section and "
          "drawer warning",
          "furAffinityWebSessionCapturePage" in fa_session
          and "/login/" in fa_session
          and "FurAffinityWebSessionSection" in fa_session
          and "FurAffinityWebSessionWarning" in fa_session
          and "FurAffinityDesktopSessionCapturePage" in fa_session)
    fa_desktop_session = (
        root / "lib/identity/widget/desktop_session.dart"
    ).read_text()
    check("source: desktop session capture is generic, with "
          "Philomena and FurAffinity subclasses",
          "DesktopSessionCapturePage" in fa_desktop_session
          and "FurAffinityDesktopSessionCapturePage" in fa_desktop_session
          and "saveFurAffinityDesktopWebSession" in fa_desktop_session
          and "saveDesktopWebSession" in fa_desktop_session)
    fa_identity = (root / "lib/identity/widget/identity.dart").read_text()
    check("source: adding a FurAffinity account offers the website "
          "sign-in right away; Edit shows its session section",
          "isFurAffinityHost(active.host)" in fa_identity
          and "FurAffinityDesktopSessionCapturePage" in fa_identity
          and "furAffinityWebSessionCapturePage" in fa_identity
          and "FurAffinityWebSessionSection" in fa_identity)
    fa_form = (root / "lib/identity/widget/form.dart").read_text()
    check("source: add form hides the API key and Guest for "
          "FurAffinity, username-only, with its own info card",
          "_FurAffinityAddInfoCard" in fa_form
          and "isFurAffinityHost(hostController.text)" in fa_form
          and "showGuest" in fa_form)
    fa_webview = (root / "lib/post/widget/philomena_webview.dart").read_text()
    check("source: hidden WebView mounts for FurAffinity hosts too",
          "isFurAffinityHost(host)" in fa_webview)
    fa_tile = (root / "lib/post/widget/search/widget/tile.dart").read_text()
    check("source: FurAffinity tiles open the loading page (full "
          "submission fetch), not the swipe gallery",
          "isFurAffinityHost(context.read<Client>().host)" in fa_tile
          and "pushPostLoadingPage(context, post.id)" in fa_tile)
    fa_artist = (
        root / "lib/post/widget/detail/widget/artist.dart"
    ).read_text()
    check("source: FurAffinity detail shows the author by name, not "
          "by numeric id",
          "UserLoadingPage.name(post.uploaderName" in fa_artist)
    fa_tag_client = (root / "lib/tag/data/client.dart").read_text()
    check("source: tag autocomplete/lists are unavailable on "
          "FurAffinity",
          "isFurAffinityHost(dio.options.baseUrl)" in fa_tag_client
          and "Tag lists are not available on FurAffinity" in fa_tag_client)
    fa_account = (root / "lib/account/data/client.dart").read_text()
    check("source: account client checks FurAffinity reachability "
          "and reads the avatar from the user page",
          "isFurAffinityHost(identity.host)" in fa_account
          and "furAffinityUserPage" in fa_account)
    fa_user_client = (root / "lib/user/data/client.dart").read_text()
    check("source: users are looked up by name on FurAffinity, "
          "never by numeric id",
          "isFurAffinityHost(identity.host)" in fa_user_client
          and "FurAffinity users cannot be looked up by numeric id"
          in fa_user_client
          and "furAffinityUserPage" in fa_user_client)
    fa_pool_client = (root / "lib/pool/data/client.dart").read_text()
    check("source: pools are unavailable on FurAffinity",
          "Pools are not available on FurAffinity" in fa_pool_client)
    fa_drawer = (root / "lib/user/widget/drawer.dart").read_text()
    check("source: drawer shows the FurAffinity session warning",
          "FurAffinityWebSessionWarning()" in fa_drawer)
    check("source: html package is a dependency for the FurAffinity "
          "parser",
          "html: ^0.15.6" in (root / "pubspec.yaml").read_text())
    fa_fixtures = sorted(
        (root / "test/post/data/fixtures/fa").glob("*.html"),
    )
    check("source: FurAffinity fixtures are real captured pages "
          "(22 files) with a Dart test",
          len(fa_fixtures) == 22
          and (root / "test/post/data/furaffinity_test.dart").exists()
          and "furAffinitySubmissionPage" in
          (root / "test/post/data/furaffinity_test.dart").read_text())
    check("source: FURAFFINITY.md documents the adapter",
          (root / "FURAFFINITY.md").exists()
          and "robots.txt" in (root / "FURAFFINITY.md").read_text()
          and "Cloudflare" in (root / "FURAFFINITY.md").read_text())

    # --- round 23: Twitter / X read-only source (Nitter search +
    # FxTwitter profiles/tweets/trends) ---
    # Live Nitter checks ARE possible from this machine since round
    # 24: the default instance nohup.cz answers 200 with a real
    # timeline (the other instances still challenge the datacenter
    # IP with 403). The search parser's ground truth is the Dart
    # fixture tests (test/post/data/twitter_test.dart, hand-built
    # Nitter HTML from tweet.nim plus real captured FxTwitter JSON
    # and a real nohup.cz search page) and this mirror only pins
    # the search translation. FxTwitter IS reachable from here —
    # the live checks at the end prove it.
    twitter_cases = [
        ("furry art", ("furry art", "tweets")),
        ("user:NASA furry", ("from:NASA furry", "tweets")),
        ("furry order:score", ("furry", "top")),
        ("furry order:rank", ("furry", "top")),
        ("furry order:id", ("furry", "tweets")),
        ("furry -cat", ("furry -cat", "tweets")),
        ("cat ~dog ~bird", ("cat (dog OR bird)", "tweets")),
        ("furry rating:s score:>=20", ("furry", "tweets")),
        ("#furry @NASA", ("#furry @NASA", "tweets")),
        ("order:rank", ("", "top")),
    ]
    for raw, expected in twitter_cases:
        got = twitter_search_query(raw)
        check(f"twitter translate {raw!r} -> {expected!r}",
              got == expected, str(got))
    twitter_shared = (root / "lib/shared/data/twitter.dart").read_text()
    check("source: Twitter host check, Nitter instance config, "
          "challenge detection, link parser and search translation",
          "isTwitterHost" in twitter_shared
          and "twitterNitterInstanceHeader" in twitter_shared
          and "twitterDefaultNitterInstance" in twitter_shared
          and "twitterNitterInstanceSuggestions" in twitter_shared
          and "isNitterChallengeHtml" in twitter_shared
          and "twitterNitterInstanceHelp" in twitter_shared
          and "parseTwitterLink" in twitter_shared
          and "twitterSearchQuery" in twitter_shared
          and "twitterStatusUrl" in twitter_shared
          and "fxTwitterApiBase" in twitter_shared
          and "twitterLinkHosts" in twitter_shared)
    twitter_parser = (root / "lib/post/data/twitter.dart").read_text()
    check("source: Twitter parser maps FxTwitter statuses/profiles/"
          "trends/threads and Nitter search pages",
          "twitterPostFromStatus" in twitter_parser
          and "twitterUserFromProfile" in twitter_parser
          and "twitterTrendsFromJson" in twitter_parser
          and "twitterThreadFromJson" in twitter_parser
          and "twitterSearchPageFromHtml" in twitter_parser
          and "twitterPostFromNitterItem" in twitter_parser
          and "twitterPreviewVariantUrl" in twitter_parser
          and "resolveTwitterStatusLink" in twitter_parser
          and "div.timeline-item" in twitter_parser
          and "tweet-date" in twitter_parser
          and "still-image" in twitter_parser
          and "video-download" in twitter_parser
          and "show-more" in twitter_parser)
    # --- round 24: Nitter images fix — Nitter serves media through
    # relative `/pic/…` and `/vid/…` proxy URLs, which the parser
    # used to store verbatim (no host, so no image ever loaded).
    # The instance base is now threaded client -> page parser ->
    # item parser and every media URL is resolved against it; the
    # default instance is the one Okami verified on their phone
    # (nohup.cz — jaydenha.uk answers 403 from this VM but works
    # on Okami's phone, so it stays suggested). Ground truth: the
    # fixture (test/post/data/fixtures/twitter/search-nohup-real.html).
    twitter_default = (root / "lib/shared/data/twitter.dart").read_text()
    check("twitter challenge: default is nitter.click, capabilities "
          "phone-verified 2026-12-06 (search/profile-only/down)",
          "twitterDefaultNitterInstance = 'https://nitter.click'"
          in twitter_default
          and "twitterNitterSearchInstances" in twitter_default
          and "twitterNitterProfileOnlyInstances" in twitter_default
          and "twitterNitterDownInstances" in twitter_default
          and "nitterContinueUrl" in twitter_default
          and "To defend Nitter from evil bots" in twitter_default)
    check("round24 nitter: parser threads the instance through and "
          "absolutizes relative /pic/ and /vid/ URLs",
          "twitterSearchPageFromHtml(\n  String html,\n  String instance,"
          in twitter_parser
          and "twitterPostFromNitterItem(Element item, String instance)"
          in twitter_parser
          and "_nitterAbsoluteUrl" in twitter_parser
          and "_nitterPicVariantUrl" in twitter_parser
          and "/pic/orig/" in twitter_parser
          and "parse: twitterSearchPageFromHtml" in
          (root / "lib/post/data/client.dart").read_text())
    check("round24 nitter: real nohup.cz search fixture is present "
          "and parsed to absolute URLs by the Dart tests",
          (root / "test/post/data/fixtures/twitter/search-nohup-real.html")
          .exists()
          and "search-nohup-real.html" in
          (root / "test/post/data/twitter_test.dart").read_text()
          and "https://nohup.cz/pic/orig/media%2FHYpcDPJXQAAgwgC.jpg" in
          (root / "test/post/data/twitter_test.dart").read_text())
    # --- round 24: Twitter lists in Pools — Twitter has no comics
    # (no universal comic hashtag exists to search for), so the
    # Pools page lists Twitter lists instead. The list search is
    # `GET {instance}/search?f=lists&q=...` (a list is a
    # `div.timeline-item.list-result`); a list's timeline is `GET
    # {instance}/i/lists/{id}`, a standard Nitter timeline parsed
    # with the search parser. The per-user page `/{handle}/lists`
    # does NOT exist in Nitter (it answers "Unsupported feature"),
    # so there is no per-user lists route. Ground truth: real
    # pages fetched fresh from https://nohup.cz with a browser UA
    # (2026-12-04) in test/post/data/fixtures/twitter/
    # (lists-search-furry.html, list-timeline.html — trimmed to
    # the first 8 items + the "Load more" link — and
    # lists-unsupported.html).
    check("round24 lists: parser maps Nitter list-search pages "
          "(name, id, owner, members, description, banner)",
          "class TwitterList" in twitter_parser
          and "twitterListsFromHtml" in twitter_parser
          and "twitterListFromNitterItem" in twitter_parser
          and "div.timeline-item.list-result" in twitter_parser
          and "a.list-name" in twitter_parser
          and "/i/lists/(\\d+)" in twitter_parser
          and "list-members" in twitter_parser
          and "list-result-context" in twitter_parser
          and "list-result-description" in twitter_parser
          and "list-result-banner" in twitter_parser
          and "show-more" in twitter_parser)
    twitter_pool_client = (root / "lib/pool/data/client.dart").read_text()
    check("round24 lists: PoolClient searches lists (f=lists) and "
          "reads list timelines (/i/lists/{id}) through Nitter",
          "searchTwitterLists" in twitter_pool_client
          and "twitterListTimeline" in twitter_pool_client
          and "'f': 'lists'" in twitter_pool_client
          and "/i/lists/" in twitter_pool_client
          and "parse: twitterListsFromHtml" in twitter_pool_client
          and "parse: twitterSearchPageFromHtml" in twitter_pool_client
          and "fetchTwitterNitter" in twitter_pool_client
          and "_twitterNitterInstance" in twitter_pool_client
          and "_twitterNitterError" in twitter_pool_client)
    check("twitter fix: shared Nitter failover and FxTwitter retry",
          "twitterNitterFailoverInstances" in twitter_shared
          and "fetchTwitterNitter" in twitter_shared
          and "TwitterNitterFailoverException" in twitter_shared
          and "twitterRetryAfterDelay" in twitter_shared
          and "fxTwitterGet" in twitter_shared
          and "fetchTwitterStatusPost" in twitter_parser
          and "isNitterTimelineHtml" in twitter_parser)
    twitter_pools_page = (root / "lib/pool/widget/pools.dart").read_text()
    twitter_lists_widget = (root / "lib/pool/widget/twitter.dart").read_text()
    check("round24 lists: Pools page shows Twitter lists instead "
          "of pools on a Twitter source, with a list timeline page",
          "isTwitterHost(client.host)" in twitter_pools_page
          and "TwitterListsPage" in twitter_pools_page
          and "class TwitterListsPage" in twitter_lists_widget
          and "class TwitterListTile" in twitter_lists_widget
          and "class TwitterListPage" in twitter_lists_widget
          and "searchTwitterLists" in twitter_lists_widget
          and "twitterListTimeline" in twitter_lists_widget)
    check("round24 lists: real nohup.cz list fixtures are present "
          "and parsed by the Dart tests",
          (root / "test/post/data/fixtures/twitter/lists-search-furry.html")
          .exists()
          and (root / "test/post/data/fixtures/twitter/list-timeline.html")
          .exists()
          and (root / "test/post/data/fixtures/twitter/lists-unsupported.html")
          .exists()
          and "lists-search-furry.html" in
          (root / "test/post/data/twitter_test.dart").read_text()
          and "list-timeline.html" in
          (root / "test/post/data/twitter_test.dart").read_text()
          and "lists-unsupported.html" in
          (root / "test/post/data/twitter_test.dart").read_text()
          and "Furry & Animal Games" in
          (root / "test/post/data/twitter_test.dart").read_text())
    nitter_ref = Path.home() / "workspace" / "nitter-ref"
    nitter_tweet = nitter_ref / "src" / "views" / "tweet.nim"
    if nitter_tweet.exists():
        nitter_src = nitter_tweet.read_text()
        check("source: Nitter search selectors match the instance's "
              "own markup (tweet.nim)",
              "timeline-item" in nitter_src
              and "tweet-date" in nitter_src
              and "tweet-content" in nitter_src
              and "still-image" in nitter_src
              and "video-download" in nitter_src
              and "tweet-stats" in nitter_src)
    else:
        print(f"[skip] nitter-ref clone not found at {nitter_ref} — "
              "selector check skipped")
    twitter_post_client = (root / "lib/post/data/client.dart").read_text()
    check("source: PostClient branches for Twitter (Nitter search "
          "with cursor, FxTwitter get/trends/thread, no votes/favs)",
          "_isTwitter" in twitter_post_client
          and "_searchTwitter" in twitter_post_client
          and "_fetchTwitterSearchPage" in twitter_post_client
          and "_twitterSearchCursors" in twitter_post_client
          and "trends({" in twitter_post_client
          and "twitterThread(" in twitter_post_client
          and "_filterTwitter" in twitter_post_client
          and "_throwIfTwitter('Voting')" in twitter_post_client
          and "fxTwitterApiBase" in twitter_post_client)
    twitter_account = (root / "lib/account/data/client.dart").read_text()
    check("source: account client probes FxTwitter trends for "
          "Twitter availability",
          "isTwitterHost(identity.host)" in twitter_account
          and "fxTwitterApiBase" in twitter_account)
    twitter_user_client = (root / "lib/user/data/client.dart").read_text()
    check("source: users are looked up by handle on Twitter, never "
          "by numeric id",
          "isTwitterHost(identity.host)" in twitter_user_client
          and "twitterUserFromProfile" in twitter_user_client
          and "Twitter users cannot be looked up by numeric id"
          in twitter_user_client)
    twitter_tag_client = (root / "lib/tag/data/client.dart").read_text()
    check("source: tag lists/previews/aliases are unavailable on "
          "Twitter, autocomplete is empty",
          "isTwitterHost(dio.options.baseUrl)" in twitter_tag_client
          and "Tag lists are not available on Twitter / X"
          in twitter_tag_client)
    twitter_pool_client = (root / "lib/pool/data/client.dart").read_text()
    check("source: pools are unavailable on Twitter",
          "Pools are not available on Twitter / X" in twitter_pool_client)
    twitter_comment_client = (
        root / "lib/comment/data/client.dart"
    ).read_text()
    check("source: comments are unavailable on Twitter",
          "Comments are not available on Twitter / X"
          in twitter_comment_client)
    twitter_presets = (root / "lib/identity/data/presets.dart").read_text()
    check("source: Twitter preset exists and is not Philomena",
          "SourcePreset(name: 'Twitter / X'" in twitter_presets
          and "https://x.com" in twitter_presets
          and "isTwitter" in twitter_presets)
    twitter_status = (root / "lib/identity/data/status.dart").read_text()
    check("source: Twitter guest identity is green (no sign-in "
          "exists)",
          "isTwitterHost(identity.host)" in twitter_status
          and "return IdentityStatus.ok" in twitter_status)
    check("source: Dio strips the Nitter instance header (config, "
          "never sent)",
          "twitterNitterInstanceHeader" in dio_src)
    twitter_form = (root / "lib/identity/widget/form.dart").read_text()
    check("source: add form hides Sign in for Twitter, shows the "
          "Nitter instance field and its own info card",
          "_TwitterAddInfoCard" in twitter_form
          and "twitterNitterInstanceHeader" in twitter_form
          and "Nitter instance" in twitter_form
          and "showSignIn" in twitter_form
          and "isTwitterHost(hostController.text)" in twitter_form)
    twitter_loading = (
        root / "lib/identity/widget/loading.dart"
    ).read_text()
    check("source: login dialog merges extra headers (Nitter "
          "instance) over the stored ones",
          "extraHeaders" in twitter_loading)
    twitter_home = (
        root / "lib/post/widget/search/home.dart"
    ).read_text()
    check("source: Twitter home is the trends page",
          "TwitterTrendsPage" in twitter_home
          and "isTwitterHost(client.identity.host)" in twitter_home)
    twitter_trends = (
        root / "lib/post/widget/search/twitter.dart"
    ).read_text()
    check("source: trends page loads FxTwitter trends and opens a "
          "search per trend",
          "client.posts.trends()" in twitter_trends
          and "PostsPage(" in twitter_trends)
    twitter_link = (root / "lib/app/data/link.dart").read_text()
    check("source: Twitter links resolve in-app on a Twitter "
          "identity only",
          "TwitterLinkParser" in twitter_link
          and "parseTwitterLink" in twitter_link
          and "https://x.com" in twitter_link)
    twitter_tag_sync = (root / "lib/studio/data/tag_sync.dart").read_text()
    check("source: character tag sync resolves Twitter status "
          "links to hashtags",
          "'twitter'" in twitter_tag_sync
          and "resolveTwitterStatusLink" in twitter_tag_sync)
    twitter_detail = (
        root / "lib/post/widget/detail/widget/comments.dart"
    ).read_text()
    check("source: detail page hides the comments section on "
          "Twitter",
          "isTwitterHost(client.identity.host)" in twitter_detail)
    twitter_fixtures = sorted(
        (root / "test/post/data/fixtures/twitter").glob("*"),
    )
    check("source: Twitter fixtures are real captured FxTwitter "
          "JSON (6 files) plus hand-built Nitter HTML, with a Dart "
          "test",
          len(twitter_fixtures) >= 6
          and (root / "test/post/data/twitter_test.dart").exists()
          and "twitterPostFromStatus" in
          (root / "test/post/data/twitter_test.dart").read_text())
    check("source: TWITTER.md documents the source",
          (root / "TWITTER.md").exists()
          and "Nitter" in (root / "TWITTER.md").read_text()
          and "FxTwitter" in (root / "TWITTER.md").read_text()
          and "503" in (root / "TWITTER.md").read_text())

    # --- round 15: manual upload to Philomena sites ---
    # The upload endpoint is POST /api/v1/json/images (multipart),
    # verified against PostyBirb's Philomena implementation and
    # Philomena's router (resources "/images", only: [:show, :create]
    # under /api/v1/json). Policy: manual uploads only, one file at a
    # time — no scheduling, no queue, no auto-posting anywhere.
    upload_client_src = (root / "lib/upload/data/client.dart").read_text()
    upload_page_src = (root / "lib/upload/widget/page.dart").read_text()
    nav_src = (root / "lib/app/data/navigation.dart").read_text()
    check("source: upload posts to the Philomena JSON endpoint with "
          "the PostyBirb fields",
          "'/api/v1/json/images'" in upload_client_src
          and "'key': key" in upload_client_src
          and "'image[tag_input]': tags.join(', ')" in upload_client_src
          and "'image[image]': file" in upload_client_src
          and "'image[description]': description" in upload_client_src
          and "'image[sources][$index][source]': source"
          in upload_client_src
          and "'image[anonymous]'" in upload_client_src
          and "isPhilomenaHost(identity.host)" in upload_client_src
          and "philomenaApiKey(identity.headers)" in upload_client_src)
    check("source: upload validates file type/size and tags, and "
          "appends a rating tag when missing",
          "philomenaUploadAllowedExtensions" in upload_client_src
          and "philomenaUploadMaxFileSizeBytes" in upload_client_src
          and "100 * 1024 * 1024" in upload_client_src
          and "philomenaUploadMinTags" in upload_client_src
          and "philomenaRatingTags" in upload_client_src
          and "philomenaUploadTagsWithRating" in upload_client_src
          and "validatePhilomenaUploadFile" in upload_client_src
          and "validatePhilomenaUploadTags" in upload_client_src)
    check("source: upload errors are parsed like PostyBirb's "
          "getApiError (401/403/429, errors map)",
          "philomenaUploadErrorMessage" in upload_client_src
          and "statusCode == 401" in upload_client_src
          and "statusCode == 403" in upload_client_src
          and "statusCode == 429" in upload_client_src
          and "body['errors']" in upload_client_src)
    check("source: large uploads get a long send timeout, and the "
          "client has no scheduling or queue code",
          "sendTimeout: const Duration(minutes: 10)" in upload_client_src
          and "scheduleUpload" not in upload_client_src
          and "UploadQueue" not in upload_client_src
          and "enqueue" not in upload_client_src)
    check("source: upload page is manual-only, picks a file, offers "
          "a rating, targets and per-site progress",
          "UploadPage" in upload_page_src
          and "FilePicker.platform.pickFiles" in upload_page_src
          and "philomenaUploadRatings" in upload_page_src
          and "TagInput(" in upload_page_src
          and "UploadClient.forIdentity" in upload_page_src
          and "onSendProgress" in upload_page_src
          and "CancelToken" in upload_page_src
          and "PhilomenaUploadResult" in upload_page_src
          and "manual" in upload_page_src.lower())
    check("source: upload is a drawer destination and a Client field",
          "'/upload'" in nav_src
          and "UploadPage" in nav_src
          and "UploadClient uploads" in client_src
          and "UploadClient(" in client_src)
    check("source: upload tests cover the fields, validation and "
          "errors",
          (root / "test/upload/data/client_test.dart").exists()
          and "image[tag_input]" in
          (root / "test/upload/data/client_test.dart").read_text()
          and "PhilomenaUploadException" in
          (root / "test/upload/data/client_test.dart").read_text())
    unavailable_src = (root / "lib/account/widget/unavailable.dart").read_text()
    availability_src = (root / "lib/account/widget/availability.dart").read_text()
    check("source: Resolve opens the host session capture page, not "
          "the generic Cloudflare-only page",
          "hostSessionCapturePage" in availability_src
          and "resolvePage" in availability_src
          and "resolvePage" in unavailable_src
          and "hostSessionCapturePage" in session_src)
    check("source: Resolve picks the FA/Philomena capture pages "
          "(mobile + desktop), default otherwise",
          "return furAffinityWebSessionCapturePage(context, identity)"
          in session_src
          and "return philomenaWebSessionCapturePage(context, identity)"
          in session_src
          and "return FurAffinityDesktopSessionCapturePage(identity: identity)"
          in session_src
          and "return PhilomenaDesktopSessionCapturePage(identity: identity)"
          in session_src
          and "return const CookieCapturePage();" in session_src)
    check("source: Resolve no longer replaces the page and leaves it "
          "once the host works again",
          "pushReplacement" not in unavailable_src
          and "maybePop" in unavailable_src
          and "_isResolved" in unavailable_src
          and "available()" in unavailable_src)
    check("source: FA Resolve re-runs available() for every host "
          "(round 24: trusting stored a + b passed with an expired "
          "session or clearance)",
          "hasFurAffinitySession" not in unavailable_src
          and "client.accounts.available()" in unavailable_src
          and "isFurAffinityHost(client.identity.host)"
          not in unavailable_src)

    # --- round 16: three-mode drawer shell (viewer / creator /
    # characters) ---
    # The mode is a persisted enum setting (stored by name, so
    # adding modes later never moves a saved value); the drawer
    # shows one mode's menu at a time; creator sections with no
    # implementation yet are placeholder pages, except Submit,
    # which is the real Upload page on route /upload.
    mode_src = (root / "lib/app/data/drawer_mode.dart").read_text()
    settings_src = (root / "lib/settings/data/settings.dart").read_text()
    drawer_src = (root / "lib/user/widget/drawer.dart").read_text()
    studio_src = (root / "lib/studio/widget/placeholder.dart").read_text()
    shared_nav_src = (root / "lib/shared/widget/navigation.dart").read_text()
    check("source: DrawerMode has viewer/creator/characters",
          all(f"  {m}," in mode_src
              for m in ("viewer", "creator", "characters")))
    check("source: drawerMode is a persisted enum setting defaulting "
          "to viewer",
          "createEnumSetting" in settings_src
          and "key: 'drawerMode'" in settings_src
          and "initialValue: DrawerMode.viewer" in settings_src
          and "values: DrawerMode.values" in settings_src)
    check("source: mode switcher has image/brush/paw icons under the "
          "profile and refreshes the drawer on tap",
          "DrawerModeSwitcher" in drawer_src
          and "Icons.image" in mode_src
          and "Icons.brush" in mode_src
          and "Icons.pets" in mode_src
          and "drawerMode.value = value" in drawer_src
          and ".refresh()" in drawer_src)
    check("source: viewer menu is the current drawer (7 viewer-only, "
          "1 viewer-or-creator entry — /timeline; /search is per-mode "
          "since round 24; /wiki joined in Part C)",
          nav_src.count("visible: _visibleInViewer,") == 7
          and nav_src.count("visible: _visibleInViewerOrCreator,") == 1)
    check("source: creator menu has 14 creator-only entries "
          "(Journal went global in round 25; Materials is creator-only, "
          "YCH joined in round 24), "
          "characters has 3 (Characters + Stories + Lore/Wiki, round 25) "
          "and feeds has 13 "
          "(Feeds + 7 categories + Wiki + Favorites + History, round 25; "
          "Saved joined in Part C; New Submissions joined in build 3 "
          "part 3, replacing the Timeline in feeds mode)",
          nav_src.count("visible: _visibleInCreator,") == 14
          and nav_src.count("visible: _visibleInCharacters,") == 3
          and nav_src.count("visible: _visibleInFeeds,") == 13)
    # Round 18 replaced the creator placeholders with real pages
    # (see the round-18 checks below); the routes and Submit are
    # unchanged.
    check("source: creator entries are real pages except Submit, "
          "which is the real Upload page",
          all(p in nav_src for p in (
              "'/commissions'", "'/artworks'", "'/art-trades'",
              "'/fan-arts'", "'/requests'", "'/projects'",
              "'/custom-templates'", "'/calculator'", "'/references'",
              "'/finished'", "'/unfinished'", "'/journal'",
              "'/characters'"))
          and "StudioPlaceholderPage" not in nav_src
          and "name: 'Submit'" in nav_src
          and "'/upload'" in nav_src
          and "UploadPage" in nav_src)
    check("source: placeholder page renders a title and a "
          "description under an app bar",
          "class StudioPlaceholderPage" in studio_src
          and "DefaultAppBar" in studio_src
          and "title" in studio_src
          and "description" in studio_src)
    check("source: drawer controller can be refreshed after a mode "
          "change",
          "void refresh() => notifyListeners();" in shared_nav_src)

    # --- round 17: character gallery (OCs, fursonas, ponysonas) ---
    # Characters live in the same app database (raw SQL table, no
    # codegen); tags sync from a publication link on Philomena,
    # e621-family or FurAffinity; the /characters route is the real
    # gallery page now, not the placeholder.
    storage_src = (root / "lib/app/data/storage.dart").read_text()
    character_src = (root / "lib/studio/data/character.dart").read_text()
    repo_src = (root / "lib/studio/data/repository.dart").read_text()
    tagsync_src = (root / "lib/studio/data/tag_sync.dart").read_text()
    fa_src = (root / "lib/post/data/furaffinity.dart").read_text()
    gallery_src = (root / "lib/studio/widget/gallery.dart").read_text()
    editor_src = (root / "lib/studio/widget/editor.dart").read_text()
    check("source: characters table is raw SQL in the app database "
          "(schema v23, created on fresh installs and upgrades)",
          "int get schemaVersion => 25" in storage_src
          and "charactersTableSql" in storage_src
          and "CREATE TABLE IF NOT EXISTS characters_table" in storage_src
          and "if (from < 10)" in storage_src)
    check("source: character model has the full profile (type, "
          "species, stories, lore, wishes, values, skills, gender "
          "identity, sexuality, pronouns, images, tags)",
          all(field in character_src for field in (
              "enum CharacterType", "oc('OC')", "fursona('Fursona')",
              "ponysona('Ponysona')", "final String stories",
              "final String lore", "final String wishes",
              "final String values", "final String skills",
              "final String genderIdentity", "final String sexuality",
              "final String pronouns", "final List<CharacterImage> images",
              "final List<String> tags", "final String? tagSource",
              "final String? tagLink"))
          and "CharacterImage.fromJson" in character_src
          and "StudioCharacter.fromRow" in character_src)
    check("source: character repository is raw SQL with a version "
          "notifier for rebuilds",
          "class CharacterRepository" in repo_src
          and "customSelect" in repo_src
          and "customStatement" in repo_src
          and "ValueNotifier<int> version" in repo_src
          and "Future<int> insert" in repo_src
          and "Future<void> update" in repo_src
          and "Future<void> delete" in repo_src
          and "storeLocalImage" in repo_src)
    check("source: tag sync covers Philomena, e621-family and "
          "FurAffinity links, with a public FA keywords parser",
          "parseCharacterPublicationLink" in tagsync_src
          and "/api/v1/json/images/" in tagsync_src
          and "/posts/" in tagsync_src and ".json" in tagsync_src
          and "furAffinitySubmissionTagsFromHtml" in tagsync_src
          and "furAffinitySubmissionTagsFromHtml" in fa_src
          and "class CharacterTagSyncException" in tagsync_src)
    check("source: /characters is the real gallery page (grid, "
          "filters, add/edit/detail), not the placeholder",
          "builder: (context) => const CharactersPage()" in nav_src
          and "class CharactersPage" in gallery_src
          and "CharacterEditorPage" in gallery_src
          and "CharacterDetailPage" in gallery_src
          and "ChoiceChip" in gallery_src
          and "class CharacterEditorPage" in editor_src
          and "Sync tags from link" in editor_src
          and "TagInput" in editor_src)
    for link, expected in {
        "https://derpibooru.org/images/3942193":
            ("derpibooru.org", "philomena", 3942193),
        "https://www.tantabus.ai/images/123?filter_id=2":
            ("tantabus.ai", "philomena", 123),
        "https://e621.net/posts/1234567":
            ("e621.net", "e621", 1234567),
        "https://blep.art/posts/99": ("blep.art", "e621", 99),
        "https://www.furaffinity.net/view/4483888/":
            ("furaffinity.net", "furaffinity", 4483888),
    }.items():
        check(f"link parser {link} -> {expected}",
              parse_character_publication_link(link) == expected,
              str(parse_character_publication_link(link)))
    for link in ("", "not a link",
                 "https://derpibooru.org/images/abc",
                 "https://derpibooru.org/tags/wolf",
                 "https://example.com/view/123"):
        check(f"link parser rejects {link!r}",
              parse_character_publication_link(link) is None)
    check("e621 tags flatten de-duplicates across categories",
          flatten_e621_post_tags({
              "tags": {"general": ["wolf", "male"],
                       "artist": ["okamiarata"],
                       "character": ["wolf"]},
          }) == ["wolf", "male", "okamiarata"]
          and flatten_e621_post_tags({"id": 1}) == [])

    # --- round 18: creator sections (Requests, Projects,
    # References, Journal, Finished, Commissions, Artworks, Tasks,
    # History) ---
    # All local: six raw-SQL tables in the same app database, one
    # repository with a shared (static) version notifier and an
    # activity log; the creator drawer entries are real pages now,
    # and /tasks + /history branch on the drawer mode (studio
    # pages in creator mode, download jobs / browsing history in
    # the other modes).
    work_src = (root / "lib/studio/data/work.dart").read_text()
    reference_src = (root / "lib/studio/data/reference.dart").read_text()
    note_src = (root / "lib/studio/data/note.dart").read_text()
    published_src = (root / "lib/studio/data/published.dart").read_text()
    task_src = (root / "lib/studio/data/studio_task.dart").read_text()
    activity_src = (root / "lib/studio/data/activity.dart").read_text()
    studio_repo_src = (
        root / "lib/studio/data/studio_repository.dart").read_text()
    works_src = (root / "lib/studio/widget/works.dart").read_text()
    references_src = (root / "lib/studio/widget/references.dart").read_text()
    notes_src = (root / "lib/studio/widget/notes.dart").read_text()
    finished_src = (root / "lib/studio/widget/finished.dart").read_text()
    published_page_src = (root / "lib/studio/widget/published.dart").read_text()
    tasks_page_src = (root / "lib/studio/widget/tasks.dart").read_text()
    history_page_src = (root / "lib/studio/widget/history.dart").read_text()
    check("source: studio tables are raw SQL in the app database "
          "(schema v12, created on fresh installs and upgrades)",
          "studioTablesSql" in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_works_table" in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_references_table"
          in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_notes_table" in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_published_table"
          in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_tasks_table" in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_history_table" in storage_src
          and "if (from < 11)" in storage_src)
    check("source: work model has kind, requester, description, "
          "tags, urgency, technique, due date and status (done = "
          "finished)",
          "enum StudioWorkKind" in work_src
          and "request('Commission request')" in work_src
          and "trade('Art trade')" in work_src
          and "project('Project')" in work_src
          and "enum StudioWorkStatus" in work_src
          and "done('Done')" in work_src
          and "delivered('Delivered')" in work_src
          and "enum StudioWorkUrgency" in work_src
          and "final String requester" in work_src
          and "final DateTime? dueDate" in work_src
          and "bool get isFinished" in work_src
          and "bool dueOn" in work_src)
    check("source: reference/note/published-mark/task/activity "
          "models exist with their fields",
          "enum StudioReferenceKind" in reference_src
          and "final int? workId" in reference_src
          and "class StudioNote" in note_src
          and "final int? workId" in note_src
          and "enum PublishedWorkKind" in published_src
          and "commission('Commission')" in published_src
          and "class PublishedWorkMark" in published_src
          and "final String host" in published_src
          and "final int postId" in published_src
          and "final DateTime? reminderAt" in task_src
          and "bool get isReminderDue" in task_src
          and "class StudioActivity" in activity_src
          and "final String action" in activity_src
          and "final String section" in activity_src)
    check("source: studio repository covers all six tables, "
          "shares one static version notifier and logs activity",
          "class StudioRepository" in studio_repo_src
          and "static final ValueNotifier<int> version" in studio_repo_src
          and "Future<int> insertWork" in studio_repo_src
          and "finishedWorks" in studio_repo_src
          and "setWorkStatus" in studio_repo_src
          and "deleteWork" in studio_repo_src
          and "insertReference" in studio_repo_src
          and "storeLocalReference" in studio_repo_src
          and "insertNote" in studio_repo_src
          and "setMark" in studio_repo_src
          and "clearMark" in studio_repo_src
          and "allMarks" in studio_repo_src
          and "insertTask" in studio_repo_src
          and "setTaskDone" in studio_repo_src
          and "allActivity" in studio_repo_src
          and "clearActivity" in studio_repo_src
          and "_log(" in studio_repo_src)
    check("source: creator drawer entries are real pages (works, "
          "references, notes, finished, published, tasks, history)",
          "PublishedWorksPage(kind: PublishedWorkKind.commission)"
          in nav_src
          and "PublishedWorksPage(kind: PublishedWorkKind.artwork)"
          in nav_src
          and "WorksPage(" in nav_src
          and "StudioWorkKind.project" in nav_src
          and "const ReferencesPage()" in nav_src
          and "const FinishedPage()" in nav_src
          and "const JournalPage()" in nav_src
          and "const StudioTasksPage()" in nav_src
          and "const StudioHistoryPage()" in nav_src
          and "StudioPlaceholderPage" not in nav_src)
    check("source: /tasks and /history branch on the drawer mode "
          "(studio pages in creator mode, character tasks in "
          "characters mode, existing pages elsewhere)",
          "DrawerMode.creator" in nav_src
          and "DrawerMode.creator => const StudioTasksPage()" in nav_src
          and "DrawerMode.characters => const CharacterTasksPage()"
          in nav_src
          and "_ => const TasksPage()" in nav_src
          and "? const StudioHistoryPage()" in nav_src
          and ": const HistoriesPage()" in nav_src)
    check("source: published-works page lists the user's uploads "
          "via the uploader search with a cycling mark badge",
          "uploaderSearchTag(host, username)" in published_page_src
          and "order:id_desc" in published_page_src
          and "class PublishedWorksPage" in published_page_src
          and "PostPageQueryBuilder" in published_page_src
          and "PostParamsController" in published_page_src
          and "_MarkBadge" in published_page_src
          and "Icons.handshake" in published_page_src
          and "Icons.palette" in published_page_src
          and "ChoiceChip" in published_page_src)
    check("source: works pages have list/detail/editor with status "
          "actions, linked references and notes, and Submit",
          "class WorksPage" in works_src
          and "class WorkDetailPage" in works_src
          and "class WorkEditorPage" in works_src
          and "Mark done" in works_src
          and "Mark delivered" in works_src
          and "Mark published" in works_src
          and "UploadPage(work: work)" in works_src
          and "TagInput" in works_src
          and "showDatePicker" in works_src)
    check("source: finished page lists done works with Submit / "
          "delivered / published actions",
          "class FinishedPage" in finished_src
          and "finishedWorks" in finished_src
          and "UploadPage(work: work)" in finished_src
          and "Mark delivered" in finished_src)
    check("source: references and notes pages link items to works",
          "class ReferencesPage" in references_src
          and "class ReferenceEditorPage" in references_src
          and "Linked work" in references_src
          and "class JournalPage" in notes_src
          and "class NoteEditorPage" in notes_src
          and "Linked work" in notes_src)
    check("source: tasks page has a month calendar, due items, "
          "manual tasks and in-app reminders",
          "class StudioTasksPage" in tasks_page_src
          and "class StudioTaskEditorPage" in tasks_page_src
          and "Reminders due" in tasks_page_src
          and "isReminderDue" in tasks_page_src
          and "showTimePicker" in tasks_page_src
          and "class StudioHistoryPage" in history_page_src
          and "Clear history" in history_page_src)

    # --- round 19: character gallery refresh fix (found while
    # building phase 3) — the character repository's version
    # notifier was per-instance, so an edit made in the editor
    # never refreshed the gallery behind it. It is static now,
    # like the studio repository's, and the gallery/detail pages
    # listen to the shared notifier. ---
    char_repo_src = (root / "lib/studio/data/repository.dart").read_text()
    char_gallery_src = (root / "lib/studio/widget/gallery.dart").read_text()
    char_detail_src = (root / "lib/studio/widget/detail.dart").read_text()
    check("source: character repository shares one static version "
          "notifier, and gallery/detail listen to it",
          "static final ValueNotifier<int> version" in char_repo_src
          and "CharacterRepository.version.addListener" in char_gallery_src
          and "CharacterRepository.version" in char_detail_src
          and "_repository.version" not in char_gallery_src
          and "_repository.version" not in char_detail_src)

    # --- round 20: manual upload to e621/e926 and blep.art ---
    # The upload endpoint is POST /uploads.json (multipart), the
    # same Danbooru contract on both sites (verified against
    # PostyBirb's e621 implementation and both sites' own /help/api
    # pages, read live): login + api_key fields, upload[file],
    # upload[tag_string] space-joined, upload[rating] s/q/e,
    # upload[description], upload[source] (%0A-joined, max 10),
    # upload[parent_id]. Success is {"success": true, "location",
    # "post_id"}; a duplicate is HTTP 412 with reason "duplicate"
    # and the original post's location. Auth is the username + API
    # key the account already stores as a Basic header. Policy:
    # manual uploads only, one file at a time — no scheduling, no
    # queue and no auto-posting anywhere.
    danbooru_src = (root / "lib/shared/data/danbooru.dart").read_text()
    check("source: Danbooru upload hosts are e621, e926 and blep.art, "
          "with e926 recognised as SFW-only",
          "isDanbooruUploadHost" in danbooru_src
          and "'e621.net', 'e926.net', 'blep.art'" in danbooru_src
          and "isE926Host" in danbooru_src
          and "isDanbooruUploadHost" in upload_client_src
          and "isE926Host" in upload_page_src)
    check("source: Danbooru upload posts to /uploads.json with the "
          "PostyBirb fields",
          "'/uploads.json'" in upload_client_src
          and "'login': username" in upload_client_src
          and "'api_key': apiKey" in upload_client_src
          and "'upload[tag_string]': tags.join(' ')" in upload_client_src
          and "'upload[file]': file" in upload_client_src
          and "'upload[rating]': rating" in upload_client_src
          and "'upload[description]': description" in upload_client_src
          and "'upload[source]': cappedSources.join('%0A')"
          in upload_client_src
          and "'upload[parent_id]': ''" in upload_client_src
          and "danbooruUploadMaxSources" in upload_client_src
          and "parseBasicAuth" in upload_client_src)
    check("source: Danbooru upload validates file type and "
          "per-type size, tags and the e926 rating guard",
          "danbooruUploadAllowedExtensions" in upload_client_src
          and "'apng'" in upload_client_src
          and "'mp4'" in upload_client_src
          and "danbooruUploadMaxFileSizeBytes" in upload_client_src
          and "20 * 1024 * 1024" in upload_client_src
          and "danbooruUploadMinTags" in upload_client_src
          and "parseDanbooruUploadTags" in upload_client_src
          and "danbooruUploadTagsWithoutRating" in upload_client_src
          and "danbooruRatingLetter" in upload_client_src
          and "validateDanbooruUploadFile" in upload_client_src
          and "validateDanbooruUploadTags" in upload_client_src
          and "e926 only allows safe uploads" in upload_page_src)
    check("source: Danbooru errors are parsed like PostyBirb's "
          "getApiError (401/403/422/429, duplicate 412 with the "
          "original post)",
          "danbooruUploadErrorMessage" in upload_client_src
          and "danbooruDuplicateUrl" in upload_client_src
          and "statusCode == 401" in upload_client_src
          and "statusCode == 422" in upload_client_src
          and "body['reason'] == 'duplicate'" in upload_client_src
          and "DanbooruUploadException" in upload_client_src
          and "duplicateUrl" in upload_client_src
          and "View original" in upload_page_src)
    check("source: upload page offers Danbooru accounts with a "
          "Basic-auth API key, paces uploads 5 seconds apart, and "
          "has no scheduling or queue code",
          "parseBasicAuth" in upload_page_src
          and "HttpHeaders.authorizationHeader" in upload_page_src
          and "Duration(seconds: 5)" in upload_page_src
          and "uploadDanbooru" in upload_page_src
          and "DanbooruUploadResult" in upload_client_src
          and "scheduleUpload" not in upload_client_src
          and "UploadQueue" not in upload_client_src
          and "enqueue" not in upload_client_src)
    check("source: Danbooru upload tests cover the fields, "
          "validation and errors",
          (root / "test/upload/data/client_test.dart").exists()
          and "upload[tag_string]" in
          (root / "test/upload/data/client_test.dart").read_text()
          and "DanbooruUploadException" in
          (root / "test/upload/data/client_test.dart").read_text()
          and "danbooruRatingLetter" in
          (root / "test/upload/data/client_test.dart").read_text())

    # --- round 21: manual upload to FurAffinity ---
    # FA has no upload API: it is a three-step scraped web form
    # (PostyBirb's fur-affinity implementation, re-verified):
    # GET /submit/ -> key from #upload_form (fallback #myform);
    # POST /submit/upload multipart (key, submission_type
    # 'submission', submission file); scrape the second key from
    # #myform; POST /submit/finalize urlencoded (key, title max 60,
    # message, keywords space-joined max 500, rating 0 general /
    # 2 mature / 1 adult, atype = theme, species, gender, cat,
    # folder_ids[], scrap '1', lock_comments 'on'). Success is a
    # redirect URL containing ?upload-successful. Auth is the a+b
    # session cookies; the account needs 11+ gallery submissions
    # or the form answers CAPTCHA. Max file 10 MB, images only.
    # Dio only, no hidden-WebView fallback (a file cannot cross
    # the JS bridge as base64, and a file input cannot be filled
    # from JavaScript) — when a step is challenged, the error
    # points at re-running the website sign-in. Policy: manual
    # uploads only, one file at a time — no scheduling, no queue
    # and no auto-posting anywhere.
    fa_upload_src = (root / "lib/upload/data/furaffinity.dart").read_text()
    check("source: FurAffinity upload data has the option lists, "
          "caps and parsers from PostyBirb's model",
          "furAffinityUploadCategories" in fa_upload_src
          and "furAffinityUploadThemes" in fa_upload_src
          and "furAffinityUploadSpecies" in fa_upload_src
          and "furAffinityUploadGenders" in fa_upload_src
          and "furAffinityUploadMaxFileSizeBytes = 10 * 1024 * 1024"
          in fa_upload_src
          and "furAffinityUploadMaxTitleLength = 60" in fa_upload_src
          and "furAffinityUploadMaxKeywordsLength = 500" in fa_upload_src
          and "furAffinityUploadMinKeywords = 3" in fa_upload_src
          and "furAffinityRatingValue" in fa_upload_src
          and "validateFurAffinityUploadFile" in fa_upload_src
          and "validateFurAffinityUploadTitle" in fa_upload_src
          and "validateFurAffinityUploadKeywords" in fa_upload_src
          and "furAffinityUploadKeyFromHtml" in fa_upload_src
          and "furAffinityUploadFloodSeconds" in fa_upload_src
          and "furAffinityUploadPageError" in fa_upload_src
          and "furAffinityFoldersFromHtml" in fa_upload_src)
    check("source: FurAffinity upload runs PostyBirb's three "
          "steps over Dio with the session cookies",
          "'/submit/'" in upload_client_src
          and "'/submit/upload'" in upload_client_src
          and "'submission_type': 'submission'" in upload_client_src
          and "'/submit/finalize'" in upload_client_src
          and "'?upload-successful'" in upload_client_src
          and "'atype': theme" in upload_client_src
          and "'cat': category" in upload_client_src
          and "'folder_ids%5B%5D=$" in upload_client_src
          and "hasFurAffinitySession" in upload_client_src
          and "isCloudflareChallenge" in upload_client_src
          and "isFurAffinityChallengeHtml" in upload_client_src
          and "furAffinityChallengeHelp" in upload_client_src
          and "FurAffinityUploadResult" in upload_client_src
          and "FurAffinityUploadException" in upload_client_src
          and "fetchFurAffinityFolders" in upload_client_src
          and "'/controls/submissions'" in upload_client_src)
    check("source: FurAffinity upload has no hidden-WebView "
          "fallback (a file cannot cross the JS bridge)",
          "FurAffinityWebExecutor" not in upload_client_src
          and "FurAffinityWebExecutor" not in upload_page_src)
    check("source: upload page offers FurAffinity accounts with "
          "a session, shows the FA form, and paces FA uploads "
          "70 seconds apart, with no scheduling or queue code",
          "hasFurAffinitySession" in upload_page_src
          and "uploadFurAffinity" in upload_page_src
          and "FurAffinityUploadException" in upload_page_src
          and "Duration(seconds: 70)" in upload_page_src
          and "FurAffinity details" in upload_page_src
          and "furAffinityUploadMaxTitleLength" in upload_page_src
          and "furAffinityUploadCategories" in upload_page_src
          and "furAffinityUploadThemes" in upload_page_src
          and "furAffinityUploadSpecies" in upload_page_src
          and "furAffinityUploadGenders" in upload_page_src
          and "Upload to scraps" in upload_page_src
          and "Lock comments" in upload_page_src
          and "MultiSelectFormField<FurAffinityFolder>" in upload_page_src
          and "_loadFurAffinityFolders" in upload_page_src
          and "scheduleUpload" not in upload_page_src
          and "UploadQueue" not in upload_page_src
          and "enqueue" not in upload_page_src)
    check("source: FurAffinity upload tests cover the three-step "
          "flow, validation and errors",
          "runs the FurAffinity three-step upload" in
          (root / "test/upload/data/client_test.dart").read_text()
          and "furAffinityRatingValue" in
          (root / "test/upload/data/client_test.dart").read_text()
          and "furAffinityUploadKeyFromHtml" in
          (root / "test/upload/data/client_test.dart").read_text()
          and "furAffinityFoldersFromHtml" in
          (root / "test/upload/data/client_test.dart").read_text()
          and "FurAffinityUploadException" in
          (root / "test/upload/data/client_test.dart").read_text())

    # --- round 22: creator data layer — manual published works,
    # upload drafts (saved / scheduled), work links, reference
    # categories + video kind, published URLs on works, and the
    # link helpers. The widget wave below builds on these models
    # (mode icons, reference categories UI, work linking,
    # Unfinished + Finished split); scheduling is in-app only —
    # a draft stores scheduledAt, nothing runs in the background. ---
    def _round22_bare_host(host: str) -> str:
        name = host.strip().lower()
        parsed = urllib.parse.urlparse(name)
        if parsed.netloc:
            name = parsed.netloc
        else:
            name = name.split("/")[0]
        if name.startswith("www."):
            name = name[4:]
        return name

    def round22_uploader_search_tag(host: str, username: str) -> str:
        # Mirrors uploaderSearchTag in lib/studio/data/links.dart:
        # Danbooru-family hosts search by user:, every other host
        # keeps uploader: (Philomena verified live: 11 posts on
        # Derpibooru; FA keeps it too — its adapter translates it
        # to @username).
        if _round22_bare_host(host) in {"e621.net", "e926.net",
                                        "blep.art"}:
            return f"user:{username}"
        return f"uploader:{username}"

    _ROUND22_PHILOMENA = {"derpibooru.org", "furbooru.org",
                          "ponybooru.org", "tantabus.ai"}
    _ROUND22_E621 = {"e621.net", "e926.net", "blep.art"}

    def round22_parse_published_post_url(url: str):
        # Mirrors parsePublishedPostUrl in lib/studio/data/links.dart.
        uri = urllib.parse.urlparse(url.strip())
        if not uri.hostname:
            return None
        if uri.scheme not in ("http", "https"):
            return None
        host = _round22_bare_host(uri.hostname)
        segments = [s for s in uri.path.split("/") if s]
        if len(segments) < 2:
            return None
        try:
            post_id = int(segments[1])
        except ValueError:
            return None
        if host in _ROUND22_PHILOMENA and segments[0] == "images":
            return (host, post_id, f"https://{host}/images/{post_id}")
        if host in _ROUND22_E621 and segments[0] == "posts":
            return (host, post_id, f"https://{host}/posts/{post_id}")
        if host == "furaffinity.net" and segments[0] == "view":
            return (host, post_id, f"https://{host}/view/{post_id}")
        return None

    def round22_is_youtube_url(url: str) -> bool:
        # Mirrors isYouTubeUrl in lib/studio/data/links.dart.
        uri = urllib.parse.urlparse(url.strip())
        if not uri.hostname:
            return False
        host = uri.hostname.lower()
        segments = [s for s in uri.path.split("/") if s]
        if host == "youtu.be":
            return bool(segments)
        if host in ("youtube.com", "www.youtube.com",
                    "music.youtube.com"):
            if segments and segments[0] == "shorts":
                return len(segments) >= 2
            query = urllib.parse.parse_qs(uri.query)
            return uri.path == "/watch" and bool(query.get("v", [""])[0])
        return False

    def round22_manual_published_url(host: str, post_id: int) -> str:
        # Mirrors manualPublishedUrl in lib/studio/data/links.dart.
        bare = _round22_bare_host(host)
        if not bare:
            return ""
        if bare in _ROUND22_PHILOMENA:
            return f"https://{bare}/images/{post_id}"
        if bare in _ROUND22_E621:
            return f"https://{bare}/posts/{post_id}"
        if bare == "furaffinity.net":
            return f"https://{bare}/view/{post_id}"
        return f"https://{bare}/"

    check("round22: uploader tag is user: on Danbooru hosts, "
          "uploader: elsewhere",
          round22_uploader_search_tag("e621.net", "okamiarata")
          == "user:okamiarata"
          and round22_uploader_search_tag("e926.net", "okamiarata")
          == "user:okamiarata"
          and round22_uploader_search_tag("blep.art", "okamiarata")
          == "user:okamiarata"
          and round22_uploader_search_tag("https://e621.net", "okamiarata")
          == "user:okamiarata"
          and round22_uploader_search_tag("derpibooru.org", "okamiarata")
          == "uploader:okamiarata"
          and round22_uploader_search_tag("furaffinity.net", "okamiarata")
          == "uploader:okamiarata")
    check("round22: published-post URL parser recognises every host",
          round22_parse_published_post_url(
              "https://derpibooru.org/images/3942193")
          == ("derpibooru.org", 3942193,
              "https://derpibooru.org/images/3942193")
          and round22_parse_published_post_url(
              "https://www.derpibooru.org/images/1/slug?x=1#frag")
          == ("derpibooru.org", 1, "https://derpibooru.org/images/1")
          and round22_parse_published_post_url(
              "https://tantabus.ai/images/9")
          == ("tantabus.ai", 9, "https://tantabus.ai/images/9")
          and round22_parse_published_post_url(
              "https://e621.net/posts/123")
          == ("e621.net", 123, "https://e621.net/posts/123")
          and round22_parse_published_post_url(
              "https://blep.art/posts/125")
          == ("blep.art", 125, "https://blep.art/posts/125")
          and round22_parse_published_post_url(
              "https://furaffinity.net/view/456789/")
          == ("furaffinity.net", 456789,
              "https://furaffinity.net/view/456789"))
    check("round22: published-post URL parser rejects non-posts",
          round22_parse_published_post_url(
              "https://derpibooru.org/images/abc") is None
          and round22_parse_published_post_url(
              "https://example.com/images/1") is None
          and round22_parse_published_post_url(
              "https://e621.net/images/1") is None
          and round22_parse_published_post_url("") is None
          and round22_parse_published_post_url(
              "ftp://e621.net/posts/1") is None)
    check("round22: manual published URL per host, unknown host falls "
          "back to the host root",
          round22_manual_published_url("derpibooru.org", 1)
          == "https://derpibooru.org/images/1"
          and round22_manual_published_url("e621.net", 3)
          == "https://e621.net/posts/3"
          and round22_manual_published_url("furaffinity.net", 5)
          == "https://furaffinity.net/view/5"
          and round22_manual_published_url("example.com", 6)
          == "https://example.com/")
    check("round22: YouTube detection covers watch/shorts/music",
          round22_is_youtube_url("https://www.youtube.com/watch?v=abc")
          and round22_is_youtube_url(
              "https://music.youtube.com/watch?v=abc")
          and round22_is_youtube_url("https://youtu.be/abc")
          and round22_is_youtube_url(
              "https://www.youtube.com/shorts/abc")
          and not round22_is_youtube_url("https://youtube.com/watch")
          and not round22_is_youtube_url("https://vimeo.com/123")
          and not round22_is_youtube_url(
              "https://example.com/watch?v=abc"))

    manual_src = (root / "lib/studio/data/manual_published.dart").read_text()
    draft_src = (root / "lib/studio/data/draft.dart").read_text()
    work_link_src = (root / "lib/studio/data/work_link.dart").read_text()
    links_src = (root / "lib/studio/data/links.dart").read_text()
    check("source: schema v15 adds the manual, drafts and work-links "
          "tables plus the reference and work columns",
          "schemaVersion => 25" in storage_src
          and "studioTablesV12Sql" in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_manual_published_table"
          in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_drafts_table"
          in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_work_links_table"
          in storage_src
          and "ALTER TABLE studio_references_table ADD COLUMN "
              "category_type" in storage_src
          and "ALTER TABLE studio_references_table ADD COLUMN "
              "category_value" in storage_src
          and "ALTER TABLE studio_works_table ADD COLUMN published_urls"
          in storage_src
          and "if (from < 12)" in storage_src)
    check("source: PublishedWorkKind gains artTrade, StudioReference "
          "gains video and categories, StudioWork gains publishedUrls",
          "artTrade('Art Trade')" in published_src
          and "video('Video')" in reference_src
          and "enum StudioReferenceCategory" in reference_src
          and "work('Work')" in reference_src
          and "tag('Tag')" in reference_src
          and "custom('Custom')" in reference_src
          and "final StudioReferenceCategory categoryType" in reference_src
          and "final String categoryValue" in reference_src
          and "final List<String> publishedUrls" in work_src)
    check("source: manual, draft and work-link models exist with "
          "their fields",
          "class ManualPublishedWork" in manual_src
          and "final String? localFile" in manual_src
          and "final String? thumbnailUrl" in manual_src
          and "class UploadDraft" in draft_src
          and "final List<int> targetIds" in draft_src
          and "final DateTime? scheduledAt" in draft_src
          and "final String faCategory" in draft_src
          and "final String faTheme" in draft_src
          and "final String faSpecies" in draft_src
          and "final String faGender" in draft_src
          and "final bool faScrap" in draft_src
          and "final bool faLockComments" in draft_src
          and "final List<String> faFolderIds" in draft_src
          and "final int? workId" in draft_src
          and "class StudioWorkLink" in work_link_src
          and "final int workId" in work_link_src)
    check("source: link helpers use the Danbooru host check and the "
          "per-host post shapes",
          "uploaderSearchTag" in links_src
          and "isDanbooruUploadHost(host)" in links_src
          and "'user:$username'" in links_src
          and "'uploader:$username'" in links_src
          and "parsePublishedPostUrl" in links_src
          and "manualPublishedUrl" in links_src
          and "isYouTubeUrl" in links_src
          and "music.youtube.com" in links_src)
    check("source: studio repository covers manual entries, drafts "
          "and work links, with due drafts and the published-URL "
          "helpers",
          "Future<int> insertManualPublished" in studio_repo_src
          and "updateManualPublished" in studio_repo_src
          and "deleteManualPublished" in studio_repo_src
          and "allManualPublished" in studio_repo_src
          and "getManualPublished" in studio_repo_src
          and "storeLocalManualFile" in studio_repo_src
          and "localManualFile" in studio_repo_src
          and "deleteLocalManualFile" in studio_repo_src
          and "Future<int> insertDraft" in studio_repo_src
          and "updateDraft" in studio_repo_src
          and "deleteDraft" in studio_repo_src
          and "allDrafts" in studio_repo_src
          and "getDraft" in studio_repo_src
          and "dueDrafts" in studio_repo_src
          and "storeLocalDraftFile" in studio_repo_src
          and "localDraftFile" in studio_repo_src
          and "deleteLocalDraftFile" in studio_repo_src
          and "Future<int> insertWorkLink" in studio_repo_src
          and "deleteWorkLink" in studio_repo_src
          and "allWorkLinks" in studio_repo_src
          and "setWorkPublishedUrls" in studio_repo_src
          and "markWorkPublished" in studio_repo_src
          and "UPDATE studio_drafts_table SET work_id = NULL"
          in studio_repo_src
          and "DELETE FROM studio_work_links_table" in studio_repo_src
          and "'manual'" in studio_repo_src
          and "'draft'" in studio_repo_src
          and "'work-link'" in studio_repo_src)
    check("source: round 22 tests cover the models, repository, "
          "helpers and the v11 to v12 migration",
          (root / "test/studio/data/round22_test.dart").exists()
          and "dueDrafts" in
          (root / "test/studio/data/round22_test.dart").read_text()
          and "markWorkPublished" in
          (root / "test/studio/data/round22_test.dart").read_text()
          and "parsePublishedPostUrl" in
          (root / "test/studio/data/round22_test.dart").read_text()
          and "studioTablesV12Sql" in
          (root / "test/studio/data/round22_test.dart").read_text())

    # --- round 22 item 10: Request price / Project budget, Custom
    # Requests templates and the price calculator. Source checks
    # only; the behaviour needs a real device (see PHILOMENA.md).
    item10_work_src = (root / "lib/studio/data/work.dart").read_text()
    item10_storage_src = (root / "lib/app/data/storage.dart").read_text()
    template_src = (root / "lib/studio/data/template.dart").read_text()
    quote_src = (root / "lib/studio/data/quote.dart").read_text()
    templates_widget_src = (
        root / "lib/studio/widget/templates.dart"
    ).read_text()
    calculator_widget_src = (
        root / "lib/studio/widget/calculator.dart"
    ).read_text()
    pricing_test_src = (
        root / "test/studio/data/round22_pricing_test.dart"
    ).read_text()
    check("source: round 22 item 10 — Request price and Project "
          "budget live on StudioWork, linked to a template",
          "final double? price;" in item10_work_src
          and "final double? budget;" in item10_work_src
          and "final int? templateId;" in item10_work_src
          and "studioTablesV13Sql" in item10_storage_src
          and "CREATE TABLE IF NOT EXISTS studio_templates_table"
          in item10_storage_src
          and "CREATE TABLE IF NOT EXISTS studio_quotes_table"
          in item10_storage_src
          and "if (from < 13)" in item10_storage_src)
    check("source: round 22 item 10 — Custom Requests templates "
          "cover the 14 commission types, cost editable, medium "
          "digital/traditional, no hard-coded prices",
          "halfBody('Half-Body (Middlebody)')" in template_src
          and "animatedIcon('Animated Icon')" in template_src
          and "characterDesign('Custom Character Design')" in template_src
          and "this.cost = 0" in template_src
          and "StudioTemplateMedium.digital" in template_src
          and "Use as new Request" in templates_widget_src
          and "Use as new Project" in templates_widget_src)
    check("source: round 22 item 10 — the quote totals base + "
          "services + materials + rush + shipping, rush flat or "
          "percent, currency a plain label",
          "double get total => subtotal + rushAmount + shipping;"
          in quote_src
          and "double get rushAmount" in quote_src
          and "bool get isProject" in quote_src
          and "String formatAmount(double amount, String currency)"
          in quote_src
          and "currency = 'USD'" in quote_src
          and "_attach()" in calculator_widget_src
          and "'% of subtotal'" in calculator_widget_src
          and "formatCurrencyAmount(quote.subtotal, quote.currency)"
          in calculator_widget_src)
    check("source: round 22 item 10 — the work editor shows Price "
          "for requests and Budget for projects, with a Calculate "
          "button",
          "formatCurrencyAmount(work.price!, work.currency?.code)"
          in works_src
          and "formatCurrencyAmount(work.budget!, work.currency?.code)"
          in works_src
          and "'Calculate budget'" in works_src
          and "'Calculate price'" in works_src)
    check("source: round 22 item 10 tests cover the template types, "
          "the quote math and the repository round-trips",
          (root / "test/studio/data/round22_pricing_test.dart").exists()
          and "StudioTemplateType" in pricing_test_src
          and "StudioQuote" in pricing_test_src
          and "expect(StudioTemplateType.values.length, 15)"
          in pricing_test_src)

    # --- round 22 published-works UI: the Commissions / Artworks /
    # Art Trades pages list every configured source at once (one
    # section per identity, each with its own client), the badge
    # is a categorize menu, and works can be added by hand (by post
    # URL or by file). Source checks only; the behaviour needs a
    # real device (see PHILOMENA.md).
    published_widget_src = (
        root / "lib/studio/widget/published.dart"
    ).read_text()
    published_widget_test_src = (
        root / "test/studio/widget/published_test.dart"
    ).read_text()
    check("source: round 22 published UI — the uploader search uses "
          "uploaderSearchTag, never a hardcoded uploader: tag",
          "publishedWorksSearchTags" in published_widget_src
          and "uploaderSearchTag(host, username)" in published_widget_src
          and "'uploader:$username" not in published_widget_src)
    check("source: round 22 published UI — Art Trades is a page and "
          "a filter of its own",
          "artTrade('Art Trades')" in published_widget_src
          and "'Art Trades'" in published_widget_src
          and "PublishedWorkFilter.fromKind" in published_widget_src
          and "PublishedWorkKind.artTrade => PublishedWorkFilter.artTrade"
          in published_widget_src)
    check("source: round 22 published UI — the badge is a categorize "
          "menu, not tap-to-cycle",
          "PopupMenuButton<_MarkMenuAction>" in published_widget_src
          and "Icons.swap_horiz" in published_widget_src
          and "_cycleMark" not in published_widget_src
          and "allowUncategorized" in published_widget_src)
    check("source: round 22 published UI — one section per identity "
          "with its own client, plus a Manual section",
          "_createClientForIdentity" in published_widget_src
          and "Provider<Client>.value" in published_widget_src
          and "isPublishedWorksHost" in published_widget_src
          and "TraitsClient(" in published_widget_src
          and "'Manual" in published_widget_src
          and "_ManualSection" in published_widget_src
          and "SliverMainAxisGroup" in published_widget_src)
    check("source: round 22 published UI — manual add by URL or "
          "file, with resolve, re-categorize and delete",
          "_AddManualDialog" in published_widget_src
          and "parsePublishedPostUrl" in published_widget_src
          and "storeLocalManualFile" in published_widget_src
          and "updateManualPublished" in published_widget_src
          and "deleteManualPublished" in published_widget_src
          and "FilePicker.platform.pickFiles" in published_widget_src
          and "manualTitleFromDescription" in published_widget_src
          and "manualPublishedFallbackTitle" in published_widget_src)
    check("source: round 22 published UI tests cover the search "
          "tags, the filters, the icons and the URL-parse to insert "
          "flow",
          (root / "test/studio/widget/published_test.dart").exists()
          and "publishedWorksSearchTags" in published_widget_test_src
          and "isPublishedWorksHost" in published_widget_test_src
          and "PublishedWorkFilter" in published_widget_test_src
          and "publishedWorkKindIcon" in published_widget_test_src
          and "parsePublishedPostUrl" in published_widget_test_src
          and "insertManualPublished" in published_widget_test_src)

    settings_src = (root / "lib/settings/data/settings.dart").read_text()
    check("source: round 22 published UI — Fan Arts is a fourth kind "
          "and page of its own",
          "fanArt('Fan Art')" in published_src
          and "fanArt('Fan Arts')" in published_widget_src
          and "'Fan Arts'" in published_widget_src
          and "PublishedWorkKind.fanArt => PublishedWorkFilter.fanArt"
          in published_widget_src
          and "Icons.favorite" in published_widget_src)
    check("source: round 22 published UI — marks and manual works "
          "carry an NSFW flag (schema v14, current v23)",
          "schemaVersion => 25" in storage_src
          and "studioTablesV14Sql" in storage_src
          and "ALTER TABLE studio_published_table ADD COLUMN nsfw"
          in storage_src
          and "ALTER TABLE studio_manual_published_table ADD COLUMN nsfw"
          in storage_src
          and "if (from < 14)" in storage_src
          and "final bool nsfw" in published_src
          and "Future<void> setMarkNsfw" in studio_repo_src
          and "allMarkDetails" in studio_repo_src)
    check("source: round 22 published UI — the NSFW flag is derived "
          "from the rating unless a mark overrides it, and the "
          "hide-NSFW switch filters every section",
          "effectivePublishedNsfw" in published_src
          and "publishedWorkShown" in published_src
          and "hideNsfwPublished" in settings_src
          and "hideNsfwPublished" in published_widget_src
          and "onToggleNsfw" in published_widget_src
          and "rating != Rating.s" in published_src)
    check("source: round 22 published UI — the badge menu lists six "
          "categories (YCH joined in round 24) plus a checkable NSFW row",
          "PopupMenuButton<_MarkMenuAction>" in published_widget_src
          and "toggleNsfw" in published_widget_src
          and "allowUncategorized" in published_widget_src
          and "_cycleMark" not in published_widget_src)

    # --- round 22 medium: every published work, request/project
    # and reference carries a nullable StudioMedium (digital /
    # traditional / mixed), filterable with medium chips. Source
    # checks only; the behaviour needs a real device (see
    # PHILOMENA.md).
    medium_src = (root / "lib/studio/data/medium.dart").read_text()
    repository_src = (
        root / "lib/studio/data/studio_repository.dart"
    ).read_text()
    works_widget_src = (root / "lib/studio/widget/works.dart").read_text()
    references_widget_src = (
        root / "lib/studio/widget/references.dart"
    ).read_text()
    medium_test_src = (
        root / "test/studio/data/medium_test.dart"
    ).read_text()
    check("source: round 22 medium — StudioMedium has digital, "
          "traditional and mixed, stored by name, unset reads null",
          "enum StudioMedium" in medium_src
          and "digital('Digital')" in medium_src
          and "traditional('Tradicional')" in medium_src
          and "mixed('Mixed Media')" in medium_src
          and "static StudioMedium? fromName" in medium_src
          and "studioMediumMatches" in medium_src)
    check("source: round 22 medium — schema v15 adds a nullable "
          "medium column to all four tables",
          "studioTablesV15Sql" in storage_src
          and "ALTER TABLE studio_published_table ADD COLUMN medium TEXT;"
          in storage_src
          and "ALTER TABLE studio_manual_published_table ADD COLUMN "
          "medium TEXT;" in storage_src
          and "ALTER TABLE studio_works_table ADD COLUMN medium TEXT;"
          in storage_src
          and "ALTER TABLE studio_references_table ADD COLUMN medium TEXT;"
          in storage_src
          and "int get schemaVersion => 25;" in storage_src
          and "if (from < 15)" in storage_src)
    check("source: round 22 medium — the repository persists the "
          "column on marks, manual entries, works and references",
          "setMarkMedium" in repository_src
          and "'medium'," in repository_src
          and "work.medium?.name" in repository_src
          and "reference.medium?.name" in repository_src
          and "manual.medium?.name" in repository_src
          and "storedMedium" in repository_src)
    check("source: round 22 medium — medium chips on the published, "
          "works and references pages, picker in the editors",
          "studioMediumMatches(_mediumFilter" in published_widget_src
          and "studioMediumMatches(_mediumFilter" in works_widget_src
          and "medium: _mediumFilter" in references_widget_src
          and "DropdownButtonFormField<StudioMedium?>" in published_widget_src
          and "DropdownButtonFormField<StudioMedium?>" in works_widget_src
          and "DropdownButtonFormField<StudioMedium?>"
          in references_widget_src
          and "onMediumSelected" in published_widget_src
          and "setMarkMedium" in published_widget_src
          and "Medio: ${work.medium!.label}" in works_widget_src)
    check("source: round 22 medium tests cover the enum, the "
          "repository round-trips, the filters and the v14 → v15 "
          "migration",
          (root / "test/studio/data/medium_test.dart").exists()
          and "StudioMedium.fromName" in medium_test_src
          and "setMarkMedium" in medium_test_src
          and "filterReferences" in medium_test_src
          and "studioTablesV15Sql" in medium_test_src
          and "_MigrationTestUserV14" in medium_test_src)

    # --- round 22 Submit part: back arrow, Save draft, Schedule
    # (in-app only — nothing runs in the background), Submit
    # picker pre-fill and post-success marking. Source checks
    # only; the behaviour needs a real device (see PHILOMENA.md).
    upload_page_src = (root / "lib/upload/widget/page.dart").read_text()
    upload_draft_form_src = (
        root / "lib/upload/widget/draft_form.dart"
    ).read_text()
    upload_draft_form_test_src = (
        root / "test/upload/widget/upload_draft_form_test.dart"
    ).read_text()
    check("source: round 22 Submit — UploadPage takes an optional "
          "StudioWork and pre-fills title, tags and description",
          "const UploadPage({super.key, this.work});" in upload_page_src
          and "final StudioWork? work;" in upload_page_src
          and "_titleController.text = work.title;" in upload_page_src
          and "_tagsController.text = work.tags.join(' ');"
          in upload_page_src
          and "_descriptionController.text = work.description;"
          in upload_page_src)
    check("source: round 22 Submit — back arrow pops, or goes home "
          "from the drawer root",
          "leading: BackButton(onPressed: _goBack)" in upload_page_src
          and "Navigator.of(context).canPop()" in upload_page_src
          and "pushNamedAndRemoveUntil('/', (_) => false)"
          in upload_page_src)
    check("source: round 22 Submit — Save draft stores the file "
          "and updates a loaded draft, Schedule picks a date/time",
          "storeLocalDraftFile" in upload_page_src
          and "updateDraft(draft)" in upload_page_src
          and "insertDraft(draft)" in upload_page_src
          and "showDatePicker" in upload_page_src
          and "showTimePicker" in upload_page_src
          and "Scheduled uploads due" in upload_page_src
          and "dueDraftsIn(snapshot.data!, DateTime.now())"
          in upload_page_src
          and "Upload now" in upload_page_src
          and "Cancel schedule" in upload_page_src
          and "Reschedule" in upload_page_src
          and "Saved drafts" in upload_page_src
          and "Original file missing" in upload_page_src)
    check("source: round 22 Submit — scheduling is in-app only "
          "(no background execution claimed anywhere)",
          "nothing runs" in upload_page_src
          and "in the background" in upload_page_src
          and "do not run by themselves" in upload_page_src
          and "Scheduled uploads do not run by themselves"
          in upload_page_src)
    check("source: round 22 Submit — a successful upload marks "
          "the linked work published per target and deletes the "
          "one-shot draft",
          "markWorkPublished(fresh, url.toString())" in upload_page_src
          and "deleteDraft(draftId)" in upload_page_src
          and "Uploaded — draft deleted." in upload_page_src
          and "Uploaded — work marked published, draft deleted."
          in upload_page_src)
    check("source: round 22 Submit — form/draft mapping helpers "
          "are pure and tested",
          "UploadDraft draftFromFormData" in upload_draft_form_src
          and "UploadFormData formDataFromDraft" in upload_draft_form_src
          and "String draftDisplayTitle" in upload_draft_form_src
          and "UploadDraft unscheduleDraft" in upload_draft_form_src
          and "List<UploadDraft> dueDraftsIn" in upload_draft_form_src
          and "List<UploadDraft> pendingScheduledDraftsIn"
          in upload_draft_form_src
          and (root / "test/upload/widget/upload_draft_form_test.dart")
          .exists()
          and "dueDraftsIn" in upload_draft_form_test_src
          and "pendingScheduledDraftsIn" in upload_draft_form_test_src
          and "unscheduleDraft" in upload_draft_form_test_src
          and "draftDisplayTitle" in upload_draft_form_test_src)

    # --- round 22 widget wave: reactive mode icons, reference
    # video + categories, published-work linking, Unfinished page
    # and the Finished unpublished/published split. ---
    drawer_src = (root / "lib/user/widget/drawer.dart").read_text()
    works_widget_src = (root / "lib/studio/widget/works.dart").read_text()
    refs_widget_src = (root / "lib/studio/widget/references.dart").read_text()
    finished_src = (root / "lib/studio/widget/finished.dart").read_text()
    unfinished_src = (root / "lib/studio/widget/unfinished.dart").read_text()
    # Round 24 superseded the active style below: the active mode
    # is now its filled icon in the theme's primary color on a tint
    # of that color (see the round-24 checks at the end of the offline
    # section), so the full-primary background is gone. The icons
    # themselves moved to the DrawerMode getters in round 24, so
    # the outlined icons are checked in the mode source, not the
    # switcher.
    mode_icons_src = (root / "lib/app/data/drawer_mode.dart").read_text()
    check("round22-ui: inactive drawer modes are outlined "
          "onSurfaceVariant (active style moved to round 24)",
          "Icons.image_outlined" in mode_icons_src
          and "Icons.brush_outlined" in mode_icons_src
          and "Icons.pets_outlined" in mode_icons_src
          and "colorScheme.onSurfaceVariant," in drawer_src
          and "colorScheme.primaryContainer" not in drawer_src)
    check("round22-ui: video references take a device file, a post "
          "URL or a YouTube link, and file picking is video-only",
          "FileType.video" in refs_widget_src
          and "isYouTubeUrl" in refs_widget_src
          and "Pick a video file" in refs_widget_src
          and "Video URL (or leave empty)" in refs_widget_src
          and "YouTube link" in refs_widget_src)
    check("round22-ui: reference editor files by work, tag or custom "
          "category and respects the stored category",
          "SegmentedButton<StudioReferenceCategory>" in refs_widget_src
          and "initialReferenceCategory" in refs_widget_src
          and "Tag *" in refs_widget_src
          and "Custom category *" in refs_widget_src
          and "filterReferences" in refs_widget_src
          and "categoryValue" in refs_widget_src)
    check("round22-ui: work detail links published works by URL or "
          "from marks, and shows the published URLs",
          "Published works" in works_widget_src
          and "parsePublishedPostUrl" in works_widget_src
          and "allMarks" in works_widget_src
          and "manualPublishedUrl" in works_widget_src
          and "Post #" in works_widget_src
          # The plain published URLs live in the same grid as the
          # linked posts now (fix round 2026-12-04) — there is no
          # separate "Published URLs" label any more.
          and "work.publishedUrls" in works_widget_src
          and "deleteWorkLink" in works_widget_src)
    check("round22-ui: Unfinished lists only open works and is "
          "exported from the widget barrel",
          "class UnfinishedPage" in unfinished_src
          and "isOpen" in unfinished_src
          and "export 'unfinished.dart'" in
          (root / "lib/studio/widget/widget.dart").read_text())
    check("round22-ui: Finished splits unpublished (done) from "
          "published, delivered in neither, with manual URLs and "
          "Submit prefilled with the work",
          "Unpublished" in finished_src
          and "Published" in finished_src
          and "splitFinishedWorks" in finished_src
          and "acceptManualPublishedUrl" in finished_src
          and "setWorkPublishedUrls" in finished_src
          and "Add URL" in finished_src
          and "UploadPage(work: work)" in finished_src
          and "UploadPage(work: work)" in works_widget_src)
    check("round22-ui: widget-wave tests cover the filters, category "
          "defaults, URL validation and the Finished/Unfinished splits",
          (root / "test/studio/widget/round22_ui_test.dart").exists()
          and "filterReferences" in
          (root / "test/studio/widget/round22_ui_test.dart").read_text()
          and "initialReferenceCategory" in
          (root / "test/studio/widget/round22_ui_test.dart").read_text()
          and "acceptManualPublishedUrl" in
          (root / "test/studio/widget/round22_ui_test.dart").read_text()
          and "splitFinishedWorks" in
          (root / "test/studio/widget/round22_ui_test.dart").read_text()
          and "unfinishedWorks" in
          (root / "test/studio/widget/round22_ui_test.dart").read_text())


    # --- round 24 (A/B/C): mode colors, source switcher hidden
    # outside viewer mode, per-mode Home/Search. ---
    mode24_src = (root / "lib/app/data/drawer_mode.dart").read_text()
    drawer24_src = (root / "lib/user/widget/drawer.dart").read_text()
    appbar_src = (root / "lib/shared/widget/appbar.dart").read_text()
    creator_home_src = (
        root / "lib/studio/widget/creator_home.dart").read_text()
    creator_search_src = (
        root / "lib/studio/widget/creator_search.dart").read_text()
    characters_home_src = (
        root / "lib/studio/widget/characters_home.dart").read_text()
    characters_search_src = (
        root / "lib/studio/widget/characters_search.dart").read_text()
    feeds_src = (root / "lib/studio/widget/feeds.dart").read_text()
    feeds_search_src = (
        root / "lib/studio/widget/feeds_search.dart").read_text()
    character_src = (root / "lib/studio/data/character.dart").read_text()
    gallery_src = (root / "lib/studio/widget/gallery.dart").read_text()
    check("round24-A: DrawerMode has feeds, and every mode has an "
          "icon, outlined icon and label — no color per mode",
          all((f"  {m}," in mode24_src or f"  {m};" in mode24_src)
              for m in ("viewer", "creator", "characters", "feeds"))
          and "Color get color" not in mode24_src
          and "0xFF29ABE2" not in mode24_src
          and "0xFFFB8C00" not in mode24_src
          and "0xFFEC407A" not in mode24_src
          and "0xFF43A047" not in mode24_src
          and "IconData get icon" in mode24_src
          and "IconData get outlinedIcon" in mode24_src
          and "String get label" in mode24_src
          and "Icons.rss_feed" in mode24_src
          and "Icons.rss_feed_outlined" in mode24_src)
    check("round24-A: the switcher shows all four modes, active as "
          "the filled icon in the theme primary, inactive outlined",
          "DrawerMode.values.map" in drawer24_src
          and "value.icon" in drawer24_src
          and "value.outlinedIcon" in drawer24_src
          and "value.color" not in drawer24_src
          and "value.label" in drawer24_src
          and "colorScheme.primary" in drawer24_src
          and "colorScheme.onSurfaceVariant" in drawer24_src)
    check("round24-B: the source switcher only shows in viewer mode, "
          "in both app bars, and the call-site opt-out still applies",
          appbar_src.count(
              "context.watch<Settings>().drawerMode.value"
              " == DrawerMode.viewer") == 2
          and "showIdentitySwitcher &&" in appbar_src
          and "IdentitySwitcherButton" in appbar_src)
    check("round24-C: Home branches per mode (viewer feed, creator "
          "studio feed, characters summary, feeds page)",
          "DrawerMode.creator => const CreatorHomePage()" in nav_src
          and "DrawerMode.characters => const CharactersHomePage()"
          in nav_src
          and "DrawerMode.feeds => const FeedsPage(manage: false)"
          in nav_src
          and "DrawerMode.viewer => const HomePage()" in nav_src)
    check("round24-C: Search branches per mode (viewer posts, "
          "creator local search, characters search, feeds search)",
          "DrawerMode.creator => const CreatorSearchPage()" in nav_src
          and "DrawerMode.characters => const CharactersSearchPage()"
          in nav_src
          and "DrawerMode.feeds => const FeedsSearchPage()" in nav_src
          and "DrawerMode.viewer => const PostsPage()" in nav_src)
    check("round24-C: feeds has its own drawer entry and the mode "
          "pages are exported from the studio barrel",
          "'/feeds'" in nav_src
          and "FeedsPage" in nav_src
          and "FeedsSearchPage" in nav_src
          and "class CreatorHomePage" in creator_home_src
          and "class CreatorSearchPage" in creator_search_src
          and "class CharactersHomePage" in characters_home_src
          and "class CharactersSearchPage" in characters_search_src
          and "class FeedsPage" in feeds_src
          and "class FeedsSearchPage" in feeds_search_src
          and "FeedsPlaceholderPage" not in nav_src
          and not (root /
                   "lib/studio/widget/feeds_placeholder.dart").exists()
          and all(f"export '{f}'" in
                  (root / "lib/studio/widget/widget.dart").read_text()
                  for f in ("creator_home.dart", "creator_search.dart",
                            "characters_home.dart", "characters_search.dart",
                            "feeds.dart", "feeds_search.dart")))
    check("round24-C: creator home/search are local only and the "
          "materials table is wired in (extension point consumed)",
          "allActivity()" in creator_home_src
          and "allWorks()" in creator_home_src
          and "allMaterials()" in creator_home_src
          and "studioMatchesQuery" in creator_search_src
          and "allReferences()" in creator_search_src
          and "allNotes()" in creator_search_src
          and "allMaterials()" in creator_search_src
          and "materialMatchesQuery" in creator_search_src
          and "EXTENSION POINT" not in creator_home_src
          and "MaterialsPage" in creator_home_src
          and "MaterialsPage" in creator_search_src)
    check("round24-C: gallery and characters search share one "
          "matcher, and the search pages reuse the detail pages",
          "characterMatchesQuery" in character_src
          and "characterMatchesQuery(character, _query)" in gallery_src
          and "characterMatchesQuery(character, _query)"
          in characters_search_src
          and "WorkDetailPage(workId: work.id!)" in creator_search_src
          and "CharacterDetailPage(characterId: character.id!)"
          in characters_home_src)
    check("round24: tests cover the mode icons and the theme-primary "
          "switcher rule, and the two local search matchers",
          (root / "test/app/data/drawer_mode_test.dart").exists()
          and "DrawerModeSwitcher" in
          (root / "test/app/data/drawer_mode_test.dart").read_text()
          and "the active mode icon takes the theme primary color" in
          (root / "test/app/data/drawer_mode_test.dart").read_text()
          and "inactive modes are outlined in onSurfaceVariant" in
          (root / "test/app/data/drawer_mode_test.dart").read_text()
          and "0xFF29ABE2" not in
          (root / "test/app/data/drawer_mode_test.dart").read_text()
          and "0xFF43A047" not in
          (root / "test/app/data/drawer_mode_test.dart").read_text()
          and (root / "test/studio/data/mode_search_test.dart").exists()
          and "characterMatchesQuery" in
          (root / "test/studio/data/mode_search_test.dart").read_text()
          and "studioMatchesQuery" in
          (root / "test/studio/data/mode_search_test.dart").read_text())

    # --- round 24 (D/E/F): Custom Requests v2, Materials and
    # YCH / Uncategorized. Source checks only; the behaviour needs
    # a real device (see PHILOMENA.md).
    currency_src = (root / "lib/studio/data/currency.dart").read_text()
    software_src = (root / "lib/studio/data/software.dart").read_text()
    material_src = (root / "lib/studio/data/material.dart").read_text()
    custom_type_src = (
        root / "lib/studio/data/custom_type.dart"
    ).read_text()
    template_src = (root / "lib/studio/data/template.dart").read_text()
    work_src = (root / "lib/studio/data/work.dart").read_text()
    quote_src = (root / "lib/studio/data/quote.dart").read_text()
    templates_widget_src = (
        root / "lib/studio/widget/templates.dart"
    ).read_text()
    materials_widget_src = (
        root / "lib/studio/widget/materials.dart"
    ).read_text()
    round24_def_test_src = (
        root / "test/studio/data/round24_def_test.dart"
    ).read_text()
    check("round24-D: twelve currencies, ISO code stored, symbol + "
          "code shown, never converted",
          "mxn('MXN'" in currency_src
          and "usd('USD'" in currency_src
          and "eur('EUR', '€')" in currency_src
          and "gbp('GBP', '£')" in currency_src
          and "brl('BRL'" in currency_src
          and "pen('PEN', 'S/')" in currency_src
          and "jpy('JPY', '¥')" in currency_src
          and "StudioCurrency.values.length, 12" in round24_def_test_src
          and "formatCurrencyAmount" in currency_src
          and "String get displayLabel" in currency_src
          and "currency = StudioCurrency.mxn" in template_src
          and "DropdownButtonFormField<StudioCurrency>" in templates_widget_src
          and "DropdownButtonFormField<StudioCurrency>"
          in (root / "lib/studio/widget/calculator.dart").read_text())
    check("round24-D: template types gain Other, saved as a custom "
          "type that reappears in the dropdown",
          "other('Other (custom)')" in template_src
          and "StudioTemplateType.values.length, 15" in round24_def_test_src
          and "studio_custom_types_table" in storage_src
          and "class StudioCustomType" in custom_type_src
          and "allCustomTypes" in studio_repo_src
          and "insertCustomType" in studio_repo_src
          and "deleteCustomType" in studio_repo_src
          and "Custom type" in templates_widget_src
          and "customType" in template_src
          and "requestType" in work_src)
    check("round24-D: digital software picker on templates and "
          "requests, shown in the detail",
          "clipStudioPaint('Clip Studio Paint')" in software_src
          and "procraft('Procraft')" in software_src
          and "goPaint('GoPaint')" in software_src
          and "other('Other')" in software_src
          and "digitalSoftwareLabel" in software_src
          and "StudioSoftware? software" in template_src
          and "StudioSoftware? software" in work_src
          and "displaySoftware" in templates_widget_src
          and "DropdownButtonFormField<StudioSoftware>"
          in templates_widget_src)
    check("round24-D: templates carry images and the Custom Requests "
          "list is a mosaic with the image as the cover",
          "CharacterImage" in template_src
          and "mainImage" in template_src
          and "GridView.builder" in templates_widget_src
          and "SliverGridDelegateWithFixedCrossAxisCount" in templates_widget_src
          and "TemplateImageView" in templates_widget_src
          and "_TemplateDetailDialog" in templates_widget_src
          and "storeLocalTemplateFile" in studio_repo_src)
    check("round24-D: the work editor applies a template (type, "
          "price, currency, medium, software, materials)",
          "_applyTemplate" in works_widget_src
          and "Use a Custom Template" in works_widget_src
          and "template.displayType" in works_widget_src
          and "Use as new Request" in templates_widget_src
          and "template.currency" in templates_widget_src)
    check("round24-E: materials library with categories, provider, "
          "link, contact, stock, tags and images (schema v22)",
          "CREATE TABLE IF NOT EXISTS studio_materials_table"
          in storage_src
          and "CREATE TABLE IF NOT EXISTS "
          "studio_material_categories_table" in storage_src
          and "stock INTEGER NOT NULL DEFAULT 0" in storage_src
          and "class StudioMaterial" in material_src
          and "materialProviderPresets" in material_src
          and "materialMatchesQuery" in material_src
          and "allMaterials" in studio_repo_src
          and "allMaterialCategories" in studio_repo_src
          and "renameMaterialCategory" in studio_repo_src
          and "setMaterialStock" in studio_repo_src
          and "storeLocalMaterialFile" in studio_repo_src)
    check("round24-E: Materials is a drawer destination below Tasks "
          "in the bottom block, and the page filters by provider "
          "and category with search",
          "'/materials'" in nav_src
          and "MaterialsPage" in nav_src
          and nav_src.index("'/materials'") > nav_src.index("'/tasks'")
          and "class MaterialsPage" in materials_widget_src
          and "Manage categories" in materials_widget_src
          and "All providers" in materials_widget_src
          and "All categories" in materials_widget_src
          and "Out of stock" in materials_widget_src)
    check("round24-E: materials are picked into templates/requests "
          "with a per-material include-price checkbox, on by "
          "default, and the list is for stock control first",
          "class WorkMaterial" in material_src
          and "includePrice = true" in material_src
          and "WorkMaterialsPicker" in materials_widget_src
          and "Include its price in the cost" in materials_widget_src
          and "workMaterialsTotalsByCurrency" in material_src
          and "stock control" in material_src
          and "Materials" in works_widget_src)
    check("round24-E: the calculator sums included library materials "
          "in the request currency and groups other currencies "
          "instead of converting",
          "totalsByCurrency" in quote_src
          and "hasMixedCurrencies" in quote_src
          and "Mixed currencies" in
          (root / "lib/studio/widget/calculator.dart").read_text()
          and "From the materials library" in
          (root / "lib/studio/widget/calculator.dart").read_text()
          and "includeInTotal" in quote_src)
    check("round24-F: YCH is a fifth published kind with its own "
          "page, and Unmarked is renamed Uncategorized",
          "ych('YCH')" in published_src
          and "ych('YCH')" in published_widget_src
          and "uncategorized('Uncategorized')" in published_widget_src
          and "'/ych'" in nav_src
          and "PublishedWorkKind.ych" in nav_src
          and "PublishedWorkFilter.ych" in published_widget_src
          and "allowUncategorized" in published_widget_src
          and "Unmarked" not in published_widget_src)
    check("round24-D/E/F: schema v22 carries the new tables and "
          "columns, and tests cover them",
          "int get schemaVersion => 25" in storage_src
          and "studioTablesV16Sql" in storage_src
          and "if (from < 16)" in storage_src
          and "CREATE TABLE IF NOT EXISTS studio_custom_types_table"
          in storage_src
          and "ALTER TABLE studio_templates_table ADD COLUMN currency"
          in storage_src
          and "ALTER TABLE studio_works_table ADD COLUMN materials"
          in storage_src
          and (root / "test/studio/data/round24_def_test.dart").exists()
          and "StudioCurrency" in round24_def_test_src
          and "WorkMaterial" in round24_def_test_src
          and "hasMixedCurrencies" in round24_def_test_src
          and "schema v16 migration" in round24_def_test_src)

    # --- round 24 (H/I): Feeds mode (RSS/Atom/RDF/JSON Feed,
    # categories, YouTube, wiki search, RSS-Bridge as plain URLs)
    # and Useful Pages. Source checks only; fetching needs a
    # real device (see FEEDS.md). ---
    feed_src = (root / "lib/studio/data/feed.dart").read_text()
    feed_parser_src = (
        root / "lib/studio/data/feed_parser.dart").read_text()
    feed_client_src = (
        root / "lib/studio/data/feed_client.dart").read_text()
    wiki_src = (root / "lib/studio/data/wiki.dart").read_text()
    feeds_widget_src = (root / "lib/studio/widget/feeds.dart").read_text()
    feeds_search_widget_src = (
        root / "lib/studio/widget/feeds_search.dart").read_text()
    useful_page_src = (
        root / "lib/studio/data/useful_page.dart").read_text()
    useful_pages_widget_src = (
        root / "lib/studio/widget/useful_pages.dart").read_text()
    check("round24-H: feeds and useful_pages tables live in schema v22",
          "CREATE TABLE IF NOT EXISTS feeds (" in storage_src
          and "CREATE TABLE IF NOT EXISTS useful_pages (" in storage_src
          and "int get schemaVersion => 25" in storage_src)
    check("round24-H: seven feed categories with labels, falling "
          "back to General, and three item kinds",
          "news('News')" in feed_src
          and "music('Music')" in feed_src
          and "videos('Videos')" in feed_src
          and "projects('Projects')" in feed_src
          and "games('Games')" in feed_src
          and "community('Community')" in feed_src
          and "general('General')" in feed_src
          and "orElse: () => FeedCategory.general" in feed_src
          and "article('Article')" in feed_src
          and "video('Video')" in feed_src
          and "audio('Audio')" in feed_src)
    check("build3-part3: New Submissions — schema v25 adds the "
          "tag_feed_settings toggle (default OFF), the Timeline "
          "becomes New Submissions in feeds mode only, and "
          "ON-toggle tags join the main feed",
          "int get schemaVersion => 25" in storage_src
          and "CREATE TABLE IF NOT EXISTS tag_feed_settings" in storage_src
          and "add_to_feed INTEGER NOT NULL DEFAULT 0" in storage_src
          and "if (from < 25)" in storage_src
          and "class TagSubscriptionRepository" in
          (root / "lib/studio/data/feed_repository.dart").read_text()
          and "class NewSubmissionsSource" in
          (root / "lib/studio/data/feed_repository.dart").read_text()
          and "tagFeedSubscription()" in
          (root / "lib/studio/data/feed_repository.dart").read_text()
          and "'/new-submissions'" in nav_src
          and "'New Submissions'" in nav_src
          and "NewSubmissionsPage" in nav_src
          and "class NewSubmissionsPage" in
          (root / "lib/follow/widget/timeline.dart").read_text()
          and "class TagSubscriptionsManagePage" in
          (root / "lib/follow/widget/timeline.dart").read_text())
    check("round24-H: the feed parser dispatches by document and "
          "detects the item kind (YouTube, video/audio enclosures)",
          "FeedParseResult parseFeed(" in feed_parser_src
          and "parseFeedJson" in feed_parser_src
          and "parseFeedXml" in feed_parser_src
          and "yt:videoId" in feed_parser_src
          and "FeedItemKind" in feed_parser_src
          and "class FeedClient" in feed_client_src
          and "String? youTubeFeedUrlFrom(String input)" in feed_client_src)
    check("round24-H: wiki search covers WikiFur EN/ES and the MLP "
          "Fandom wiki via MediaWiki generator=search",
          "WikiFur (English)" in wiki_src
          and "WikiFur (Español)" in wiki_src
          and "MLP Wiki (Fandom)" in wiki_src
          and "generator=search" in wiki_src
          and "gsrsearch" in wiki_src
          and "class WikiClient" in wiki_src)
    check("round24-H/I: Feeds has its own drawer entry, Useful Pages "
          "sits just above Settings, and FEEDS.md documents the "
          "reference repos",
          "'/feeds'" in nav_src
          and "FeedsPage" in nav_src
          and "'/useful-pages'" in nav_src
          and "UsefulPagesPage" in nav_src
          and nav_src.index("'/useful-pages'")
          > nav_src.index("'/tasks'")
          and nav_src.index("'/useful-pages'")
          < nav_src.index("'/settings'")
          and "class UsefulPage" in useful_page_src
          and "class UsefulPagesPage" in useful_pages_widget_src
          and "_emptyState" in useful_pages_widget_src
          and "RSS-Bridge" in (root / "FEEDS.md").read_text()
          and "jpmonette" in (root / "FEEDS.md").read_text()
          and "FeedKit" in (root / "FEEDS.md").read_text())

    # --- round 24 (G): character profile sync from f-list
    # (public page, no login) and Wolfery (own characters only),
    # plus the RP/writing proposals for Okami to choose from. ---
    profile_sync_src = (
        root / "lib/studio/data/character_profile_sync.dart"
    ).read_text()
    check("round24-G: f-list sync reads the public profile page "
          "with the warning cookie, never kinks, with a preview",
          "syncFListCharacterFromLink" in profile_sync_src
          and "'warning=1'" in profile_sync_src
          and "StudioCharacter applyTo(StudioCharacter existing)"
          in profile_sync_src
          and "showCharacterProfileSyncDialog" in
          (root / "lib/studio/widget/profile_sync.dart").read_text()
          and "f-list" in (root / "CHARACTERS_SYNC.md").read_text())
    check("round24-G: Wolfery sync is Resgate over WebSocket, own "
          "characters only, image rid kept without guessing a URL",
          "listWolferyOwnCharacters" in profile_sync_src
          and "syncWolferyCharacter" in profile_sync_src
          and "wolferyPasswordHash" in profile_sync_src
          and "imageRid" in profile_sync_src
          and "Wolfery" in (root / "CHARACTERS_SYNC.md").read_text())
    check("round24-G: the RP/writing proposals list exists for "
          "Okami to choose from (fichas, sessions, stories) and "
          "a partner finder is explicitly NOT proposed",
          "Propuestas: herramientas de roleplay" in
          (root / "CHARACTERS_SYNC.md").read_text()
          and "Fichas de roleplay por personaje" in
          (root / "CHARACTERS_SYNC.md").read_text()
          and "(No propuesto) Buscador de partners" in
          (root / "CHARACTERS_SYNC.md").read_text())

    # --- round 24 (J): DeviantArt via public RSS + oEmbed and
    # yerf as read-only guest sources. anthro.art, once only
    # viable-but-unimplemented here, is implemented below. ---
    da_shared_src = (
        root / "lib/shared/data/deviantart.dart").read_text()
    da_post_src = (root / "lib/post/data/deviantart.dart").read_text()
    yerf_shared_src = (root / "lib/shared/data/yerf.dart").read_text()
    yerf_post_src = (root / "lib/post/data/yerf.dart").read_text()
    presets_src = (root / "lib/identity/data/presets.dart").read_text()
    check("round24-J: DeviantArt RSS + oEmbed adapter (guest, no "
          "OAuth) with search, user gallery and detail",
          "isDeviantArtHost" in da_shared_src
          and "deviantArtRssBase" in da_shared_src
          and "deviantArtOEmbedBase" in da_shared_src
          and "deviantArtSearchQuery" in da_shared_src
          and "deviantArtRating" in da_shared_src
          and "deviantArtParseDate" in da_shared_src
          and "parseDeviantArtLink" in da_shared_src
          and "deviantArtRssFeed" in da_post_src
          and "deviantArtPostFromRssItem" in da_post_src
          and "deviantArtPostFromOEmbed" in da_post_src
          and "deviantArtFirstRssItem" in da_post_src
          and "DeviantArt (RSS)" in presets_src
          and "isDeviantArtHost" in
          (root / "lib/identity/data/status.dart").read_text()
          and "OAuth" in (root / "NEW_SOURCES.md").read_text())
    check("round24-J: yerf archive adapter (guest, browse by "
          "artist) with a favicon",
          "isYerfHost" in yerf_shared_src
          and "yerfPostId" in yerf_shared_src
          and "parseYerfLink" in yerf_shared_src
          and "yerfWorkUrl" in yerf_shared_src
          and "yerfGalleryUrl" in yerf_shared_src
          and "yerfArtistsFromHtml" in yerf_post_src
          and "yerfListPageFromHtml" in yerf_post_src
          and "yerfPostFromItem" in yerf_post_src
          and "yerfArtistNameFromHtml" in yerf_post_src
          and "Yerf Archive" in presets_src
          and (root / "assets/icon/favicons/yerf.metafur.org.png").exists())

    # --- Bluesky: guest + app-password sign-in over the official
    # AT Protocol API (see BLUESKY.md). No credential-dependent
    # live checks here. ---
    bluesky_shared_src = (
        root / "lib/shared/data/bluesky.dart").read_text()
    bluesky_post_src = (
        root / "lib/post/data/bluesky.dart").read_text()
    check("bluesky: AT Protocol adapter (guest public API, "
          "app-password session with refresh, labels rating)",
          "isBlueskyHost" in bluesky_shared_src
          and "blueskyPublicApiBase" in bluesky_shared_src
          and "blueskyServiceApiBase" in bluesky_shared_src
          and "createSession" in bluesky_shared_src
          and "refreshSession" in bluesky_shared_src
          and "BlueskyGuestSearchException" in bluesky_shared_src
          and "blueskyRatingFromLabels" in bluesky_shared_src
          and "parseBlueskyLink" in bluesky_shared_src
          and "blueskyPostFromView" in bluesky_post_src
          and "fetchBlueskyPostByLink" in bluesky_post_src
          and "'Bluesky'" in presets_src
          and "app password" in (root / "BLUESKY.md").read_text())

    # --- Pixiv: guest public works plus website-session sign-in
    # over the site ajax endpoints (see PIXIV.md). No borrowed
    # app-API credentials and no credential-dependent live checks.
    pixiv_shared_src = (
        root / "lib/shared/data/pixiv.dart").read_text()
    pixiv_post_src = (
        root / "lib/post/data/pixiv.dart").read_text()
    pixiv_doc = (root / "PIXIV.md").read_text()
    check("pixiv: website ajax adapter (guest, PHPSESSID sign-in, "
          "xRestrict rating, manga pages, pximg Referer)",
          "isPixivHost" in pixiv_shared_src
          and "pixivSessionCookieNames" in pixiv_shared_src
          and "pixivCaptureShouldAutoSave" in pixiv_shared_src
          and "pixivSearchQuery" in pixiv_shared_src
          and "pixivRatingName" in pixiv_shared_src
          and "parsePixivLink" in pixiv_shared_src
          and "pixivPostFromListItem" in pixiv_post_src
          and "pixivPostFromDetail" in pixiv_post_src
          and "fetchPixivPostByLink" in pixiv_post_src
          and "pixivAjaxGet" in pixiv_post_src
          and "'Pixiv'" in presets_src
          and "PHPSESSID" in pixiv_doc
          and "i.pximg.net" in pixiv_doc
          and "No borrowed" in pixiv_doc)

    # --- Reddit: old.reddit.com JSON Gallery, guest or with a
    # captured website session. No OAuth credentials and no
    # credential-dependent live checks.
    reddit_shared_src = (
        root / "lib/shared/data/reddit.dart").read_text()
    reddit_post_src = (
        root / "lib/post/data/reddit.dart").read_text()
    reddit_doc = (root / "REDDIT.md").read_text()
    check("reddit: JSON adapter (guest or website session, "
          "configured subreddit, after pagination, over_18 "
          "rating, clean media only)",
          "isRedditHost" in reddit_shared_src
          and "redditConfiguredSubreddit" in reddit_shared_src
          and "redditSessionCookieNames" in reddit_shared_src
          and "redditCaptureShouldAutoSave" in reddit_shared_src
          and "hasRedditSession" in reddit_shared_src
          and "redditSearchQuery" in reddit_shared_src
          and "parseRedditLink" in reddit_shared_src
          and "RedditBlockedException" in reddit_shared_src
          and "RedditSessionExpiredException" in reddit_shared_src
          and "RedditRateLimitException" in reddit_shared_src
          and "redditPostFromJson" in reddit_post_src
          and "fetchRedditPostByLink" in reddit_post_src
          and "variants.obfuscated" in reddit_post_src
          and "'Reddit'" in presets_src
          and "old.reddit.com" in reddit_doc
          and "reddit_session" in reddit_doc
          and "No OAuth credentials" in reddit_doc
          and "blur" in reddit_doc)

    # --- anthro.art: guest-only embedded-JSON Gallery. No
    # account/API key and no credential-dependent live checks.
    anthro_shared_src = (
        root / "lib/shared/data/anthroart.dart").read_text()
    anthro_post_src = (
        root / "lib/post/data/anthroart.dart").read_text()
    anthro_doc = (root / "ANTHRO_ART.md").read_text()
    check("anthro.art: guest embedded-JSON adapter (postsData/"
          "createPostViewer, 0-based pageno, viewType rating, "
          "derived full image, honest empty tags)",
          "isAnthroArtHost" in anthro_shared_src
          and "anthroArtSearchQuery" in anthro_shared_src
          and "parseAnthroArtLink" in anthro_shared_src
          and "anthroArtFullImageUrl" in anthro_shared_src
          and "AnthroArtException" in anthro_shared_src
          and "anthroArtListPageFromHtml" in anthro_post_src
          and "anthroArtPostFromDetailHtml" in anthro_post_src
          and "anthroArtRatingFromViewType" in anthro_post_src
          and "anthroArtTagsFromHtml" in anthro_post_src
          and "fetchAnthroArtPostByLink" in anthro_post_src
          and "'anthro.art'" in presets_src
          and "isAnthroArtHost" in
          (root / "lib/identity/data/status.dart").read_text()
          and "pageno" in anthro_doc
          and "Everyone+Teen" in anthro_doc
          and "are not exposed on the detail" in anthro_doc
          and "anthro.art — implemented (guest)" in
          (root / "NEW_SOURCES.md").read_text())

    # --- db.fursuit.me: guest-only HTML Gallery, multi-photo
    # parent + children. No account/API key and no
    # credential-dependent live checks.
    fursuit_shared_src = (
        root / "lib/shared/data/fursuitdb.dart").read_text()
    fursuit_post_src = (
        root / "lib/post/data/fursuitdb.dart").read_text()
    fursuit_doc = (root / "FURSUIT_ME.md").read_text()
    check("db.fursuit.me: guest HTML adapter (browse offset "
          "pagination, species/maker/owner filters, multi-photo "
          "parent+children, derived full image, safe rating)",
          "isFursuitDbHost" in fursuit_shared_src
          and "fursuitDbSearchQuery" in fursuit_shared_src
          and "parseFursuitDbLink" in fursuit_shared_src
          and "fursuitDbFullImageUrl" in fursuit_shared_src
          and "fursuitDbChildPostId" in fursuit_shared_src
          and "FursuitDbException" in fursuit_shared_src
          and "fursuitDbListPageFromHtml" in fursuit_post_src
          and "fursuitDbSuitPostsFromDetailHtml" in fursuit_post_src
          and "isFursuitDbPartialPost" in fursuit_post_src
          and "fetchFursuitDbPostByLink" in fursuit_post_src
          and "'Fursuit Database'" in presets_src
          and "isFursuitDbHost" in
          (root / "lib/identity/data/status.dart").read_text()
          and "suitlist_start" in fursuit_doc
          and "parent suit + child photos" in fursuit_doc
          and "never read" in fursuit_doc
          and "db.fursuit.me — implemented (guest)" in
          (root / "NEW_SOURCES.md").read_text())

    # --- Tailspace: Custom Host compatibility only. It must
    # stay out of presets/recommendations; guest HTML/JSON-LD,
    # parent comic + child pages, never /api/, never safe.
    tailspace_shared_src = (
        root / "lib/shared/data/tailspace.dart").read_text()
    tailspace_post_src = (
        root / "lib/post/data/tailspace.dart").read_text()
    tailspace_doc = (root / "TAILSPACE.md").read_text()
    check("tailspace: Custom Host-only guest adapter (no preset, "
          "parent+children, Safe-ish q / Explicit e, no /api/)",
          "isTailspaceHost" in tailspace_shared_src
          and "tailspaceSearchQuery" in tailspace_shared_src
          and "parseTailspaceLink" in tailspace_shared_src
          and "tailspaceChildPostId" in tailspace_shared_src
          and "TailspaceException" in tailspace_shared_src
          and "tailspaceListPageFromHtml" in tailspace_post_src
          and "tailspaceComicPostsFromDetailHtml" in tailspace_post_src
          and "isTailspacePartialPost" in tailspace_post_src
          and "fetchTailspacePostByLink" in tailspace_post_src
          and "tailspaceRssPosts" in tailspace_post_src
          and "'tailspace.com'" not in presets_src
          and "'Tailspace'" not in presets_src
          and "isTailspaceHost" in
          (root / "lib/identity/data/status.dart").read_text()
          and "Custom Host compatibility only" in tailspace_doc
          and "not a preset" in tailspace_doc
          and "parent + child pages" in tailspace_doc
          and "never `Rating.s`" in tailspace_doc
          and "Tailspace — Custom Host compatibility only" in
          (root / "NEW_SOURCES.md").read_text())

    # --- round 24 (status): Twitter availability also proves the
    # Nitter instance, and FurAffinity availability proves the
    # session instead of trusting stored cookies. ---
    account_client_src = (
        root / "lib/account/data/client.dart").read_text()
    status_src = (root / "lib/identity/data/status.dart").read_text()
    unavailable_src = (
        root / "lib/account/widget/unavailable.dart").read_text()
    check("round24-status: Twitter availability probes the Nitter "
          "instance too, and a dead instance drops the dot to amber",
          "TwitterNitterUnavailableException" in account_client_src
          and "nitterAvailable" in account_client_src
          and "identityStatusWithAvailability" in status_src
          and "TwitterNitterInstanceWarning" in
          (root / "lib/identity/widget/session.dart").read_text()
          and "TwitterNitterInstanceWarning" in drawer24_src)
    check("round24-status: FurAffinity availability proves a real "
          "signed-in session, and Resolve re-checks instead of "
          "trusting stored a+b cookies",
          "FurAffinitySessionExpiredException" in account_client_src
          and "furAffinityLoggedInUser" in account_client_src
          and "hasFurAffinitySession" not in unavailable_src
          and "client.accounts.available()" in unavailable_src)

    # --- round 24 (FA diff vs Ceylo): feed pagination follows
    # Next, search sends the six type checkboxes, 400-with-body
    # parses, browser headers and Set-Cookie folding. ---
    fa_post_src = (root / "lib/post/data/furaffinity.dart").read_text()
    fa_shared_src = (root / "lib/shared/data/furaffinity.dart").read_text()
    check("round24-FA: feed pagination follows Next (not the first "
          "submission link), and search sends all six type-* "
          "checkboxes like the site form",
          "startsWith('Next')" in fa_post_src
          and "furAffinitySearchPageInfo" in fa_post_src
          and "furAffinitySystemMessage" in fa_post_src
          and "'type-$type': '1'" in fa_shared_src
          and all(f"'{t}'" in fa_shared_src for t in (
              "art", "music", "flash", "story", "photo", "poetry"))
          and "sec-fetch-dest" in
          (root / "lib/client/data/dio.dart").read_text()
          and "bad.statusCode == 400" in
          (root / "lib/post/data/client.dart").read_text())

    # --- round 24 (Profile): the viewer drawer shows a Profile
    # entry right after Search, opening the same page as the
    # drawer header avatar; hidden for guests. ---
    check("round24-profile: Profile sits after Search in the viewer "
          "menu and opens the current user's profile page",
          "'/profile'" in nav_src
          and "UserLoadingPage.name(" in nav_src
          and "Icons.person" in nav_src
          and "identity.username != null" in nav_src
          and nav_src.index("'/profile'") > nav_src.index("'/search'")
          and nav_src.index("'/profile'") < nav_src.index("'/favorites'"))

    # --- live: Anubis denies the app's user agent on HTML pages,
    # while a generic browser-like agent gets the JS challenge.
    # (This is why the capture WebView keeps its native agent.) ---
    def http_body(path: str, ua: str) -> str:
        import subprocess

        out = subprocess.run(
            ["curl", "-s", "--max-time", "30", "-A", ua, BASE + path],
            capture_output=True, timeout=40, check=True,
        )
        return out.stdout.decode("utf-8", errors="replace")

    app_ua_body = http_body("/sessions/new", "e1547/21.2.1 (clragon)")
    check("live: app UA is denied by Anubis on /sessions/new",
          "Oh noes" in app_ua_body
          and "Making sure you're not a bot" not in app_ua_body,
          app_ua_body[:80].replace("\n", " "))
    generic_body = http_body(
        "/sessions/new", "Mozilla/5.0 (Linux; Android 14) e1547-check")
    check("live: generic browser-like UA gets the Anubis challenge",
          "Making sure you're not a bot" in generic_body
          and "Oh noes" not in generic_body,
          generic_body[:80].replace("\n", " "))

    # --- live: the API mints a fresh anonymous session cookie on
    # every search (each response a different value), which is why
    # the refresh guard above must exist. ---
    def http_headers(path: str, ua: str) -> str:
        import subprocess

        out = subprocess.run(
            ["curl", "-s", "-D", "-", "-o", "/dev/null",
             "--max-time", "30", "-A", ua, BASE + path],
            capture_output=True, timeout=40, check=True,
        )
        return out.stdout.decode("utf-8", errors="replace")

    search_headers = http_headers(
        "/api/v1/json/search/images?q=safe&per_page=1&page=1",
        "e1547/21.2.1 (clragon)")
    check("live: API search mints an anonymous session cookie",
          "_philomena_key=" in search_headers)

    # --- live: safe search, 5 images ---
    data = get_json("/api/v1/json/search/images",
                    {"q": "safe", "per_page": 5, "page": 1})
    check("search safe: response has images list",
          isinstance(data.get("images"), list)
          and len(data["images"]) == 5,
          f"total={data.get('total')}")
    for image in data["images"]:
        post = philomena_post_from_json(image)
        is_video = str(image.get("mime_type") or "").startswith("video/")
        check_post(post, f"safe image {post['id']}",
                   expect_rating="s", expect_video=is_video)

    # --- live: anonymous responses carry no interactions ---
    check("search safe: interactions empty anonymously",
          data.get("interactions") == [], str(data.get("interactions")))
    single = get_json("/api/v1/json/images/3940129", {})
    check("get image 3940129: interactions empty anonymously",
          single.get("interactions") == [], str(single.get("interactions")))

    # --- live: my:faves needs a key (anonymous is a 400) ---
    try:
        get_json("/api/v1/json/search/images",
                 {"q": "my:faves", "per_page": 1})
        check("search my:faves anonymously is a 400", False, "no error")
    except urllib.error.HTTPError as e:
        check("search my:faves anonymously is a 400", e.code == 400,
              f"HTTP {e.code}")

    # --- live: the JSON API has no fave/vote routes (the 2026-11-30
    # bug: the app called them and got "Failed to add to favorites").
    # Writes must go to the website's HTML endpoints instead. ---
    for method, path in (("POST", "/api/v1/json/images/3925394/fave"),
                         ("POST", "/api/v1/json/images/3925394/vote"),
                         ("GET", "/api/v1/json/images/3925394/fave")):
        try:
            status = http_status(method, path)
        except Exception as e:
            check(f"live {method} {path} is a 404", False, str(e))
        else:
            check(f"live {method} {path} is a 404", status == 404,
                  f"HTTP {status}")
    # (this is why the home screen was blank: Philomena identities
    # have an empty home query, and `q=` matches 0 images).
    data = get_json("/api/v1/json/search/images",
                    {"q": "", "per_page": 3})
    check("search q='' returns 0 (home bug)", data.get("total") == 0,
          f"total={data.get('total')}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "*", "per_page": 3})
    check("search q='*' returns images", (data.get("total") or 0) > 0,
          f"total={data.get('total')}")

    # --- live: a deleted image comes back sparse and must not crash
    # the parser (3939758 was taken down by an editor's request) ---
    single = get_json("/api/v1/json/images/3939758", {})
    post = philomena_post_from_json(single["image"])
    check("deleted image 3939758: parses without tags",
          post["id"] == 3939758 and post["tags"]["general"] == []
          and post["isDeleted"], f"tags={post['tags']}")

    # --- live: the documented example image by id ---
    # (3940129, live as of 2026-11-29; 3939758 was deleted since)
    single = get_json("/api/v1/json/images/3940129", {})
    post = philomena_post_from_json(single["image"])
    check("get image 3940129: id matches", post["id"] == 3940129)
    check("get image 3940129: format jpg", post["ext"] == "jpg")
    check("get image 3940129: 1313x1371",
          post["width"] == 1313 and post["height"] == 1371,
          f"{post['width']}x{post['height']}")
    check_post(post, "image 3940129", expect_rating="s",
               expect_video=False)

    # --- live: byIds query form (id:a || id:b) ---
    data = get_json("/api/v1/json/search/images",
                    {"q": "id:3940129 || id:3939543", "per_page": 5})
    found = {im["id"] for im in data["images"]}
    check("byIds query id:a || id:b finds both",
          found == {3940129, 3939543}, str(sorted(found)))

    # --- live: suggestive search exercises the 'q' rating branch ---
    try:
        data = get_json("/api/v1/json/search/images",
                        {"q": "suggestive", "per_page": 3})
        if data["images"]:
            image = data["images"][0]
            post = philomena_post_from_json(image)
            is_video = str(image.get("mime_type") or "").startswith("video/")
            check_post(post, f"suggestive image {post['id']}",
                       expect_rating="q", expect_video=is_video)
        else:
            check("suggestive search returns images", False, "empty")
    except urllib.error.HTTPError as e:
        check("suggestive search returns images", False, f"HTTP {e.code}")

    # --- live: explicit is hidden for anonymous users (documents the
    # default-filter behaviour); the 'e' rating branch is checked below
    # on a synthetic image instead. ---
    data = get_json("/api/v1/json/search/images",
                    {"q": "explicit", "per_page": 1})
    check("explicit search anonymously returns 0 (default filter)",
          data.get("total") == 0, f"total={data.get('total')}")
    synthetic = {
        "id": 1, "tags": ["explicit", "safe"], "representations": {
            "full": "https://example.invalid/full.png",
            "large": "https://example.invalid/large.png",
            "thumb": "https://example.invalid/thumb.png"},
        "score": 0, "faves": 0, "comment_count": 0,
        "uploader": "x", "uploader_id": 1, "width": 10, "height": 10,
        "format": "png", "mime_type": "image/png", "size": 100,
        "description": "", "source_url": "", "source_urls": [],
        "created_at": "2026-01-01T00:00:00Z", "updated_at": None,
        "deletion_reason": None, "duplicate_of": None,
    }
    check("synthetic explicit image: rating == e",
          philomena_post_from_json(synthetic)["rating"] == "e")

    # --- live: Tantabus (tantabus.ai) is a second Philomena host
    # (Derpibooru's AI-generated art moved there; it also imported
    # e6ai's posts when e6ai went down). Same API shape, its own
    # "Everything" filter (id 2, from its /filters page), and
    # `creator:` instead of `artist:` for the uploader. Totals are
    # only compared, never hardcoded: the site is young and growing
    # fast. ---
    check("tantabus: filter id lookup is per host",
          philomena_filter_id_for_host("https://derpibooru.org") == 56027
          and philomena_filter_id_for_host("tantabus.ai") == 2
          and philomena_filter_id_for_host("https://www.tantabus.ai/") == 2
          and philomena_filter_id_for_host("furbooru.org") is None)
    data = get_json("/api/v1/json/search/images",
                    {"q": "safe", "per_page": 1}, base=TANTABUS_BASE)
    check("tantabus: search works anonymously",
          data.get("total", 0) > 0 and bool(data["images"]),
          f"total={data.get('total')}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "", "per_page": 1}, base=TANTABUS_BASE)
    check("tantabus: empty q returns nothing (like Derpibooru)",
          data.get("total") == 0, f"total={data.get('total')}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "explicit", "per_page": 1}, base=TANTABUS_BASE)
    check("tantabus: explicit hidden by the default filter",
          data.get("total") == 0, f"total={data.get('total')}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "explicit", "per_page": 1, "filter_id": 2},
                    base=TANTABUS_BASE)
    check("tantabus: Everything filter (id 2) shows explicit",
          data.get("total", 0) > 0, f"total={data.get('total')}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "explicit", "per_page": 1, "filter_id": 1},
                    base=TANTABUS_BASE)
    check("tantabus: Default filter (id 1) hides explicit",
          data.get("total") == 0, f"total={data.get('total')}")
    data = get_json("/api/v1/json/search/tags",
                    {"q": "creator:bad dragon", "per_page": 1},
                    base=TANTABUS_BASE)
    creator_tag = data["tags"][0] if data.get("tags") else None
    check("tantabus: creator: tag reports category origin",
          creator_tag is not None
          and creator_tag.get("category") == "origin"
          and creator_tag.get("namespace") == "creator"
          and philomena_tag_category_name(creator_tag["name"]) == "artist",
          str(creator_tag))
    data = get_json("/api/v1/json/search/images",
                    {"q": "uploader:bad dragon", "per_page": 1},
                    base=TANTABUS_BASE)
    check("tantabus: uploader search resolves Bad Dragon (id 296)",
          bool(data["images"])
          and data["images"][0].get("uploader_id") == 296,
          str(data["images"][0].get("uploader_id"))
          if data["images"] else "empty")
    data = get_json("/api/v1/json/profiles/296", {}, base=TANTABUS_BASE)
    check("tantabus: profile 296 is Bad Dragon with a CDN avatar",
          data.get("user", {}).get("name") == "Bad Dragon"
          and "tantabuscdn.net"
          in (data.get("user", {}).get("avatar_url") or ""),
          str(data.get("user", {}).get("name")))
    data = get_json("/api/v1/json/tags/twilight+sparkle", {},
                    base=TANTABUS_BASE)
    check("tantabus: tag show works by slug (with + for spaces)",
          data.get("tag", {}).get("name") == "twilight sparkle",
          str(data.get("tag", {}).get("name")))
    data = get_json("/api/v1/json/images/101718", {}, base=TANTABUS_BASE)
    post = philomena_post_from_json(data.get("image", {}))
    check_post(post, "tantabus image 101718", expect_rating="s")
    check("tantabus: JSON API has no fave endpoint (404)",
          http_status("GET", "/api/v1/json/images/101718/fave",
                      base=TANTABUS_BASE) == 404)
    data = get_json("/api/v1/json/forums", {}, base=TANTABUS_BASE)
    check("tantabus: forums list (5 forums, General Discussion = dis)",
          data.get("total") == 5
          and any(f.get("short_name") == "dis"
                  for f in data.get("forums", [])),
          f"total={data.get('total')}")
    data = get_json("/api/v1/json/forums/dis/topics",
                    {"per_page": 1, "page": 1}, base=TANTABUS_BASE)
    check("tantabus: forum topics list",
          data.get("total", 0) > 0 and bool(data["topics"]),
          f"total={data.get('total')}")
    topic = data["topics"][0]
    data = get_json(
        f"/api/v1/json/forums/dis/topics/{topic['slug']}/posts",
        {"per_page": 1, "page": 1}, base=TANTABUS_BASE)
    check("tantabus: forum posts list with plain-text body",
          data.get("total", 0) > 0
          and isinstance(data["posts"][0].get("body"), str),
          f"total={data.get('total')}")
    data = get_json("/api/v1/json/search/tags",
                    {"q": "comic:*", "per_page": 1}, base=TANTABUS_BASE)
    comic_total = data.get("total", 0)
    data = get_json("/api/v1/json/search/tags",
                    {"q": "series:*", "per_page": 1}, base=TANTABUS_BASE)
    check("tantabus: comic:/series: tags exist (pools work)",
          comic_total > 0 and data.get("total", 0) > 0,
          f"comic={comic_total} series={data.get('total')}")

    # --- live: webm video exercises the variants branch ---
    data = get_json("/api/v1/json/search/images",
                    {"q": "webm", "per_page": 3})
    check("webm search returns images", bool(data["images"]),
          f"total={data.get('total')}")
    video = next((im for im in data["images"]
                  if im.get("mime_type", "").startswith("video/")), None)
    check("webm search has a video mime_type", video is not None)
    if video is not None:
        post = philomena_post_from_json(video)
        check_post(post, f"webm image {post['id']}", expect_video=True)

    # --- live: tag autocomplete ---
    data = get_json("/api/v1/json/search/tags",
                    {"q": "twilight sparkle", "page": 1})
    tags = data.get("tags") or []
    check("tag search returns twilight sparkle",
          any(t.get("name") == "twilight sparkle" for t in tags),
          str([t.get("name") for t in tags][:3]))
    if tags:
        tag = philomena_tag_from_json(tags[0])
        check("tag: id/name/count/category mapped",
              tag["name"] == "twilight sparkle"
              and tag["count"] > 0 and tag["category"] == 4,
              str(tag))

    # --- live: tag categories (Philomena strings -> e621 ids) ---
    # The API's category strings are Philomena's own (origin, oc,
    # character, ...), not e621 names: artist: tags are "origin".
    for name, expected_category, expected_id in [
        ("artist:hyflin", "origin", 1),
        ("oc:trix", "oc", 4),
        ("twilight sparkle", "character", 4),
        ("ahegao", None, 0),
    ]:
        data = get_json("/api/v1/json/search/tags", {"q": name, "page": 1})
        found = next(
            (t for t in data.get("tags") or [] if t.get("name") == name),
            None,
        )
        check(f"tag category: {name} -> {expected_id}",
              found is not None
              and found.get("category") == expected_category
              and philomena_tag_from_json(found)["category"] == expected_id,
              str(found.get("category") if found else None))

    # --- live: post tags are grouped by namespace ---
    # Image 3938207 (from the screenshot report): artist:hyflin is
    # the artist, oc:trix / oc:hyd are characters, the rest general.
    # Tapping the artist tag searches artist:hyflin, which returns
    # that artist's works.
    data = get_json("/api/v1/json/images/3938207", {})
    grouped = philomena_post_tags_by_category(data["image"]["tags"])
    check("post tags: artist:hyflin grouped as artist",
          grouped.get("artist") == ["artist:hyflin"], str(grouped.get("artist")))
    check("post tags: oc: tags grouped as character",
          grouped.get("character") == ["oc:trix", "oc:hyd"],
          str(grouped.get("character")))
    check("post tags: un-namespaced tags stay general",
          "ahegao" in grouped.get("general", [])
          and "artist:hyflin" not in grouped.get("general", [])
          and "oc:trix" not in grouped.get("general", [])
          and len(grouped.get("general", [])) > 50,
          f"general={len(grouped.get('general', []))}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "artist:hyflin", "per_page": 1})
    check("artist tag search returns the artist's works",
          data.get("total", 0) > 0
          and data["images"][0].get("uploader") == "Hyflin",
          f"total={data.get('total')}")

    # --- live: order: metatags become sf/sd, multi-word tags need
    # underscores (Philomena reads a space-separated q as ONE tag
    # name, so the raw name would work in q but not after the
    # translator splits on whitespace) ---
    check("order: dropped from q, sort extracted",
          translate_e621_query_to_philomena("comic:rogue_diamond order:id")
          == "comic:rogue_diamond"
          and philomena_sort_from_query("comic:rogue_diamond order:id")
          == {"sf": "created_at", "sd": "asc"},
          translate_e621_query_to_philomena("comic:rogue_diamond order:id"))
    check("order: unknown value left in q",
          translate_e621_query_to_philomena("safe order:pool") == "safe,order:pool"
          and philomena_sort_from_query("safe order:pool") == {})
    check("order: last one wins",
          philomena_sort_from_query("safe order:id order:score")
          == {"sf": "score", "sd": "desc"})
    # The rogue diamond tag count is live data (it grows as the
    # comic gains images: 660 on 2026-12-02, 661 now), so the
    # checks below compare against the tag's own current count
    # instead of a hardcoded number.
    rogue_tag = get_json("/api/v1/json/search/tags",
                         {"q": "id:321850", "per_page": 1})["tags"][0]
    rogue_count = rogue_tag.get("images")
    data = get_json("/api/v1/json/search/images",
                    {"q": "comic:rogue_diamond", "per_page": 1,
                     "sf": "created_at", "sd": "asc",
                     "filter_id": 56027})
    check("pool search: oldest first, total matches tag count",
          data.get("total") == rogue_count
          and data["images"][0].get("id") == 318553,
          f"total={data.get('total')} count={rogue_count} "
          f"first={data['images'][0].get('id')}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "comic:rogue_diamond", "per_page": 1,
                     "sf": "created_at", "sd": "desc",
                     "filter_id": 56027})
    check("pool search: order:id_desc gives newest first",
          data.get("total") == rogue_count
          and data["images"][0].get("id") > 318553,
          f"total={data.get('total')} count={rogue_count} "
          f"first={data['images'][0].get('id')}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "comic:friendship_is_dragons", "per_page": 1,
                     "filter_id": 56027})
    check("multi-word comic tag works with underscores",
          data.get("total", 0) > 1000,
          f"total={data.get('total')}")
    data = get_json("/api/v1/json/search/images",
                    {"q": "twilight_sparkle,safe", "per_page": 1,
                     "filter_id": 56027})
    check("multi-word tag + another tag with underscores",
          data.get("total", 0) > 300000,
          f"total={data.get('total')}")

    # --- live: pools from comic:/series: tags ---
    data = get_json("/api/v1/json/search/images",
                    {"q": "comic:rogue_diamond", "per_page": 1,
                     "filter_id": 56027})
    pool_tags = philomena_pool_tags(data["images"][0].get("tags") or [])
    check("pool tags: comic: tag found on a comic image",
          "comic:rogue diamond" in pool_tags, str(pool_tags))
    data = get_json("/api/v1/json/search/tags",
                    {"q": "series:*", "per_page": 1})
    series_tag = data["tags"][0].get("name") if data.get("tags") else None
    check("pool tags: series: tags exist",
          series_tag is not None and series_tag.startswith("series:"),
          str(series_tag))
    if series_tag:
        data = get_json("/api/v1/json/search/images",
                        {"q": series_tag.replace(" ", "_"), "per_page": 1,
                         "filter_id": 56027})
        pool_tags = philomena_pool_tags(data["images"][0].get("tags") or [])
        check("pool tags: series: tag found on a series image",
              series_tag in pool_tags, str(pool_tags))

    # --- live: Pools page lists comic:/series: tags as pools ---
    data = get_json("/api/v1/json/search/tags",
                    {"q": "comic:*", "per_page": 3})
    counts = [t.get("images") for t in data.get("tags", [])]
    check("pools page: comic:* sorted by image count desc",
          [t.get("name") for t in data.get("tags", [])]
          == ["comic:friendship is dragons",
              "comic:adorkable twilight and friends",
              "comic:we will be adored"]
          and counts == sorted(counts, reverse=True)
          and all(c > 1000 for c in counts),
          str([(t.get("name"), t.get("images"))
               for t in data.get("tags", [])]))
    check("pools page: name search matches inside the tag name",
          philomena_pool_page_pattern("rogue diamond", "comic")
          == "comic:*rogue diamond*")
    data = get_json("/api/v1/json/search/tags",
                    {"q": "comic:*rogue diamond*", "per_page": 5})
    check("pools page: name search finds the comic",
          any(t.get("name") == "comic:rogue diamond"
              and t.get("images") == rogue_count
              for t in data.get("tags", [])),
          str([(t.get("name"), t.get("images"))
               for t in data.get("tags", [])]))
    data = get_json("/api/v1/json/search/tags",
                    {"q": "id:321850", "per_page": 1})
    pool = philomena_pool_from_tag(data["tags"][0])
    check("pools page: tag looked up by id maps to a pool",
          pool["id"] == 321850 and pool["name"] == "comic:rogue diamond"
          and pool["post_count"] == data["tags"][0].get("images")
          and pool["post_ids"] == [],
          str(pool))
    comics = get_json("/api/v1/json/search/tags",
                      {"q": "comic:*", "per_page": 3})["tags"]
    series = get_json("/api/v1/json/search/tags",
                      {"q": "series:*", "per_page": 3})["tags"]
    merged = sorted(comics + series,
                    key=lambda t: t.get("images") or 0, reverse=True)
    check("pools page: comic + series pages merge by count desc",
          all((merged[i].get("images") or 0)
              >= (merged[i + 1].get("images") or 0)
              for i in range(len(merged) - 1))
          and any(t.get("name", "").startswith("comic:") for t in merged)
          and any(t.get("name", "").startswith("series:") for t in merged),
          str([(t.get("name"), t.get("images")) for t in merged]))

    # --- live: pools sorted by date (tags carry no dates) ---
    # The tag JSON has no created_at/updated_at, and sf=created_at
    # is ignored by the tag search, so a pool's dates come from its
    # images: newest image = last updated, oldest image = started.
    tag_keys = get_json("/api/v1/json/search/tags",
                        {"q": "comic:*", "per_page": 1})["tags"][0].keys()
    check("pools page: tag JSON carries no dates",
          "created_at" not in tag_keys and "updated_at" not in tag_keys,
          str(sorted(tag_keys)))
    sf_order = get_json("/api/v1/json/search/tags",
                        {"q": "comic:*", "per_page": 3,
                         "sf": "created_at", "sd": "desc"})["tags"]
    check("pools page: tag search ignores sf=created_at",
          [t.get("name") for t in sf_order]
          == [t.get("name") for t in comics],
          str([t.get("name") for t in sf_order]))
    newest = get_json(
        "/api/v1/json/search/images",
        {"q": "comic:friendship_is_dragons", "per_page": 1,
         "sf": "created_at", "sd": "desc"})["images"]
    oldest = get_json(
        "/api/v1/json/search/images",
        {"q": "comic:friendship_is_dragons", "per_page": 1,
         "sf": "created_at", "sd": "asc"})["images"]
    newest_date = philomena_tag_image_date(newest, newest=True)
    oldest_date = philomena_tag_image_date(oldest, newest=False)
    check("pools page: newest/oldest image dates bound a pool",
          newest_date is not None and oldest_date is not None
          and newest_date >= oldest_date,
          f"newest={newest_date} oldest={oldest_date}")
    other_newest = get_json(
        "/api/v1/json/search/images",
        {"q": "comic:we_will_be_adored", "per_page": 1,
         "sf": "created_at", "sd": "desc"})["images"]
    other_date = philomena_tag_image_date(other_newest, newest=True)
    ordered = sorted(
        [("comic:friendship is dragons", newest_date),
         ("comic:we will be adored", other_date)],
        key=lambda pair: pair[1] or "", reverse=True)
    check("pools page: pools order by newest image date desc",
          ordered[0][1] == max(newest_date or "", other_date or "")
          and ordered[1][1] == min(newest_date or "", other_date or ""),
          str(ordered))

    # --- live: tag info (replaces the e621 wiki entry) ---
    data = get_json("/api/v1/json/search/tags",
                    {"q": "artist:vavacung", "per_page": 1})
    vavacung = philomena_tag_info_from_json(data["tags"][0])
    check("tag info: artist tag has name, count and category",
          vavacung["name"] == "artist:vavacung"
          and vavacung["images"] == 2991
          and vavacung["category"] == "origin"
          and vavacung["namespace"] == "artist"
          and vavacung["name_in_namespace"] == "vavacung"
          and vavacung["description"] == ""
          and vavacung["aliases"] == [],
          str(vavacung))
    data = get_json("/api/v1/json/search/images",
                    {"q": "uploader:vavacung", "per_page": 1})
    vavacung_id = data["images"][0]["uploader_id"]
    data = get_json(f"/api/v1/json/profiles/{vavacung_id}", {})
    check("tag info: artist resolves to a Derpibooru user",
          data["user"]["name"] == "vavacung"
          and len(data["user"].get("links") or []) == 2
          and all(link.get("tag_id") == 77900
                  for link in data["user"]["links"]),
          str(data["user"].get("links")))
    check("tag info: profile links carry no URL (JSON API omits uri)",
          all("uri" not in link and "url" not in link
              for link in data["user"]["links"]),
          str(data["user"].get("links")))
    data = get_json("/api/v1/json/tags/artist-colon-vavacung", {})
    check("tag info: show endpoint looks a tag up by slug",
          data["tag"]["name"] == "artist:vavacung"
          and data["tag"]["id"] == 77900,
          str(data["tag"]["name"]))
    data = get_json("/api/v1/json/search/tags",
                    {"q": "safe", "per_page": 1})
    safe = philomena_tag_info_from_json(data["tags"][0])
    check("tag info: prose descriptions survive the mapping",
          safe["description"].startswith(
              "Pieces of official MLP content")
          and safe["short_description"]
          == "Safe for work and children."
          and philomena_tag_display_description(
              safe["description"]).startswith(
              "Pieces of official MLP content")
          and "\n" not in philomena_tag_display_description(
              safe["description"]),
          repr(safe["description"][:60]))
    data = get_json("/api/v1/json/search/tags",
                    {"q": "twilight sparkle", "per_page": 1})
    twilight = philomena_tag_info_from_json(
        data["tags"][0],
        aliases=["ts"],
        implied_tags=["g4"])
    check("tag info: image-only descriptions display as empty",
          philomena_tag_display_description(
              ">>9021s>>2503559s>>3028389s") == ""
          and twilight["images"] > 300000
          and "g4" in twilight["implied_tags"],
          str(twilight["images"]))

    # --- live: forums (topics live under forums, no global list) ---
    data = get_json("/api/v1/json/forums", {})
    forums = [philomena_forum_from_json(f) for f in data.get("forums", [])]
    check("forums: list has 9 forums incl. General Discussion",
          data.get("total") == 9
          and any(f["short_name"] == "dis"
                  and f["name"] == "General Discussion"
                  and f["topic_count"] > 4500 for f in forums),
          f"total={data.get('total')}")
    data = get_json("/api/v1/json/forums/dis/topics",
                    {"per_page": 2, "page": 1})
    topics = [philomena_forum_topic_from_json("dis", t)
              for t in data.get("topics", [])]
    check("forums: topics page 1 starts with the sticky intro",
          data.get("total", 0) > 4500
          and topics[0]["title"] == "Ask the mods anything"
          and topics[0]["sticky"] is True
          and topics[0]["post_count"] > 22000,
          str([(t["title"], t["sticky"]) for t in topics]))
    data2 = get_json("/api/v1/json/forums/dis/topics",
                     {"per_page": 2, "page": 2})
    check("forums: topics page 2 differs from page 1",
          [t.get("title") for t in data2.get("topics", [])]
          != [t.get("title") for t in data.get("topics", [])],
          str([t.get("title") for t in data2.get("topics", [])]))
    data = get_json("/api/v1/json/forums/dis/topics/ask-the-mods-anything",
                    {})
    topic = philomena_forum_topic_from_json("dis", data["topic"])
    check("forums: topic show by slug has no numeric id",
          topic["slug"] == "ask-the-mods-anything"
          and topic["title"] == "Ask the mods anything"
          and "id" not in data["topic"],
          str(topic["title"]))
    data = get_json(
        "/api/v1/json/forums/dis/topics/ask-the-mods-anything/posts",
        {"per_page": 2, "page": 1})
    posts = [philomena_forum_post_from_json(p)
             for p in data.get("posts", [])]
    check("forums: posts page 1 starts with the topic opener",
          data.get("total", 0) > 22000
          and posts[0]["id"] == 2761095
          and posts[0]["author"] == "Princess♥Cadance"
          and posts[0]["body"].startswith("Hey all,"),
          str([(p["id"], p["author"]) for p in posts]))
    check("forums: post ids parse to int (string ids handled too)",
          posts[0]["id"] == 2761095
          and isinstance(posts[0]["id"], int)
          and philomena_forum_post_from_json({
              "id": "2761095", "author": "x",
              "created_at": "2016-12-14T00:06:17Z"})["id"] == 2761095)
    data2 = get_json(
        "/api/v1/json/forums/dis/topics/ask-the-mods-anything/posts",
        {"per_page": 2, "page": 2})
    check("forums: posts page 2 continues oldest-first",
          [p.get("id") for p in data2.get("posts", [])]
          == [2761101, 2761103],
          str([p.get("id") for p in data2.get("posts", [])]))

    # --- live: forum post markup (links, quotes, embeds, spoilers) ---
    def forum_post(post_id):
        data = get_json(
            "/api/v1/json/forums/dis/topics/ask-the-mods-anything/posts/"
            f"{post_id}", {})
        return philomena_forum_post_from_json(data.get("post", data))

    def tokens_of(blocks, block_type=None):
        return [t for b in blocks
                if block_type is None or b["type"] == block_type
                for t in b.get("tokens", [])]

    check("markup: synthetic body parses every block and token kind",
          (lambda b: b[0]["type"] == "paragraph"
           and any(t["kind"] == "bold" and t["text"] == "bold"
                   for t in b[0]["tokens"])
           and any(t["kind"] == "italic" and t["text"] == "italic"
                   for t in b[0]["tokens"])
           and b[1]["type"] == "quote"
           and any(t["kind"] == "link" and t["text"] == "@User"
                   for t in b[1]["tokens"])
           and b[2] == {"type": "embed", "id": 123}
           and b[3]["type"] == "image"
           and b[3]["url"] == "https://derpicdn.net/img/x.png"
           and any(t["kind"] == "spoiler" and t["text"] == "spoiler"
                   for t in b[4]["tokens"])
           and any(t["kind"] == "code" and t["text"] == "code"
                   for t in b[4]["tokens"])
           and any(t["kind"] == "strike" and t["text"] == "strike"
                   for t in b[4]["tokens"])
           and any(t["kind"] == "link"
                   and t["href"] == "https://example.com/x"
                   for t in b[4]["tokens"]))(
              philomena_markup_blocks(
                  "Hello **bold** and *italic* world\n"
                  "\n"
                  "> [@User](/dis/topic/post/1#post_1) \n"
                  "> \n"
                  "> quoted *words*\n"
                  "\n"
                  ">>123p\n"
                  "\n"
                  "![alt](//derpicdn.net/img/x.png)\n"
                  "\n"
                  "trailing ||spoiler|| and `code` and ~~~~strike~~~~ "
                  "and https://example.com/x")))
    check("markup: link targets resolve to topic/image/profile/external",
          philomena_link_target(
              "/dis/ask-the-mods-anything/post/2761099#post_2761099")
          == ("topic", "dis", "ask-the-mods-anything")
          and philomena_link_target(
              "https://derpibooru.org/dis/ask-the-mods-anything/post/1")
          == ("topic", "dis", "ask-the-mods-anything")
          and philomena_link_target("/images/123") == ("image", 123)
          and philomena_link_target("/profiles/vavacung")
          == ("profile", "vavacung")
          and philomena_link_target("https://example.com/x")
          == ("external", "https://example.com/x")
          and philomena_link_target("//derpicdn.net/img/x.png")
          == ("external", "https://derpicdn.net/img/x.png"))
    opener = forum_post(2761095)
    blocks = philomena_markup_blocks(opener["body"])
    check("markup: opener is plain paragraphs, no links or embeds",
          all(b["type"] == "paragraph" for b in blocks)
          and all(t["kind"] == "text" for t in tokens_of(blocks))
          and blocks[0]["tokens"][0]["text"].startswith("Hey all,"),
          str([b["type"] for b in blocks]))
    mention = forum_post(2761101)
    blocks = philomena_markup_blocks(mention["body"])
    first_link = next(t for t in tokens_of(blocks) if t["kind"] == "link")
    check("markup: mention is a link to the replied-to post",
          blocks[0]["type"] == "paragraph"
          and first_link["text"] == "@QuasarNova"
          and first_link["href"]
          == "/dis/ask-the-mods-anything/post/2761099#post_2761099"
          and philomena_link_target(first_link["href"])
          == ("topic", "dis", "ask-the-mods-anything"),
          str(first_link))
    quoted = forum_post(2761248)
    blocks = philomena_markup_blocks(quoted["body"])
    check("markup: quoted reply is a quote block with the mention link",
          any(b["type"] == "quote" for b in blocks)
          and any(t["kind"] == "link"
                  and t["text"] == "@Princess♥Cadance"
                  for t in tokens_of(blocks, "quote")),
          str([b["type"] for b in blocks]))
    embed_end = forum_post(2762118)
    blocks = philomena_markup_blocks(embed_end["body"])
    check("markup: trailing image reference is an embed block",
          blocks[-1] == {"type": "embed", "id": 68063},
          str(blocks[-1]))
    embed_mid = forum_post(2762251)
    blocks = philomena_markup_blocks(embed_mid["body"])
    check("markup: mid-body image reference is an embed, quote kept",
          any(b == {"type": "embed", "id": 38134} for b in blocks)
          and any(b["type"] == "quote"
                  and any(t["text"].strip() == "Are you still into it?"
                          for t in b["tokens"])
                  for b in blocks),
          str([b["type"] for b in blocks]))
    spoiler_post = forum_post(2762135)
    blocks = philomena_markup_blocks(spoiler_post["body"])
    check("markup: spoiler hides until tapped",
          any(t["kind"] == "spoiler" and t["text"] == "yay"
              for t in tokens_of(blocks)),
          str(tokens_of(blocks)))
    gif_post = forum_post(2762340)
    blocks = philomena_markup_blocks(gif_post["body"])
    check("markup: markdown image on its own line is an image block",
          blocks[-1]["type"] == "image"
          and blocks[-1]["url"]
          == "http://media3.giphy.com/media/okSWjaytQ7Nm0/giphy.gif"
          and any(b["type"] == "quote" for b in blocks),
          str(blocks[-1]))
    inline_image = forum_post(2762367)
    blocks = philomena_markup_blocks(inline_image["body"])
    check("markup: inline markdown image is a link, // becomes https:",
          any(t["kind"] == "link" and t["href"]
              == "https://derpicdn.net/img/view/2016/11/14/1295604.png"
              for t in tokens_of(blocks)),
          str(tokens_of(blocks)))

    # --- live: user profiles (PhilomenaUser mapping) ---
    # Profiles are looked up by numeric id only; a name is resolved
    # through the image search (first upload carries uploader_id).
    data = get_json("/api/v1/json/search/images",
                    {"q": "uploader:okamiarata", "per_page": 1})
    check("user: uploader search resolves okamiarata's id",
          bool(data.get("images"))
          and data["images"][0].get("uploader_id") == 392636
          and data["images"][0].get("uploader") == "okamiarata",
          str(data.get("total")))
    profile = get_json("/api/v1/json/profiles/392636", {}).get("user") or {}
    check("user: profile endpoint returns okamiarata",
          profile.get("name") == "okamiarata"
          and profile.get("id") == 392636,
          str(profile.get("slug")))
    check("user: profile has a direct avatar_url",
          isinstance(profile.get("avatar_url"), str)
          and profile["avatar_url"].startswith("https://derpicdn.net/"),
          str(profile.get("avatar_url"))[:60])
    check("user: profile has bio + counts",
          "description" in profile
          and isinstance(profile.get("uploads_count"), int)
          and profile.get("uploads_count", 0) > 0
          and isinstance(profile.get("comments_count"), int),
          f"uploads={profile.get('uploads_count')} "
          f"comments={profile.get('comments_count')}")
    user = philomena_user_from_json(profile)
    check("user: mapping keeps id/name/avatar_url/stats",
          user["id"] == 392636 and user["name"] == "okamiarata"
          and user["avatar_url"] == profile.get("avatar_url")
          and user["stats"]["post_upload_count"]
          == profile.get("uploads_count")
          and user["stats"]["comment_count"]
          == profile.get("comments_count"),
          str(user["stats"]))

    # --- live: round 6 — one OR search dates several pools at once ---
    # The first image carrying a tag in global creation order IS that
    # tag's newest image: the OR date must equal the per-tag lookup.
    or_tags = ["comic:friendship is dragons",
               "series:springshadowdrops diary"]
    data = get_json("/api/v1/json/search/images",
                    {"q": " || ".join(t.replace(" ", "_") for t in or_tags),
                     "sf": "created_at", "sd": "desc", "per_page": 50})
    or_dates = philomena_tag_dates_or(data.get("images") or [], or_tags)
    direct = get_json("/api/v1/json/search/images",
                      {"q": "comic:friendship_is_dragons",
                       "sf": "created_at", "sd": "desc", "per_page": 1})
    direct_date = philomena_tag_image_date(direct.get("images") or [],
                                           newest=True)
    check("OR search dates the active pool exactly (== per-tag lookup)",
          or_dates.get("comic:friendship is dragons") == direct_date
          and direct_date is not None,
          f"or={or_dates} direct={direct_date}")

    # --- live: round 6 — galleries search + gallery_id image search ---
    data = get_json("/api/v1/json/search/galleries",
                    {"q": "title:*luna*", "per_page": 2})
    galleries = data.get("galleries") or []
    check("gallery search by title returns galleries",
          (data.get("total") or 0) > 0 and len(galleries) > 0,
          f"total={data.get('total')}")
    if galleries:
        raw = galleries[0]
        gallery = philomena_gallery_from_json(raw)
        check("gallery: id/title/creator/thumbnail mapped",
              gallery["id"] == raw.get("id")
              and gallery["title"] == raw.get("title")
              and gallery["creator"] == raw.get("creator")
              and gallery["thumbnail_id"] == raw.get("thumbnail_id"),
              str(gallery))
    data = get_json("/api/v1/json/search/images",
                    {"q": "gallery_id:29595", "per_page": 1})
    check("gallery_id search lists the gallery's images (224)",
          data.get("total") == 224, f"total={data.get('total')}")

    # --- live: round 7 — gallery search fields (website form) ---
    # Title + creator combined: gallery 31571 is "Princess Luna" by
    # HorseLover101; the creator field is `user:` (lowercase).
    data = get_json("/api/v1/json/search/galleries",
                    {"q": philomena_gallery_search_q(
                        title="luna", creator="HorseLover101"),
                     "per_page": 5})
    ids = [g.get("id") for g in data.get("galleries") or []]
    check("gallery search title + creator (user:) finds the gallery",
          31571 in ids, f"ids={ids}")
    data = get_json("/api/v1/json/search/galleries",
                    {"q": philomena_gallery_search_q(
                        description="moon butt"),
                     "per_page": 5})
    ids = [g.get("id") for g in data.get("galleries") or []]
    check("gallery search description phrase finds the gallery",
          31571 in ids, f"ids={ids}")
    data = get_json("/api/v1/json/search/galleries",
                    {"q": philomena_gallery_search_q(image_id=435),
                     "per_page": 5})
    ids = [g.get("id") for g in data.get("galleries") or []]
    check("gallery search include image (image_ids:) finds the gallery",
          29595 in ids, f"ids={ids}")
    # The JSON search ignores sf/sd (hardcoded created_at desc in
    # query_galleries): the same ids must come back either way.
    plain = get_json("/api/v1/json/search/galleries",
                     {"q": "title:*luna*", "per_page": 3})
    sorted_ = get_json("/api/v1/json/search/galleries",
                       {"q": "title:*luna*", "sf": "title", "sd": "asc",
                        "per_page": 3})
    check("gallery search ignores sf/sd (server sort is fixed)",
          [g.get("id") for g in plain.get("galleries") or []]
          == [g.get("id") for g in sorted_.get("galleries") or []],
          f"plain={[g.get('id') for g in plain.get('galleries') or []]} "
          f"sf={[g.get('id') for g in sorted_.get('galleries') or []]}")
    # Tantabus answers user/user_id (older Philomena): the mirror
    # must map the creator from the old keys.
    data = get_json("/api/v1/json/search/galleries",
                    {"q": "title:*luna*", "per_page": 3},
                    base="https://tantabus.ai")
    tantabus_galleries = data.get("galleries") or []
    check("Tantabus galleries answer user/user_id (old Philomena)",
          len(tantabus_galleries) > 0
          and "user" in tantabus_galleries[0]
          and "creator" not in tantabus_galleries[0],
          f"keys={sorted(tantabus_galleries[0].keys()) if tantabus_galleries else []}")
    if tantabus_galleries:
        gallery = philomena_gallery_from_json(tantabus_galleries[0])
        check("gallery: creator mapped from Tantabus user key",
              gallery["creator"] == tantabus_galleries[0].get("user")
              and gallery["creator_id"]
              == tantabus_galleries[0].get("user_id"),
              str(gallery))

    # --- live: round 13 — comments come from the search endpoint ---
    # Image 3942193 is the one Okami reported ("Failed to load
    # comments"): it has one comment, by Scarlet Havoc. The
    # per-image path /api/v1/json/images/:id/comments is 404 HTML.
    data = get_json("/api/v1/json/search/comments",
                    {"q": "image_id:3942193", "per_page": 50})
    comments = data.get("comments") or []
    known = [c for c in comments if c is not None and c.get("id") == 11648139]
    check("comments: image 3942193 lists its comment",
          (data.get("total") or 0) >= 1 and len(known) == 1,
          f"total={data.get('total')}")
    if known:
        comment = philomena_comment_from_json(known[0])
        check("comments: mapping keeps author/body/date/avatar",
              comment["creatorName"] == "Scarlet Havoc"
              and comment["body"] == "Bunny suit, cute edition^^"
              and comment["postId"] == 3942193
              and comment["creatorId"] == 407266
              and (comment["avatarUrl"] or "").startswith(
                  "https://derpicdn.net/avatars/")
              and comment["hidden"] is False,
              str(comment))
    single = get_json("/api/v1/json/comments/11648139", {})
    check("comments: show endpoint returns the comment",
          (single.get("comment") or {}).get("id") == 11648139,
          f"keys={sorted(single.keys())}")
    # Newest first, paginated: image 3871072 has 101 comments
    # (comment_count), 94 visible in the search.
    data = get_json("/api/v1/json/search/comments",
                    {"q": "image_id:3871072", "page": 1, "per_page": 5})
    raw_page = data.get("comments") or []
    page = [c for c in raw_page if c is not None]
    check("comments: search is newest-first and paginated",
          len(raw_page) == 5
          and len(page) >= 4
          and (data.get("total") or 0) >= 90
          and all(page[i].get("created_at", "")
                  >= page[i + 1].get("created_at", "")
                  for i in range(len(page) - 1)),
          f"total={data.get('total')} "
          f"first={page[0].get('created_at') if page else None}")
    try:
        get_json("/api/v1/json/images/3942193/comments", {})
        check("comments: per-image path is not an API endpoint", False,
              "no error")
    except urllib.error.HTTPError as e:
        check("comments: per-image path is not an API endpoint",
              e.code == 404, f"HTTP {e.code}")

    # --- live: round 15 — the upload route exists and enforces auth.
    # No file is sent and nothing is uploaded: a POST with a bogus
    # key must fail at authentication (401) or at the bot wall (403).
    # A 404 here would mean the route does not exist on that host.
    # (A real upload can only be proven on a real device, with a
    # real API key — see the test list in PHILOMENA.md.)
    for host_base, host_label in ((BASE, "Derpibooru"),
                                  (TANTABUS_BASE, "Tantabus")):
        status = post_upload_status(host_base)
        check(f"upload: {host_label} upload route enforces auth "
              f"(401/403, not 404)",
              status in (401, 403), f"HTTP {status}")

    # --- live: round 20 — the Danbooru upload route exists on e621
    # and blep.art, with the documented fields. A bogus-key POST
    # could not be completed from this VM (the POST never answers
    # here — bot wall/timeout), so the route is proven through each
    # site's own /help/api page instead, which documents
    # POST /uploads.json and its fields. A real upload can only be
    # proven on a real device, with a real API key — see the test
    # list in PHILOMENA.md.
    def danbooru_help_api_documents_upload(base: str) -> str:
        import subprocess

        out = subprocess.run(
            ["curl", "-s", "--max-time", "30",
             "-A", HEADERS["User-Agent"], base + "/help/api"],
            capture_output=True, timeout=40, check=True,
        )
        return out.stdout.decode("utf-8", errors="replace")

    for danbooru_base, danbooru_label in (("https://e621.net", "e621"),
                                          ("https://blep.art", "blep.art")):
        help_body = danbooru_help_api_documents_upload(danbooru_base)
        check(f"upload: {danbooru_label} /help/api documents the "
              f"POST /uploads.json contract",
              "/uploads.json" in help_body
              and "upload[tag_string]" in help_body
              and "upload[rating]" in help_body
              and "upload[file]" in help_body
              and "upload[source]" in help_body,
              f"{len(help_body)} bytes")

    # --- live: round 21 — FurAffinity's /submit/ route exists but
    # Cloudflare challenges this VM (HTTP 403 "Just a moment...").
    # No FA path is reachable from here; the three-step flow can
    # only be proven on a real device, with a real session — see
    # the test list in PHILOMENA.md.
    def fa_submit_probe() -> tuple[int, str]:
        import subprocess
        import time

        # -D - dumps response headers to stdout ahead of the body:
        # Cloudflare sometimes answers the challenge with a token
        # payload instead of the "Just a moment..." HTML page, so
        # the check below accepts either the page text or the
        # `cf-mitigated: challenge` header as proof of the challenge.
        # Cloudflare also drops the connection outright from this VM
        # sometimes (curl rc 52, empty reply -> code 0): retry those
        # instead of failing the whole run on a dead draw.
        last: tuple[int, str] = (0, "")
        for _ in range(3):
            out = subprocess.run(
                ["curl", "-s", "-D", "-", "-w", "\n%{http_code}", "--max-time", "30",
                 "-A", HEADERS["User-Agent"],
                 "https://furaffinity.net/submit/"],
                capture_output=True, timeout=40, check=False,
            )
            text = out.stdout.decode("utf-8", errors="replace")
            head_and_body, _, code = text.rpartition("\n")
            last = (int(code.strip() or 0), head_and_body)
            if last[0] != 0:
                return last
            time.sleep(2)
        return last

    fa_status, fa_body = fa_submit_probe()
    check("upload: FurAffinity /submit/ answers 403 with the "
          "Cloudflare challenge from this VM (route exists, only "
          "provable on a real device)",
          fa_status == 403 and ("Just a moment" in fa_body
                                or "cf-mitigated: challenge" in fa_body.lower()),
          f"HTTP {fa_status}")

    # --- live: round 23 — Twitter / X via FxTwitter (reachable from
    # this VM, no auth) and Nitter (challenged from this VM) ---
    # FxTwitter v2 answers from here, so the profile/statuses/status/
    # trends endpoints are proven live. Nitter is the opposite: the
    # instance challenges this VM's datacenter IP (HTTP 403, shield
    # page), so search itself can only be proven on a real device —
    # the check asserts exactly that 403, the same pattern as the
    # FurAffinity /submit/ check above.
    def fx_json(path: str) -> dict:
        req = urllib.request.Request(
            f"https://api.fxtwitter.com{path}",
            headers=HEADERS,
        )
        with urllib.request.urlopen(req, timeout=30) as resp:
            return json.loads(resp.read().decode("utf-8"))

    def fx_json_retry(path: str, ok, attempts: int = 6) -> dict:
        # The profile endpoints are flaky (verified live: the same
        # request 404s, then 200s), so retry until the response is
        # usable instead of failing the whole run on one bad draw.
        import time

        last: dict = {}
        for _ in range(attempts):
            try:
                last = fx_json(path)
            except Exception:
                last = {}
            if ok(last):
                return last
            time.sleep(2)
        return last

    fx_profile = fx_json_retry(
        "/2/profile/NASA",
        lambda d: (d.get("user") or {}).get("screen_name") == "NASA",
    )
    check("twitter live: FxTwitter profile answers 200 with the "
          "NASA user",
          (fx_profile.get("user") or {}).get("screen_name") == "NASA",
          f"screen_name={(fx_profile.get('user') or {}).get('screen_name')}")
    fx_statuses = fx_json_retry(
        "/2/profile/NASA/statuses",
        lambda d: isinstance(d.get("results"), list)
        and len(d["results"]) > 0,
    )
    check("twitter live: FxTwitter statuses answer 200 with results",
          isinstance(fx_statuses.get("results"), list)
          and len(fx_statuses["results"]) > 0,
          f"{len(fx_statuses.get('results') or [])} results")
    fx_status = fx_json("/2/status/2128238571848884457")
    check("twitter live: FxTwitter status answers 200 with the "
          "photo tweet",
          (fx_status.get("status") or {}).get("id")
          == "2128238571848884457",
          f"id={(fx_status.get('status') or {}).get('id')}")
    fx_trends = fx_json("/2/trends")
    check("twitter live: FxTwitter trends answer 200 with trends",
          isinstance(fx_trends.get("trends"), list)
          and len(fx_trends["trends"]) > 0,
          f"{len(fx_trends.get('trends') or [])} trends")

    def nitter_search_probe() -> tuple[int, str]:
        # nohup.cz rate-limits search (429) after a burst of probes
        # from one IP (this script makes several); one retry after
        # 30 s separates "rate-limited right now" from "dead".
        import subprocess
        import time

        for _attempt in (1, 2):
            out = subprocess.run(
                ["curl", "-s", "-D", "-", "-w", "\\n%{http_code}",
                 "--max-time", "30", "-A", HEADERS["User-Agent"],
                 "https://nohup.cz/search/?q=furry&f=tweets"],
                capture_output=True, timeout=40, check=False,
            )
            text = out.stdout.decode("utf-8", errors="replace")
            head_and_body, _, code = text.rpartition("\n")
            if int(code.strip() or 0) != 429 or _attempt == 2:
                return int(code.strip() or 0), head_and_body
            time.sleep(30)
        return 0, ""

    nitter_status, nitter_body = nitter_search_probe()
    check("twitter live: Nitter (nohup.cz, the default instance) "
          "answers 200 with a real timeline from this VM (the "
          "other instances still 403 with the bot challenge)",
          nitter_status == 200
          and "timeline-item" in nitter_body
          and "still-image" in nitter_body,
          f"HTTP {nitter_status}")

    # --- live: round 24 — Twitter lists in Pools (f=lists search
    # + /i/lists/{id} timeline, both on the default instance
    # nohup.cz) and the per-user lists page that Nitter does not
    # have (/{handle}/lists answers "Unsupported feature").
    def nitter_probe(url: str) -> tuple[int, str]:
        # Same 429 retry as nitter_search_probe above: the instance
        # rate-limits bursts from one IP, and a single retry after
        # 30 s separates that from a dead instance.
        import subprocess
        import time

        for _attempt in (1, 2):
            out = subprocess.run(
                ["curl", "-s", "-D", "-", "-w", "\\n%{http_code}",
                 "--max-time", "30", "-A", HEADERS["User-Agent"], url],
                capture_output=True, timeout=40, check=False,
            )
            text = out.stdout.decode("utf-8", errors="replace")
            head_and_body, _, code = text.rpartition("\n")
            if int(code.strip() or 0) != 429 or _attempt == 2:
                return int(code.strip() or 0), head_and_body
            time.sleep(30)
        return 0, ""

    lists_status, lists_body = nitter_probe(
        "https://nohup.cz/search/?q=furry&f=lists")
    check("twitter live lists: Nitter f=lists search answers 200 "
          "with list results from this VM",
          lists_status == 200
          and "list-result" in lists_body
          and "list-name" in lists_body
          and "/i/lists/" in lists_body,
          f"HTTP {lists_status}")
    # The list id is the first result of the live f=lists search
    # above ("Furry & Animal Games", by @GamingFurever); the
    # fixture list-timeline.html is the same page, trimmed.
    timeline_status, timeline_body = nitter_probe(
        "https://nohup.cz/i/lists/1786910973544050847")
    check("twitter live lists: a Nitter list page answers 200 with "
          "a real timeline from this VM",
          timeline_status == 200
          and "timeline-item" in timeline_body
          and "tweet-date" in timeline_body,
          f"HTTP {timeline_status}")
    user_lists_status, user_lists_body = nitter_probe(
        "https://nohup.cz/NASA/lists")
    check("twitter live lists: the per-user lists page is still "
          "unsupported in Nitter (no route to implement)",
          user_lists_status == 200
          and "Unsupported feature" in user_lists_body,
          f"HTTP {user_lists_status}")
    # Round 24 status fix: availability also probes the configured
    # Nitter instance root — a dead instance 403s the root too, so
    # this is the check that would have caught the dead default
    # (jaydenha.uk) before Okami hit "Failed to load posts".
    nitter_root_status, _ = nitter_probe("https://nohup.cz/")
    check("twitter live status: the default Nitter instance root "
          "answers 200 from this VM",
          nitter_root_status == 200,
          f"HTTP {nitter_root_status}")

    # --- live: round 17 — the tag sync's Philomena path reads a
    # real image's tags (image 3942193, the one Okami reported the
    # comments bug on). e621/FA sync paths are covered by the
    # offline parser checks above; FA cannot be reached from this
    # VM (Cloudflare) and needs a real-device check.
    image = get_json("/api/v1/json/images/3942193", {})
    image_tags = (image.get("image") or {}).get("tags") or []
    check("characters: Derpibooru image endpoint returns tags for "
          "the sync path",
          isinstance(image_tags, list)
          and len(image_tags) > 0
          and all(isinstance(tag, str) for tag in image_tags),
          f"tags={image_tags[:5]}")

    # --- live: round 18 — the Commissions/Artworks pages list the
    # user's own uploads with `uploader:<username>` (the same
    # search the app runs). Okami's Derpibooru account has uploads;
    # the e621 search with that same `uploader:` tag answers empty
    # — e621 does not understand `uploader:`, it wants `user:` (see
    # the round 22 live check below, which returns his 11 posts).
    own = get_json("/api/v1/json/search/images",
                   {"q": "uploader:okamiarata", "per_page": 1})
    check("studio: Derpibooru uploader search returns the user's "
          "own uploads for Commissions/Artworks",
          isinstance(own.get("total"), int) and own["total"] > 0
          and isinstance(own.get("images"), list)
          and len(own["images"]) > 0,
          f"total={own.get('total')}")

    # --- live: round 22 — the Danbooru-family uploader search
    # uses `user:<username>` (see uploaderSearchTag). e621 answers
    # a bare post list (no total field), so the count is the list
    # length; Okami has 11 uploads there.
    def e621_user_posts(username: str) -> list:
        import subprocess

        out = subprocess.run(
            ["curl", "-s", "--max-time", "30",
             "-A", HEADERS["User-Agent"],
             "https://e621.net/posts.json?tags="
             + urllib.parse.quote(f"user:{username}") + "&limit=100"],
            capture_output=True, timeout=40, check=True,
        )
        data = json.loads(out.stdout.decode("utf-8"))
        if not isinstance(data, list):
            raise ValueError(f"unexpected e621 response: {data!r}"[:200])
        return data

    e621_own = e621_user_posts("okamiarata")
    check("studio: e621 user: search returns the user's own uploads "
          "(round 22 pins the count)",
          len(e621_own) == 11
          and all(isinstance(post.get("id"), int) for post in e621_own),
          f"count={len(e621_own)}")

    print(f"\n{CHECKS - len(FAILURES)}/{CHECKS} checks passed.")
    if FAILURES:
        print("Failures:")
        for name in FAILURES:
            print(f"  - {name}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
