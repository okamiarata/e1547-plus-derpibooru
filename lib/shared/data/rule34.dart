/// Rule34 (r34-react) support (§210, website session §211).
///
/// Okami asked for r34-react (kurozenzen.github.io/r34-react),
/// the tag-search front-end for rule34.xxx. FluffyHoof keeps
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

/// Website sign-in (§211): rule34.xxx itself offers Google
/// sign-in, so the user signs in on the site in the capture
/// WebView — the app never asks for a password — then opens
/// Account options, where the API Access Credentials line is
/// read from the page and saved only on the manual check tap.
const String rule34LoginUrl = '$rule34BaseUrl/index.php?page=account&s=login';
const String rule34AccountOptionsUrl =
    '$rule34BaseUrl/index.php?page=account&s=options';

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

/// Credentials read from the signed-in Account options page
/// (§211), or null when the page does not show a complete
/// `&api_key=...&user_id=...` line yet (still signing in, key
/// not generated, or another site's page). The line lives in a
/// textarea, so the HTML carries it with `&amp;` separators.
({String userId, String apiKey})? parseRule34CredentialsFromPage(
  String? pageHtml, {
  String? pageUrl,
}) {
  if (pageHtml == null || pageHtml.isEmpty) return null;
  if (pageUrl != null) {
    final Uri? uri = Uri.tryParse(pageUrl);
    if (uri == null || !isRule34Host(uri.host)) return null;
  }
  final String text = pageHtml
      .replaceAll('&amp;', '&')
      .replaceAll('&#38;', '&')
      .replaceAll('&quot;', '"');
  final RegExpMatch? key = RegExp(
    r'api_key=([A-Za-z0-9_-]{8,})',
  ).firstMatch(text);
  final RegExpMatch? user = RegExp(r'user_id=(\d+)').firstMatch(text);
  if (key == null || user == null) return null;
  return (userId: user.group(1)!, apiKey: key.group(1)!);
}

/// Manual-save proof for the Rule34 website session (§211):
/// the check lights only when the loaded rule34.xxx page
/// itself shows the complete API credentials line. Signing
/// in alone (Google or site account) is not enough — the
/// user still opens Account options — and nothing saves or
/// closes by itself.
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
