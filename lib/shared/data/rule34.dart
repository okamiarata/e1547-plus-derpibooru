/// Rule34 (r34-react) support (§210, website session §211).
///
/// Okami asked for r34-react (kurozenzen.github.io/r34-react),
/// the tag-search front-end for rule34.xxx. FluffyHoofs keeps
/// that tag-based browsing in Gallery and reads the official
/// rule34.xxx API directly. Since July 2025 that API requires
/// the user's own `api_key` + `user_id` (Account options ->
/// API Access Credentials); there is no guest API and no key
/// is embedded. The key is stored only on the device and sent
/// only to api.rule34.xxx. Filtering is local, never written
/// to the account.
library;

const String rule34BaseUrl = 'https://rule34.xxx';
const String rule34ApiBaseUrl = 'https://api.rule34.xxx';
const String rule34ReactUrl = 'https://kurozenzen.github.io/r34-react/';

/// Website sign-in (§211, corrected §254): the login lives
/// on r34-react's own Preferences page, so the capture opens
/// there — not on rule34.xxx's login page. Account options
/// stays as a shortcut for getting the API Access
/// Credentials line; credentials are read from whichever of
/// the two pages shows them and saved only on the manual
/// check tap.
const String rule34ReactPreferencesUrl =
    'https://kurozenzen.github.io/r34-react/#/preferences';
const String rule34LoginUrl = rule34ReactPreferencesUrl;
const String rule34AccountOptionsUrl =
    '$rule34BaseUrl/index.php?page=account&s=options';

/// Capture probe for the r34-react Preferences SPA (§254):
/// outerHTML alone does not serialize typed input values, so
/// append synthetic `api_key=` / `user_id=` lines for fields
/// (and web-storage entries) whose descriptor names them.
/// Password fields are only read when their descriptor says
/// API key/token — a login password is never harvested.
const String rule34CaptureProbeScript = r'''
(() => {
  const lines = [document.documentElement.outerHTML];
  const descriptor = (e) => [
    e.type, e.name, e.id, e.placeholder,
    e.getAttribute && e.getAttribute('aria-label'),
    e.labels && e.labels[0] && e.labels[0].innerText,
    e.closest && e.closest('label') && e.closest('label').innerText,
  ].filter(Boolean).join(' ').toLowerCase();
  const emit = (desc, value) => {
    if (!value) return;
    const v = String(value).trim();
    if (/api[_ -]?key|access[_ -]?token/.test(desc) &&
        /^[A-Za-z0-9_-]{8,}$/.test(v)) lines.push('api_key=' + v);
    if (/user[_ -]?id/.test(desc) && /^\d+$/.test(v)) {
      lines.push('user_id=' + v);
    }
    if (v.includes('api_key=') || v.includes('user_id=')) lines.push(v);
  };
  document.querySelectorAll('input,textarea').forEach((e) => {
    emit(descriptor(e), e.value);
  });
  [window.localStorage, window.sessionStorage].forEach((store) => {
    try {
      for (let i = 0; i < store.length; i++) {
        const key = store.key(i);
        emit(String(key).toLowerCase(), store.getItem(key));
      }
    } catch (_) {}
  });
  return lines.join('\n');
})()
''';

/// Identity header holding the user's own API key. Stripped
/// from base Dio headers; only explicit API calls add it as a
/// query parameter to api.rule34.xxx.
const String rule34ApiKeyHeader = 'x-fluffyhoof-rule34-api-key';

class Rule34Exception implements Exception {
  const Rule34Exception(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  @override
  String toString() => message;
}

bool isRule34Host(String host) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) name = uri.host;
  name = name.split('/').first;
  if (name.startsWith('www.')) name = name.substring(4);
  return name == 'rule34.xxx' || name == 'api.rule34.xxx';
}

String rule34PostUrl(int id) =>
    '$rule34BaseUrl/index.php?page=post&s=view&id=$id';

String rule34UserUrl(String username) =>
    '$rule34BaseUrl/index.php?page=post&s=list&tags=user%3A'
    '${Uri.encodeQueryComponent(username)}';

