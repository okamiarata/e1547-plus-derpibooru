/// Rule34 (Kurosearch) support (§210, website session §211,
/// Account sign-in §502, Kurosearch §686, favourites/select §687).
///
/// Okami asked for Kurosearch (kurosearch.com),
/// never the rule34.xxx website. FluffyHoofs keeps that
/// tag-based browsing in Gallery and reads the official API
/// directly. Since July 2025 that API requires the user's own
/// `api_key` + `user_id`; there is no guest API and no key is
/// embedded. The key is stored only on the device and sent
/// only to api.rule34.xxx. Filtering is local, never written
/// to the account.
library;

import 'dart:convert';

import 'package:notified_preferences/notified_preferences.dart';

const String rule34BaseUrl = 'https://rule34.xxx';
const String rule34ApiBaseUrl = 'https://api.rule34.xxx';
const String rule34KurosearchUrl = 'https://kurosearch.com/';

/// Website sign-in (§502): Kurosearch Account is the only
/// sign-in page. The capture never opens, navigates to, or
/// reads credentials from rule34.xxx. Google sign-in there is
/// Firebase preference sync and may not itself provide a
/// user_id/api_key pair, so the check lights only when the
/// Account page itself shows the complete pair the user
/// entered/saved there; otherwise the honest fallback is
/// pasting the pair manually in Edit account. Nothing saves
/// without the manual check tap.
/// §688 (Okami 2026-12-18): sign-in opens the API-key
/// section of Kurosearch Account directly.
const String rule34KurosearchAccountUrl =
    'https://kurosearch.com/account#api-key';
const String rule34LoginUrl = rule34KurosearchAccountUrl;

/// §688 Kurosearch documentation (searching, tag types,
/// modifiers, supertags, keyboard navigation).
const String rule34KurosearchHelpUrl = 'https://kurosearch.com/help';

/// §687 Kurosearch favourites: no dedicated Kurosearch
/// account — favourites live locally (Google Drive backup
/// optional on the site). FluffyHoofs keeps them locally
/// in the app the same way; the heart is that favourite.
const String rule34KurosearchFavouritesUrl =
    'https://kurosearch.com/favourites';

/// §352: why there is no guest mode. Kurosearch guest browsing
/// goes through Kurosearch's own backend proxy, which must
/// supply credentials server-side because the official API
/// has required them since July 2025. That backend is not a
/// public guest API for other apps, and FluffyHoofs will not
/// borrow a third party's backend or key — guest stays
/// disabled and each user signs in with their own pair.
const String rule34GuestExplanation =
    'Rule34 has no guest mode in FluffyHoofs: the official '
    'API requires your own user_id and api_key, and '
    'Kurosearch guest browsing only works through '
    'Kurosearch\'s own backend, which FluffyHoofs will not '
    'borrow. Sign in on Kurosearch Account and save your '
    'own credentials there, or paste them in Edit account.';

