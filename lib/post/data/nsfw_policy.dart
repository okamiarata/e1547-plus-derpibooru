/// The temporary NSFW-off blacklist, per source (Okami
/// 2026-12-08). When the global NSFW switch is off, posts the
/// source itself marks adult are hidden everywhere the shared
/// post filter runs (Gallery, search, profiles/uploads, Pools,
/// Timeline/Feeds posts, detail lists) — without touching the
/// user's permanent denylist or chosen site filters. Turning
/// NSFW back on restores everything.
///
/// Rules, exactly as specified per source:
/// - e621/blep.art (Danbooru family): questionable + explicit
///   ratings out (e621's rating scale: safe/questionable/
///   explicit); e926 is SFW-only already.
/// - Bluesky: adult hashtags (#nsfw, #nsfwart, #yiff, #porn and
///   close variants, normalized) and porn/sexual content labels
///   (rating e) out.
/// - Philomena (Derpibooru/Tantabus/Furbooru): `explicit` and
///   `grotesque` tags out; suggestive/questionable stay. The
///   Everything site filter is untouched — this only hides
///   locally while NSFW is off.
/// - DeviantArt: adult safety (rating e) and nude tags out.
///   RSS/oEmbed/OAuth metadata exposes no AI classification,
///   but website payloads carry `isAiGenerated` (HAR
///   2026-12-10), mapped to the local `ai_generated` tag for
///   the AI switch. The account's Mostrar/Suprimir IA setting
///   is never changed.
/// - FurAffinity: Adult rating (e) out; Mature stays.
/// - Pixiv: R-18 and R-18G (both rating e) out.
/// - Tailspace: Explicit (e) out; Safe-ish (q) stays.
/// - SoFurry: Adult rating (e) out; Mature stays.
/// - VGen (Custom Host): only the 18+ Sensitive Content
///   categories — Sexually suggestive (18+), Sexual nudity
///   (18+), Gore / heavy violence (18+). Revealing clothes,
///   Artistic nudity, Blood, Other and None stay.
/// - YCH.art (Custom Host): the `nsfw` tag out.
/// - ych.commishes.com (Custom Host): `explicit` / `shock`
///   marks out.
/// - Yerf: no rating/tags to filter by — honest exception,
///   nothing is hidden there by this rule.
/// - Everything else: rating e out.
library;

import 'package:e1547/post/data/post.dart';
import 'package:e1547/shared/shared.dart';

/// Normalizes a tag/hashtag for exact matching: lowercase,
/// accents folded, leading `#` and surrounding punctuation
/// stripped, inner separators removed (`nsfw_art`, `NSFW-Art`
/// and `#nsfwart` all become `nsfwart`). Matching is always on
/// the whole normalized token, never a substring, so innocent
/// tags containing a blocked word inside a longer word stay.
String normalizeNsfwToken(String raw) {
  String token = raw.trim().toLowerCase();
  const Map<String, String> accents = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
    'ç': 'c',
  };
  token = token.split('').map((c) => accents[c] ?? c).join();
  return token.replaceAll(RegExp(r'[^a-z0-9]'), '');
}

Set<String> _normalizedTags(Iterable<String> tags) =>
    tags.map(normalizeNsfwToken).where((tag) => tag.isNotEmpty).toSet();

/// Normalized whole tokens of [text] (words split on anything
/// that is not a letter/digit), for mark-in-text checks.
Set<String> _textTokens(String text) => text
    .split(RegExp(r'[^A-Za-zÀ-ÿ0-9#]+'))
    .map(normalizeNsfwToken)
    .where((token) => token.isNotEmpty)
    .toSet();

const Set<String> _blueskyAdultHashtags = {
  'nsfw',
  'nsfwart',
  'nsfwcontent',
  'yiff',
  'yiffart',
  'porn',
  'pornart',
  'adultonly',
  'adultcontent',
};

const Set<String> _deviantArtNudeTags = {
  'nude',
  'nudity',
  'nudeart',
  'nudes',
  'fullnudity',
};

const List<String> _vgenAdultCategories = [
  'sexually suggestive (18+)',
  'sexual nudity (18+)',
  'gore / heavy violence (18+)',
  // Tag-normalized forms (parentheses stripped).
  'sexually_suggestive_18',
  'sexual_nudity_18',
  'gore_heavy_violence_18',
];

String _hostName(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) name = name.substring(4);
  return name;
}

/// Ephemeral Danbooru-family search tags for NSFW-off mode.
///
/// blep.art and e621 both document `rating:s` as safe-only.
/// Sending it in the read-only search request keeps each page
/// full of visible posts; filtering a mostly questionable/
/// explicit page locally made the grid request page after page
/// just to fill the screen. This is never written to the
/// account or its blacklist. Existing rating metatags are
/// replaced so an explicit `rating:q`/`rating:e` search cannot
/// defeat the local NSFW-off policy.
String danbooruSafeOnlyTags(String tags) {
  final List<String> kept = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .where(
        (token) => !RegExp(
          r'^[-~]?rating:(s|safe|q|questionable|e|explicit)$',
          caseSensitive: false,
        ).hasMatch(token),
      )
      .toList();
  return [...kept, 'rating:s'].join(' ');
}

/// Ephemeral Philomena search tags for NSFW-off mode: exclude
/// the two tags the local policy hides, server-side, without
/// changing the user's chosen site filter or account.
String philomenaNsfwOffTags(String tags) => [
  tags.trim(),
  '-explicit',
  '-grotesque',
].where((token) => token.isNotEmpty).join(' ');

/// Whether [post] from [host] is hidden while NSFW is off.
bool postHiddenWhenNsfwOff({required String host, required PostSummary post}) {
  final String name = _hostName(host);
  final Set<String> tags = _normalizedTags(post.allTags);
  final String description = post is Post ? post.description : '';

  // Yerf exposes no rating or usable tags: honest exception.
  if (isYerfHost(host)) return false;

  if (isDanbooruUploadHost(host) || isYerfVclHost(host)) {
    // e621/blep.art questionable + explicit; e926 only ever
    // serves safe, so this is a no-op there. §678 Yerf VCL
    // is a booru with the same s/q/e scale (unrated maps
    // to e, never assumed safe).
    return post.rating != Rating.s;
  }
  if (isPhilomenaHost(host)) {
    return tags.contains('explicit') || tags.contains('grotesque');
  }
  if (isBlueskyHost(host)) {
    if (post.rating == Rating.e) return true;
    if (tags.any(_blueskyAdultHashtags.contains)) return true;
    // Hashtags also ride in the post text.
    return _textTokens(description).any(_blueskyAdultHashtags.contains);
  }
  if (isDeviantArtHost(host)) {
    return post.rating == Rating.e || tags.any(_deviantArtNudeTags.contains);
  }
  if (name == 'vgen.co') {
    final String text = '$description ${post.allTags.join(' ')}'.toLowerCase();
    if (_vgenAdultCategories.any(text.contains)) return true;
    return post.rating == Rating.e;
  }
  if (name == 'ych.art') {
    return tags.contains('nsfw') || _textTokens(description).contains('nsfw');
  }
  if (name == 'ych.commishes.com') {
    final Set<String> tokens = {...tags, ..._textTokens(description)};
    return tokens.contains('explicit') || tokens.contains('shock');
  }
  // FurAffinity Adult, Pixiv R-18/R-18G, Tailspace Explicit,
  // SoFurry Adult, other Custom Hosts and every remaining
  // source: the adult rating tier is out, lower tiers stay.
  return post.rating == Rating.e;
}