/// Parses the credential line rule34 shows in Account options
/// (`&api_key=...&user_id=...`) or a bare key. Returns the
/// user id when the line carries one.
({String? userId, String apiKey}) parseRule34Credentials(String input) {
  final String text = input.trim();
  final RegExpMatch? key = RegExp(r'api_key=([^&\s]+)').firstMatch(text);
  final RegExpMatch? user = RegExp(r'user_id=(\d+)').firstMatch(text);
  return (userId: user?.group(1), apiKey: key?.group(1) ?? text);
}

/// Credentials read from the r34-react Preferences login
/// (§254) or the signed-in Account options page (§211), or
/// null when the page does not show a complete pair yet
/// (still signing in, key not generated, or another site's
/// page). Accepts the `&api_key=...&user_id=...` line (in a
/// textarea, so the HTML carries `&amp;` separators), the
/// capture probe's synthetic lines, and JSON-ish
/// `"apiKey": "..."` / `"userId": "..."` storage shapes.
({String userId, String apiKey})? parseRule34CredentialsFromPage(
  String? pageHtml, {
  String? pageUrl,
}) {
  if (pageHtml == null || pageHtml.isEmpty) return null;
  if (pageUrl != null) {
    final Uri? uri = Uri.tryParse(pageUrl);
    if (uri == null || !isRule34CapturePageUrl(uri)) return null;
  }
  final String text = pageHtml
      .replaceAll('&amp;', '&')
      .replaceAll('&#38;', '&')
      .replaceAll('&quot;', '"');
  final RegExpMatch? key =
      RegExp(r'api_key=([A-Za-z0-9_-]{8,})').firstMatch(text) ??
      RegExp(
        r'"(?:apiKey|api_key)"\s*:\s*"([A-Za-z0-9_-]{8,})"',
      ).firstMatch(text);
  final RegExpMatch? user =
      RegExp(r'user_id=(\d+)').firstMatch(text) ??
      RegExp(r'"(?:userId|user_id)"\s*:\s*"?(\d+)"?').firstMatch(text);
  if (key == null || user == null) return null;
  return (userId: user.group(1)!, apiKey: key.group(1)!);
}

/// Whether [uri] is a page the Rule34 capture may read
/// credentials from (§254): rule34.xxx itself (Account
/// options) or the r34-react Preferences login on
/// kurozenzen.github.io — never Google or any other site.
bool isRule34CapturePageUrl(Uri uri) {
  if (isRule34Host(uri.host)) return true;
  return uri.scheme == 'https' &&
      uri.host.toLowerCase() == 'kurozenzen.github.io' &&
      uri.path.startsWith('/r34-react');
}

/// Manual-save proof for the Rule34 website session (§211,
/// §254): the check lights only when the loaded Preferences
/// or Account options page itself shows the complete API
/// credentials. Signing in alone is not enough, and nothing
/// saves or closes by itself.
bool rule34CaptureSessionReady({String? pageHtml, String? pageUrl}) =>
    parseRule34CredentialsFromPage(pageHtml, pageUrl: pageUrl) != null;

class Rule34Link {
  const Rule34Link({required this.kind, this.postId, this.searchTags});

  /// `post` or `search`.
  final String kind;
  final int? postId;
  final String? searchTags;
}

Rule34Link? parseRule34Link(String link) {
  final Uri? uri = Uri.tryParse(link.trim());
  if (uri == null || !isRule34Host(uri.host)) return null;
  final Map<String, String> query = uri.queryParameters;
  if (query['page'] == 'post' && query['s'] == 'view') {
    final int? id = int.tryParse(query['id'] ?? '');
    if (id != null) return Rule34Link(kind: 'post', postId: id);
  }
  if (query['page'] == 'post' && query['s'] == 'list') {
    return Rule34Link(kind: 'search', searchTags: query['tags'] ?? '');
  }
  if (query['page'] == 'favorites' && query['id'] != null) {
    return Rule34Link(kind: 'search', searchTags: 'fav:${query['id']}');
  }
  return null;
}
