import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';

/// A site the app knows how to talk to, offered as a preset when
/// adding a source instead of typing a host URL by hand.
///
/// Picking a preset fills the host field, so the form knows from the
/// start whether the site needs an API key and a website session —
/// no going back to edit the source afterwards.
class SourcePreset {
  const SourcePreset({required this.name, required this.host});

  /// Display name in the picker.
  final String name;

  /// The site's host URL.
  final String host;

  /// Whether the site speaks the Philomena API (Derpibooru, Tantabus
  /// and the other boorus) instead of the e621/Danbooru API.
  bool get isPhilomena => isPhilomenaHost(host);

  /// Whether the site is FurAffinity (HTML scraping, no API — the
  /// login is the `a` + `b` website session cookies).
  bool get isFurAffinity => isFurAffinityHost(host);
}

/// The sites the app supports, in picker order.
const List<SourcePreset> sourcePresets = [
  SourcePreset(name: 'e621', host: 'https://e621.net'),
  SourcePreset(name: 'e926', host: 'https://e926.net'),
  SourcePreset(name: 'Derpibooru', host: 'https://derpibooru.org'),
  SourcePreset(name: 'Tantabus', host: 'https://tantabus.ai'),
  SourcePreset(name: 'Furbooru', host: 'https://furbooru.org'),
  SourcePreset(name: 'Ponybooru', host: 'https://ponybooru.org'),
  // Danbooru family, not Philomena: blep.art answers the e621 v2
  // API exactly like e621, so no adapter is needed and
  // isPhilomena is false for it automatically.
  SourcePreset(name: 'blep.art', host: 'https://blep.art'),
  // FurAffinity has no API at all: the adapter scrapes the site's
  // HTML with the `a` + `b` website session cookies, so
  // isFurAffinity is true for it and isPhilomena false.
  SourcePreset(name: 'FurAffinity', host: 'https://furaffinity.net'),
];

/// The preset for [host] (a full URL or a bare hostname), or `null`
/// when the host is not one of the known sites.
SourcePreset? sourcePresetForHost(String host) {
  final String normalized;
  try {
    normalized = normalizeHostUrl(host);
  } on FormatException {
    return null;
  }
  for (final SourcePreset preset in sourcePresets) {
    if (normalizeHostUrl(preset.host) == normalized) return preset;
  }
  return null;
}
