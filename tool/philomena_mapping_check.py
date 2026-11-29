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

Run from the repo root: ``python3 tool/philomena_mapping_check.py``.
Exit code is 0 only if every check passes. Network access to
derpibooru.org is required; nothing is uploaded and no login is used.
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
    return token


def translate_e621_query_to_philomena(tags: str) -> str:
    tokens = [t for t in re.split(r"\s+", tags) if t]
    return ",".join(_translate_token(t) for t in tokens)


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
        "sample": (data.get("representations") or {}).get("large"),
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


def philomena_tag_from_json(data: dict) -> dict:
    category_ids = {
        "general": 0,
        "artist": 1,
        "contributor": 2,
        "copyright": 3,
        "character": 4,
        "species": 5,
        "invalid": 6,
        "meta": 7,
        "lore": 8,
    }
    return {
        "id": data["id"],
        "name": data["name"],
        "count": data.get("images") or 0,
        "category": category_ids.get((data.get("category") or ""), 0),
    }


# ---------------------------------------------------------------------------
# Live API helpers
# ---------------------------------------------------------------------------


def get_json(path: str, params: dict) -> dict:
    url = BASE + path + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers=HEADERS)
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.load(resp)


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

    # --- live: empty q returns nothing, '*' returns everything ---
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

    print(f"\n{CHECKS - len(FAILURES)}/{CHECKS} checks passed.")
    if FAILURES:
        print("Failures:")
        for name in FAILURES:
            print(f"  - {name}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
