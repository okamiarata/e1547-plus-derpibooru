import 'package:shared_preferences/shared_preferences.dart';

/// Author profile images seen in list/detail payloads, by
/// source host + username. The Post model carries no avatar
/// field, so text/audio covers read it back from here for
/// the cover -> author profile -> source icon fallback
/// (Okami, 2026-12-09: DeviantArt readings showed neither
/// the author profile nor the source icon).
final Map<String, String> _authorAvatars = {};

String _authorAvatarKey(String host, String username) {
  String name = host.trim().toLowerCase();
  final Uri? uri = Uri.tryParse(name);
  if (uri != null && uri.host.isNotEmpty) name = uri.host;
  if (name.startsWith('www.')) name = name.substring(4);
  // §270: artist names match across space/underscore/
  // hyphen spellings (owner line vs JSON credit).
  final String user = username
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  return '$name/$user';
}

void registerAuthorAvatar({
  required String host,
  required String? username,
  required String? avatarUrl,
}) {
  if (username == null || username.trim().isEmpty) return;
  if (avatarUrl == null || avatarUrl.trim().isEmpty) return;
  final String key = _authorAvatarKey(host, username);
  // §279: a local file/URL override wins over the JSON.
  if (!_authorAvatarOverrides.containsKey(key)) {
    _authorAvatars[key] = avatarUrl.trim();
  }
}

/// The registered profile image for [username] on [host]
/// (a source URL or bare hostname), or any registered host
/// when the post carries no source URL (FurAffinity list
/// partials historically had none).
String? authorAvatarFor({String? host, required String? username}) {
  if (username == null || username.trim().isEmpty) return null;
  if (host != null && host.trim().isNotEmpty) {
    // §501: exact source only. Falling back to any host
    // with the same username painted one source's avatar
    // (DevTools/DeviantArt) on every other source.
    return _authorAvatars[_authorAvatarKey(host, username)];
  }
  final String suffix =
      '/${username.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_')}';
  for (final MapEntry<String, String> entry in _authorAvatars.entries) {
    if (entry.key.endsWith(suffix)) return entry.value;
  }
  return null;
}

/// §279: local profile-image override for an artist whose
/// JSON carries none — chosen by file or URL in the artist
/// row, persisted on this device per host+artist, and used
/// by Profile. A JSON/spec image still wins when present
/// at read time unless the user set an override after.
final Map<String, String> _authorAvatarOverrides = {};
bool _authorAvatarOverridesLoaded = false;
const String _authorAvatarOverridesKey = 'authorAvatarOverrides.v1';

Future<void> loadAuthorAvatarOverrides() async {
  if (_authorAvatarOverridesLoaded) return;
  _authorAvatarOverridesLoaded = true;
  try {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    for (final String entry
        in prefs.getStringList(_authorAvatarOverridesKey) ?? const []) {
      final int split = entry.indexOf('\n');
      if (split <= 0) continue;
      _authorAvatarOverrides[entry.substring(0, split)] = entry.substring(
        split + 1,
      );
    }
    _authorAvatars.addAll(_authorAvatarOverrides);
  } on Object {
    // A broken override store never blocks the app.
  }
}

Future<void> setAuthorAvatarOverride({
  required String host,
  required String username,
  required String? avatarUrl,
}) async {
  await loadAuthorAvatarOverrides();
  final String key = _authorAvatarKey(host, username);
  if (avatarUrl == null || avatarUrl.trim().isEmpty) {
    _authorAvatarOverrides.remove(key);
    _authorAvatars.remove(key);
  } else {
    _authorAvatarOverrides[key] = avatarUrl.trim();
    _authorAvatars[key] = avatarUrl.trim();
  }
  final SharedPreferences prefs = await SharedPreferences.getInstance();
  await prefs.setStringList(_authorAvatarOverridesKey, [
    for (final MapEntry<String, String> e in _authorAvatarOverrides.entries)
      '${e.key}\n${e.value}',
  ]);
}

bool hasAuthorAvatarOverride({
  required String host,
  required String username,
}) => _authorAvatarOverrides.containsKey(_authorAvatarKey(host, username));

/// §353: the one avatar resolution every surface shares —
/// the profile's own URL when it has one, else the exact
/// URL the post detail already showed (registered from the
/// JSON/spec/item), so Profile/Contacts never fall back to
/// the generic icon while detail shows the real image.
String? resolvedAuthorAvatar({
  String? host,
  required String? username,
  String? avatarUrl,
}) {
  if (avatarUrl != null && avatarUrl.trim().isNotEmpty) {
    return avatarUrl.trim();
  }
  return authorAvatarFor(host: host, username: username);
}
