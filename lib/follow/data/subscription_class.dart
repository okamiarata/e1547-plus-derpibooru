/// §322 subscription classes: Tags / Pools / Artists.
///
/// Local Subscribe entries are stored as one search string
/// per follow (plus pool-subscription records), with no
/// explicit class column. The class is inferred from the
/// stored shape so old subscriptions are never lost or
/// duplicated: artist prefixes (`user:`, `uploader:`,
/// `artist:`, `creator:`, `author:`) are Artists, pool
/// prefixes (`pool:`, `parent:`, `comic:`) are Pools, and
/// everything else — plain tags and unrecognized queries —
/// falls back honestly to Tags. Artists here are the local
/// Subscribe (§321), distinct from Follow on the source.
enum SubscriptionClass { tags, pools, artists }

const Set<String> _artistPrefixes = {
  'user',
  'uploader',
  'artist',
  'creator',
  'author',
};

const Set<String> _poolPrefixes = {'pool', 'parent', 'comic'};

List<String> _tokens(String tags) =>
    tags.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();

String? _prefixOf(String token) {
  final int colon = token.indexOf(':');
  return colon > 0 ? token.substring(0, colon).toLowerCase() : null;
}

/// §452: a combined artist+tags subscription
/// (`artist:okami animated`, `animated user:okami`) is an
/// Artists subscription wherever the artist token sits; the
/// first artist/pool token in the query decides the class.
SubscriptionClass subscriptionClassOf(String tags) {
  for (final String token in _tokens(tags)) {
    final String? prefix = _prefixOf(token);
    if (prefix == null) continue;
    if (_artistPrefixes.contains(prefix)) {
      return SubscriptionClass.artists;
    }
    if (_poolPrefixes.contains(prefix)) return SubscriptionClass.pools;
  }
  return SubscriptionClass.tags;
}

/// Display name for an artist subscription: the part after
/// the artist prefix (`user:1311076570` → `1311076570`),
/// also inside a combined artist+tags query.
String subscriptionArtistName(String tags) {
  for (final String token in _tokens(tags)) {
    final String? prefix = _prefixOf(token);
    if (prefix != null && _artistPrefixes.contains(prefix)) {
      return token.substring(token.indexOf(':') + 1).replaceFirst('!', '');
    }
  }
  return tags.trim();
}

/// The extra tags of a combined artist+tags subscription
/// (`artist:okami animated` → `animated`); empty for a plain
/// artist subscription.
String subscriptionArtistExtraTags(String tags) {
  final List<String> tokens = _tokens(tags);
  final int artist = tokens.indexWhere((token) {
    final String? prefix = _prefixOf(token);
    return prefix != null && _artistPrefixes.contains(prefix);
  });
  if (artist < 0) return '';
  return [
    for (int i = 0; i < tokens.length; i++)
      if (i != artist) tokens[i],
  ].join(' ');
}

/// Normalizes a value typed while adding in [cls] so it is
/// stored in a shape that classifies back into that class.
String subscriptionValueForClass(SubscriptionClass cls, String value) {
  final String trimmed = value.trim();
  if (trimmed.isEmpty || subscriptionClassOf(trimmed) == cls) {
    return trimmed;
  }
  return switch (cls) {
    // §452: typed in Artists as `okami animated`, the first
    // word is the artist and the rest stay as extra tags.
    SubscriptionClass.artists => () {
      final List<String> tokens = _tokens(trimmed);
      return ['user:${tokens.first}', ...tokens.skip(1)].join(' ');
    }(),
    SubscriptionClass.pools => 'pool:${_tokens(trimmed).first}',
    SubscriptionClass.tags => trimmed,
  };
}
