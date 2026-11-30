/// Philomena (Derpibooru, Furbooru, Ponybooru) support.
///
/// e1547 is written against the e621/Danbooru API. Philomena sites expose a
/// different API (`/api/v1/json/...`), so hosts in [philomenaHosts] take a
/// separate code path in [PostClient] and [TagClient] instead of the e621
/// one. The Danbooru path is untouched: any host not listed here behaves
/// exactly as before.
///
/// Anonymous, read-only use only: no API key is sent and no login is
/// attempted on Philomena hosts.
///
/// With an API key (see below), the same hosts support server-side
/// favorites and votes, synced with the website. The key is Derpibooru's
/// authentication token, found in the account settings on the website
/// (`/registrations/edit`); Philomena has no password login for its API,
/// only this token, sent as the `key` query parameter on every request
/// (`ApiTokenPlug` reads `conn.params["key"]`).
///
/// Interactions come back as a top-level `interactions` array on search
/// and single-image responses:
/// `{"image_id": 42, "user_id": 7, "interaction_type": "faved",
/// "value": ""}` and `{"interaction_type": "voted", "value": "up"}` /
/// `"down"` (verified in Philomena's `lib/philomena/interactions.ex` and
/// its OpenAPI `Interaction` schema). Anonymous requests get `[]`.
/// `my:faves` (also `my:upvotes`, `my:uploads`, `my:watched`) only works
/// with a key — anonymous it is a 400 (verified live).

/// Header name under which a Philomena API key is stored in an
/// `Identity`'s headers map (same storage e621 uses for its Basic Auth
/// header — no new identity fields, so no database migration). It is
/// *not* sent as an HTTP header: `createDefaultDio` strips it, and the
/// key only travels as the `key` query parameter Philomena reads.
const String philomenaApiKeyHeader = 'X-Philomena-Api-Key';

/// The stored Philomena API key for [headers], or `null` when the
/// identity is anonymous / has no key.
String? philomenaApiKey(Map<String, String>? headers) {
  final String? key = headers?[philomenaApiKeyHeader]?.trim();
  if (key == null || key.isEmpty) return null;
  return key;
}

/// Query parameters that authenticate a Philomena request, or empty
/// when there is no key (anonymous request).
Map<String, String> philomenaAuthQuery(Map<String, String>? headers) {
  final String? key = philomenaApiKey(headers);
  if (key == null) return const {};
  return {'key': key};
}

/// One user's interaction state with one image, parsed from Philomena's
/// `interactions` array: whether it is faved, and the vote (`1` up,
/// `-1` down, `null` no vote) — the same values e1547's `Post.vote`
/// uses.
typedef PhilomenaInteraction = ({bool isFavorited, int? vote});

/// Parses the top-level `interactions` array of a Philomena search or
/// single-image response into a map keyed by image id. Unknown entries
/// and malformed values are ignored.
Map<int, PhilomenaInteraction> parsePhilomenaInteractions(dynamic json) {
  if (json is! List) return const {};
  final Map<int, PhilomenaInteraction> result = {};
  for (final dynamic entry in json) {
    if (entry is! Map<String, dynamic>) continue;
    final int? imageId = entry['image_id'] as int?;
    if (imageId == null) continue;
    final String? type = entry['interaction_type'] as String?;
    final String value = entry['value'] as String? ?? '';
    final PhilomenaInteraction current =
        result[imageId] ?? (isFavorited: false, vote: null);
    switch (type) {
      case 'faved':
        result[imageId] = (isFavorited: true, vote: current.vote);
      case 'voted':
        result[imageId] = (
          isFavorited: current.isFavorited,
          vote: value == 'up'
              ? 1
              : value == 'down'
              ? -1
              : null,
        );
      default:
        continue;
    }
  }
  return result;
}

/// Hosts that speak the Philomena API instead of the e621/Danbooru API.
const Set<String> philomenaHosts = {
  'derpibooru.org',
  'furbooru.org',
  'ponybooru.org',
};

/// Whether [host] (a full URL such as `https://derpibooru.org`, or a bare
/// hostname) is a Philomena host.
bool isPhilomenaHost(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) {
    name = uri.host;
  } else {
    // Bare hostname without a scheme: Uri puts it in the path.
    name = name.split('/').first;
  }
  if (name.startsWith('www.')) {
    name = name.substring(4);
  }
  return philomenaHosts.contains(name);
}

/// Optional Philomena content-filter id sent with every request.
///
/// Leave this `null` (the default): requests then use Derpibooru's default
/// filter for anonymous users, which hides some content (for example, an
/// anonymous search for `explicit` returns no results).
///
/// Verified: the "Everything" filter is id `56027`
/// (`GET /api/v1/json/filters/56027`, no hidden/spoilered tags). With it,
/// an anonymous search for `explicit` returns 558,746 results, vs 0 with
/// the default filter — so this shows NSFW content.
/// Enabled at the user's request (2026-11-28): explicit content appears
/// in searches, with no denylist in front of it by default — use the
/// app's per-identity denylist/traits to hide anything you don't want.
/// To go back to Derpibooru's default filter, set this back to `null`;
/// any other filter id can be taken from its URL (`/filters/<id>`) on
/// derpibooru.org/filters.
const int? philomenaFilterId = 56027;

/// Translates an e621-style tag query to a Philomena `q` value.
///
/// Philomena joins search terms with commas (a space-separated `q` matches
/// nothing), so the whitespace-separated e621 tokens are joined with `,`.
/// Only the constructs that are known to differ are rewritten; everything
/// else passes through unchanged:
///
/// - `rating:s` -> `safe`, `rating:q` -> `questionable`,
///   `rating:e` -> `explicit` (verified: `rating:s` returns nothing).
/// - `score:>=N` -> `score.gte:N`, `score:<=N` -> `score.lte:N`,
///   `score:>N` -> `score.gt:N`, `score:<N` -> `score.lt:N`
///   (verified: `score:>=100` is a 400 error, `score.gte:100` works).
///   Plain `score:N` is left as-is.
/// - A leading `-` (exclusion) is preserved, e.g. `-rating:s` -> `-safe`.
///
/// Known limitations (see PHILOMENA.md): e621 `order:` metatags have no
/// equivalent in `q` (Philomena sorts with the `sf`/`sd` parameters, which
/// this adapter does not set), and e621 `~tag` OR syntax is not translated
/// (Philomena uses `||` between whole terms).
String translateE621QueryToPhilomena(String tags) {
  final Iterable<String> tokens = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty);
  return tokens.map(_translatePhilomenaToken).join(',');
}

String _translatePhilomenaToken(String token) {
  String prefix = '';
  String body = token;
  if (body.startsWith('-')) {
    prefix = '-';
    body = body.substring(1);
  }
  if (body.isEmpty) return token;
  if (body == 'rating:s') return '${prefix}safe';
  if (body == 'rating:q') return '${prefix}questionable';
  if (body == 'rating:e') return '${prefix}explicit';
  final RegExpMatch? score = RegExp(
    r'^score:(>=|<=|>|<|=)?(-?\d+)$',
  ).firstMatch(body);
  if (score != null) {
    final String op = score.group(1) ?? '';
    final String value = score.group(2)!;
    final String translated = switch (op) {
      '>=' => 'score.gte:$value',
      '<=' => 'score.lte:$value',
      '>' => 'score.gt:$value',
      '<' => 'score.lt:$value',
      _ => 'score:$value',
    };
    return '$prefix$translated';
  }
  return token;
}
