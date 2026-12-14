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

SubscriptionClass subscriptionClassOf(String tags) {
  final String value = tags.trim().toLowerCase();
  final int colon = value.indexOf(':');
  if (colon > 0) {
    final String prefix = value.substring(0, colon);
    if (_artistPrefixes.contains(prefix)) {
      return SubscriptionClass.artists;
    }
    if (_poolPrefixes.contains(prefix)) return SubscriptionClass.pools;
  }
  return SubscriptionClass.tags;
}

/// Display name for an artist subscription: the part after
/// the artist prefix (`user:1311076570` → `1311076570`).
String subscriptionArtistName(String tags) {
  final String value = tags.trim();
  final int colon = value.indexOf(':');
  if (colon > 0 &&
      _artistPrefixes.contains(value.substring(0, colon).toLowerCase())) {
    return value.substring(colon + 1).replaceFirst('!', '');
  }
  return value;
}

/// Normalizes a value typed while adding in [cls] so it is
/// stored in a shape that classifies back into that class.
String subscriptionValueForClass(SubscriptionClass cls, String value) {
  final String trimmed = value.trim();
  if (trimmed.isEmpty || subscriptionClassOf(trimmed) == cls) {
    return trimmed;
  }
  return switch (cls) {
    SubscriptionClass.artists => 'user:$trimmed',
    SubscriptionClass.pools => 'pool:$trimmed',
    SubscriptionClass.tags => trimmed,
  };
}
