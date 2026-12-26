// Danbooru-family hosts (e621, e926, blep.art) — the upload targets
// of publish round 2.
//
// blep.art runs e621's API (its /help/api documents the same
// `POST /uploads.json` contract as e621's, verified live), so the
// same upload code covers all three; e926 is e621's SFW mirror and
// only accepts rating `s`.

String _normalizedHostName(String host) {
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
  return name;
}

/// Whether [host] (a full URL such as `https://e621.net`, or a bare
/// hostname) is a Danbooru-family host the app can upload to.
bool isDanbooruUploadHost(String host) =>
    {'e621.net', 'e926.net', 'blep.art'}.contains(_normalizedHostName(host));

/// Whether [host] is e926, e621's SFW-only mirror: uploads there
/// must use rating `s`.
bool isE926Host(String host) => _normalizedHostName(host) == 'e926.net';

/// §1016 (Okami, 2026-12-25 16:52 CST): e621 Image read
/// «No posts» while the site was up. A page whose every
/// post arrives with a hidden (null) file is dropped whole
/// by the list filter, so the grid declared the source
/// empty. Hidden files mean the saved auth/cookie is being
/// read as safe-mode/guest-blacklisted by the site; one
/// guest retry of the public listing (marker in request
/// extra, interceptor strips Authorization/Cookie) tells
/// a broken saved session from a truly empty search.
const String danbooruGuestRetryExtra = 'fluffyDanbooruGuestRetry';

/// Whether every post in a Danbooru-family page arrived
/// with its file hidden (null url), the §1016 all-hidden
/// page that must not read as «No posts».
bool danbooruAllFilesHidden(Iterable<String?> fileUrls) {
  bool any = false;
  for (final String? url in fileUrls) {
    any = true;
    if (url != null && url.isNotEmpty) return false;
  }
  return any;
}

/// §549: honest Danbooru-family failure message. A raw
/// DioException ("DioException [bad response]: ... status
/// code of 503") reached the phone when e621 answered 503;
/// the user gets what happened and the retry, never the
/// transport dump.
String danbooruHonestErrorMessage(String host, int? statusCode) {
  final String name = _normalizedHostName(host);
  final String site = name.isEmpty ? 'The source' : name;
  if (statusCode == 429) {
    return '$site is rate-limiting requests right now '
        '(HTTP 429). Wait a moment and try again.';
  }
  if (statusCode == 503) {
    // §554: e621 answers 503 while the site is down for
    // maintenance (Okami, 2026-12-16) — say so plainly
    // instead of a generic server problem.
    return '$site is down for maintenance right now '
        '(HTTP 503). It is not your account or your '
        'search — try again later.';
  }
  if (statusCode != null && statusCode >= 500) {
    return '$site is unavailable right now (HTTP $statusCode). '
        'It is a server problem, not your account — '
        'try again in a moment.';
  }
  if (statusCode != null) {
    return '$site answered HTTP $statusCode. Try again, '
        'or check the search.';
  }
  return 'Could not reach $site. Check your connection '
      'and try again.';
}

/// §454: Danbooru-family artist query translation. The artist
/// is a plain tag there (`junoandmaxx`), not a namespaced
/// search: `artist:<name>` / `creator:<name>` become the tag,
/// and `uploader:<name>` becomes `user:<name>` (the uploads
/// search those hosts actually answer).
/// §1066 (Okami, 2026-12-26 00:20 CST): e621 Image
/// «No posts» again — the Gallery chip token
/// `type:image` restored into the home tags reached
/// e621 verbatim and e621 answers `[]` for it
/// (verified live), while the chip already filters
/// locally. Chip tokens never travel to Danbooru.
const Set<String> danbooruGalleryChipTokens = {
  'type:image',
  'type:video',
  'type:music',
  'type:reading',
  'type:web',
  'type:manga',
  'type:ugoira',
};

String danbooruArtistQuery(String tags) => tags
    .split(RegExp(r'\s+'))
    .where(
      (token) =>
          token.isNotEmpty &&
          !danbooruGalleryChipTokens.contains(token.toLowerCase()),
    )
    .map((token) {
      final String lower = token.toLowerCase();
      for (final String prefix in const ['artist:', 'creator:']) {
        if (lower.startsWith(prefix)) return token.substring(prefix.length);
      }
      if (lower.startsWith('uploader:')) {
        return 'user:${token.substring('uploader:'.length)}';
      }
      return token;
    })
    .join(' ');

/// §454: fallback for an artist who is not a user on the host
/// (`user:junoandmaxx` uploads = 0, the artist tag has the
/// posts): replace the `user:<name>` token with the plain
/// artist tag. Null when there is no user token to replace.
String? danbooruUserArtistFallback(String tags) {
  bool replaced = false;
  final List<String> tokens = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .map((token) {
        if (token.toLowerCase().startsWith('user:') && token.length > 5) {
          replaced = true;
          return token.substring(5);
        }
        return token;
      })
      .toList();
  return replaced ? tokens.join(' ') : null;
}

/// §454: Philomena twin — `uploader:<name>` empty (the artist
/// never uploaded there) falls back to the `artist:<name>`
/// tag their works carry.
String? philomenaUploaderArtistFallback(String tags) {
  bool replaced = false;
  final List<String> tokens = tags
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .map((token) {
        if (token.toLowerCase().startsWith('uploader:') &&
            token.length > 'uploader:'.length) {
          replaced = true;
          return 'artist:${token.substring('uploader:'.length)}';
        }
        return token;
      })
      .toList();
  return replaced ? tokens.join(' ') : null;
}
