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