/// Capture probe for the Kurosearch Account SPA (§254):
/// outerHTML alone does not serialize typed input values, so
/// append synthetic `api_key=` / `user_id=` lines for fields
/// (and web-storage entries) whose descriptor names them.
/// Password fields are only read when their descriptor says
/// API key/token — a login password is never harvested.
/// §527: a storage entry whose *value* carries the pair
/// (JSON `{"apiKey":...,"userId":...}` under a generic key
/// such as `preferences`) is emitted too — gating on the
/// key name alone kept the check grey with the pair saved.
/// §1178: lead with the rendered visible text, not the
/// whole outerHTML. Account shows the saved pair as
/// labelled text with each value wrapped in its own span,
/// so in outerHTML a tag sits between label and value and
/// the labelled-pair parse never matched; the heavy SPA
/// outerHTML can also fail the desktop bridge outright,
/// leaving a stale shell snapshot that raised the
/// «Account did not load» banner over the loaded page with
/// the pair on screen (Okami PC 2026-12-30). innerText
/// carries the pair exactly as rendered and stays small.
const String rule34CaptureProbeScript = r'''
(() => {
  const lines = [document.body ? document.body.innerText : ''];
  const descriptor = (e) => [
    e.type, e.name, e.id, e.placeholder, e.title,
    e.getAttribute && e.getAttribute('aria-label'),
    e.labels && e.labels[0] && e.labels[0].innerText,
    e.closest && e.closest('label') && e.closest('label').innerText,
    // §1148: Kurosearch Account labels the pair by its
    // section heading, not per-field labels, so the
    // desktop probe never named the fields and Confirm
    // stayed opaque with the pair on screen (Okami PC
    // 2026-12-28). Carry the nearest heading too.
    e.closest && e.closest('section,form,fieldset') &&
      e.closest('section,form,fieldset')
        .querySelector('h1,h2,h3,h4,legend') &&
      e.closest('section,form,fieldset')
        .querySelector('h1,h2,h3,h4,legend').innerText,
  ].filter(Boolean).join(' ').toLowerCase();
  const emit = (desc, value) => {
    if (!value) return;
    const v = String(value).trim();
    if (/api[_ -]?key|access[_ -]?token/.test(desc) &&
        /^[A-Za-z0-9_-]{8,}$/.test(v)) lines.push('api_key=' + v);
    if (/user[_ -]?id/.test(desc) && /^\d+$/.test(v)) {
      lines.push('user_id=' + v);
    }
    if (/api_?key|user_?id/i.test(v)) lines.push(v);
  };
  document.querySelectorAll('input,textarea').forEach((e) => {
    const desc = descriptor(e);
    // A login password is never harvested: only a
    // password field its own descriptor calls an API
    // key/token may emit (§254, kept in §1148).
    if (e.type === 'password' &&
        !/api[_ -]?key|access[_ -]?token/.test(
          [e.name, e.id, e.placeholder,
           e.getAttribute && e.getAttribute('aria-label')]
            .filter(Boolean).join(' ').toLowerCase())) return;
    emit(desc, e.value);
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

/// §681 manual pair typed in the app when Kurosearch
/// Preferences stays grey (Firebase/Google round-trip in
/// the WebView never renders it — Okami tablet
/// 2026-12-18). Complete only with a numeric user_id and
/// an api_key of the documented shape; the whole
/// `&api_key=...&user_id=...` line pasted into either
/// field counts. Anything incomplete returns null, so
/// the check stays opaque until the pair is whole.
({String userId, String apiKey})? rule34ManualCredentials({
  required String userId,
  required String apiKey,
}) {
  String id = userId.trim();
  String key = apiKey.trim();
  for (final String field in [key, id]) {
    final ({String? userId, String apiKey}) parsed = parseRule34Credentials(
      field,
    );
    if (parsed.userId != null) id = parsed.userId!;
    if (field.contains('api_key=')) key = parsed.apiKey;
  }
  if (!RegExp(r'^\d+$').hasMatch(id)) return null;
  if (!RegExp(r'^[A-Za-z0-9_-]{8,}$').hasMatch(key)) return null;
  return (userId: id, apiKey: key);
}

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
  // §703: a saved Kurosearch identity (the only Rule34
  // frontend, Okami) is the same source: its ID/API pair
  // drives search and its heart is the local favourite.
  // Before, only the internal API host counted, so a
  // Kurosearch-host identity fell through to other
  // sources' like/error paths (anthro.art origin error).
  return name == 'rule34.xxx' ||
      name == 'api.rule34.xxx' ||
      name == 'kurosearch.com';
}

String rule34PostUrl(int id) =>
    '$rule34BaseUrl/index.php?page=post&s=view&id=$id';

String rule34UserUrl(String username) =>
    '$rule34BaseUrl/index.php?page=post&s=list&tags=user%3A'
    '${Uri.encodeQueryComponent(username)}';

/// Parses a credential line entered in Kurosearch Account
/// (`&api_key=...&user_id=...`) or a bare key. Returns the
/// user id when the line carries one.
({String? userId, String apiKey}) parseRule34Credentials(String input) {
  final String text = input.trim();
  final RegExpMatch? key = RegExp(r'api_key=([^&\s]+)').firstMatch(text);
  final RegExpMatch? user = RegExp(r'user_id=(\d+)').firstMatch(text);
  return (userId: user?.group(1), apiKey: key?.group(1) ?? text);
}

/// Credentials read from the Kurosearch Account page
/// (§254, §502), or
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
      .replaceAll('&quot;', '"')
      // §527: pair nested as an escaped JSON string inside a
      // storage value (`{\"apiKey\":\"...\"}`).
      .replaceAll(r'\"', '"');
  // §1178: the labelled pair as rendered wraps each value
  // in its own span, so outerHTML puts a tag between label
  // and value (`User Id:<span>123</span>`). Judge the
  // tag-stripped text too, where label and value sit
  // adjacent exactly as on screen.
  final String stripped = text.replaceAll(RegExp(r'<[^>]+>'), ' ');
  final RegExpMatch? key =
      RegExp(r'api_key=([A-Za-z0-9_-]{8,})').firstMatch(text) ??
      RegExp(
        r'"(?:apiKey|api_key)"\s*:\s*"([A-Za-z0-9_-]{8,})"',
      ).firstMatch(text) ??
      RegExp(
        r'api[_ ]?key\s*[:#]\s*"?([A-Za-z0-9_-]{8,})"?',
        caseSensitive: false,
      ).firstMatch(stripped);
  final RegExpMatch? user =
      RegExp(r'user_id=(\d+)').firstMatch(text) ??
      RegExp(r'"(?:userId|user_id)"\s*:\s*"?(\d+)"?').firstMatch(text) ??
      // §1148: Account may render the pair as labelled
      // text (User ID: 123 / API key: …) with no = or
      // JSON quotes; that on-screen pair lights Confirm.
      RegExp(
        r'user[_ ]?id\s*[:#]\s*(\d+)',
        caseSensitive: false,
      ).firstMatch(stripped);
  if (key == null || user == null) return null;
  return (userId: user.group(1)!, apiKey: key.group(1)!);
}

/// Whether [uri] is a page the Rule34 capture may read
/// (§686/§687): only Kurosearch — never rule34.xxx, the
/// r34-react demo, Google, or any other site.
bool isRule34CapturePageUrl(Uri uri) {
  final String host = uri.host.toLowerCase();
  return uri.scheme == 'https' &&
      (host == 'kurosearch.com' || host == 'www.kurosearch.com');
}

/// §672: Firebase's transient Google auth handler
/// (`*.firebaseapp.com/__/auth/handler`) is not an
/// interactive sign-in page: when it sits grey after
/// Google instead of returning to Preferences (Okami
/// 2026-12-17), the capture reloads Preferences and then
/// shows the honest manual banner — never a dead grey
/// WebView. accounts.google.com itself stays untouched
/// while the user signs in.
bool isRule34AuthHandlerUrl(Uri uri) {
  final String host = uri.host.toLowerCase();
  return uri.scheme == 'https' &&
      (host.endsWith('.firebaseapp.com') || host.endsWith('.web.app')) &&
      uri.path.contains('/__/auth/');
}

/// Manual-save proof for the Rule34 website session (§502):
/// the check lights only when the loaded Kurosearch
/// Preferences page itself shows the complete API
/// credentials. Signing in alone is not enough, and nothing
/// saves or closes by itself.
bool rule34CaptureSessionReady({String? pageHtml, String? pageUrl}) =>
    parseRule34CredentialsFromPage(pageHtml, pageUrl: pageUrl) != null;

/// §351 anti-grey proof: a finished capture page with almost
/// no visible text (the grey/blank SPA after the Google
/// round-trip) or a Google "browser may not be secure" block
/// needs the honest fallback banner instead of sitting grey
/// forever. A normal Preferences page carries plenty of
/// text and never trips this.
bool rule34CaptureNeedsFallback({String? pageHtml, String? pageUrl}) {
  final String html = (pageHtml ?? '').toLowerCase();
  if (html.contains('this browser or app may not be secure') ||
      html.contains('disallowed_useragent') ||
      html.contains('couldn\'t sign you in')) {
    return true;
  }
  if (pageUrl == null) return false;
  final Uri? uri = Uri.tryParse(pageUrl);
  if (uri == null || !isRule34CapturePageUrl(uri)) return false;
  if (parseRule34CredentialsFromPage(pageHtml, pageUrl: pageUrl) != null) {
    return false;
  }
  // §527: judge the *body* only. The SPA shell's head
  // (title/meta) and <noscript> boilerplate carried enough
  // text to pass the old whole-document count, so the grey
  // blank page never raised the fallback banner (phone
  // 2026-12-16: grey Preferences, dim check, no banner).
  final RegExpMatch? body = RegExp(
    r'<body[^>]*>([\s\S]*?)</body>',
  ).firstMatch(html);
  final String text = (body?.group(1) ?? html)
      .replaceAll(RegExp(r'<script[\s\S]*?</script>'), ' ')
      .replaceAll(RegExp(r'<style[\s\S]*?</style>'), ' ')
      .replaceAll(RegExp(r'<noscript[\s\S]*?</noscript>'), ' ')
      .replaceAll(RegExp(r'<[^>]+>'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return text.length < 20;
}

/// §527 grey-page recovery, run only on the Kurosearch
/// origin: Kurosearch is a cached PWA, and a stale service
/// worker / app-shell cache can leave Preferences a grey
/// blank in the WebView. Drop that origin's service
/// workers and Cache Storage (never localStorage, where
/// Preferences itself keeps its values), then the caller
/// reloads Preferences once.
const String rule34CaptureRecoveryScript = r'''
(async () => {
  try {
    if (navigator.serviceWorker) {
      const regs = await navigator.serviceWorker.getRegistrations();
      await Promise.all(regs.map((r) => r.unregister()));
    }
  } catch (_) {}
  try {
    if (window.caches) {
      const keys = await caches.keys();
      await Promise.all(keys.map((k) => caches.delete(k)));
    }
  } catch (_) {}
  return 'recovered';
})()
''';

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

/// §688 Kurosearch supertags (help: a supertag is a
/// collection of tags; its count is how many tags are in
/// it; an exclude supertag saves your turnoffs between
/// visits). Like favourites they live locally in the app
/// (the site keeps them locally / Google Drive optional).
/// Search syntax: `super:<name>` expands to its tags,
/// `-super:<name>` excludes every member, `~super:<name>`
/// makes every member optional, `+super:<name>` includes.
/// Members may carry their own +/-/~ modifier, kept when
/// the supertag itself has no outer modifier.
class KurosearchSupertags {
  KurosearchSupertags._();

  static final KurosearchSupertags instance = KurosearchSupertags._();

  static const String _key = 'kurosearchSupertags.v1';

  Map<String, List<String>>? _cache;

  static String normalizeName(String name) =>
      name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '_');

  Future<Map<String, List<String>>> all() async {
    final Map<String, List<String>>? cached = _cache;
    if (cached != null) {
      return {for (final e in cached.entries) e.key: List.of(e.value)};
    }
    Map<String, List<String>> loaded = {};
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_key);
      if (raw != null && raw.isNotEmpty) {
        final Object? decoded = jsonDecode(raw);
        if (decoded is Map) {
          loaded = {
            for (final MapEntry<dynamic, dynamic> entry in decoded.entries)
              if (entry.value is List)
                normalizeName('${entry.key}'): [
                  for (final Object? tag in entry.value as List)
                    if ('$tag'.trim().isNotEmpty) '$tag'.trim(),
                ],
          };
        }
      }
    } on Object {
      loaded = {};
    }
    _cache = loaded;
    return {for (final e in loaded.entries) e.key: List.of(e.value)};
  }

  Future<void> save(String name, List<String> tags) async {
    final Map<String, List<String>> current = await all();
    final String key = normalizeName(name);
    final List<String> members = [
      for (final String tag in tags)
        if (tag.trim().isNotEmpty) tag.trim(),
    ];
    if (key.isEmpty || members.isEmpty) {
      current.remove(key);
    } else {
      current[key] = members;
    }
    _cache = current;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(current));
    } on Object {
      // In-memory state still applies this run.
    }
  }

  Future<void> remove(String name) => save(name, const []);
}

/// §688 pure supertag expansion. Unknown supertags are
/// reported, never silently dropped or searched as tags.
({String tags, List<String> unknown}) expandRule34Supertags(
  String tags,
  Map<String, List<String>> supertags,
) {
  final List<String> out = [];
  final List<String> unknown = [];
  for (final String raw in tags.trim().split(RegExp(r'\s+'))) {
    if (raw.isEmpty) continue;
    final RegExpMatch? match = RegExp(
      r'^([+\-~])?super:(.+)$',
      caseSensitive: false,
    ).firstMatch(raw);
    if (match == null) {
      out.add(raw);
      continue;
    }
    final String? outer = match.group(1);
    final String name = KurosearchSupertags.normalizeName(match.group(2)!);
    final List<String>? members = supertags[name];
    if (members == null || members.isEmpty) {
      unknown.add(name);
      continue;
    }
    for (final String member in members) {
      if (outer == null) {
        out.add(member);
      } else if (outer == '+') {
        out.add(member.startsWith(RegExp(r'[+\-~]')) ? member : '+$member');
      } else {
        // Outer - / ~ wins over a member's own modifier.
        out.add('$outer${member.replaceFirst(RegExp(r'^[+\-~]'), '')}');
      }
    }
  }
  return (tags: out.join(' '), unknown: unknown);
}
