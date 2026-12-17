import 'package:e1547/shared/shared.dart';

/// §640 (Okami, 2026-12-16): Submit tags either shared by
/// every source or written per source — PostyBirb's model,
/// which the wired upload routes already follow. Switching
/// mode (or content type) never drops typed tags: the shared
/// field and every per-source field keep their text, and a
/// per-source field left empty falls back to the shared tags.
enum UploadTagMode {
  all('All sources'),
  perSource('Per source');

  const UploadTagMode(this.label);

  final String label;

  static UploadTagMode fromName(String? name) => UploadTagMode.values
      .firstWhere((mode) => mode.name == name, orElse: () => UploadTagMode.all);
}

/// The real tag-format reminder shown under each source
/// (PostyBirb's per-website tag rules, as wired here):
/// namespaces, separators, minimums and where the rating
/// travels. `null` for hosts with no wired upload.
String? uploadTagReminder(String host) {
  if (isPhilomenaHost(host)) {
    return 'Tags: artist:name, oc:name — species and canon '
        'characters are plain tags; spaces inside a tag as _ '
        '(pinkie_pie). At least 3 tags including a rating tag '
        '(safe, suggestive, questionable or explicit) and an '
        'artist tag (artist:name or artist_needed); the '
        'rating picker adds it.';
  }
  if (isDanbooruUploadHost(host)) {
    return 'Tags: artist:name, character:name, species:name, '
        'copyright:name — underscores kept (pinkie_pie). '
        'Rating travels separately from the picker, never '
        'as a tag.';
  }
  if (isFurAffinityHost(host)) {
    return 'Keywords: plain words separated by spaces, at '
        'least 3, 500 characters total. No artist: prefix — '
        'FurAffinity keywords are flat; rating travels '
        'separately from the picker.';
  }
  if (isBlueskyHost(host)) {
    return 'Tags post as hashtags (max 8) inside the 300-'
        'character post text; rating becomes a content label '
        'from the picker.';
  }
  if (isDeviantArtHost(host)) {
    return 'Tags: plain words separated by spaces; rating '
        'publishes as the mature flag from the picker.';
  }
  return null;
}
