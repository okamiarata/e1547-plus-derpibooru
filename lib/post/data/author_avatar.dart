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
  return '$name/${username.trim().toLowerCase()}';
}

void registerAuthorAvatar({
  required String host,
  required String? username,
  required String? avatarUrl,
}) {
  if (username == null || username.trim().isEmpty) return;
  if (avatarUrl == null || avatarUrl.trim().isEmpty) return;
  _authorAvatars[_authorAvatarKey(host, username)] = avatarUrl.trim();
}

/// The registered profile image for [username] on [host]
/// (a source URL or bare hostname), or any registered host
/// when the post carries no source URL (FurAffinity list
/// partials historically had none).
String? authorAvatarFor({String? host, required String? username}) {
  if (username == null || username.trim().isEmpty) return null;
  if (host != null && host.trim().isNotEmpty) {
    final String? exact = _authorAvatars[_authorAvatarKey(host, username)];
    if (exact != null) return exact;
  }
  final String suffix = '/${username.trim().toLowerCase()}';
  for (final MapEntry<String, String> entry in _authorAvatars.entries) {
    if (entry.key.endsWith(suffix)) return entry.value;
  }
  return null;
}
