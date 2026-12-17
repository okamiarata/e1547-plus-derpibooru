import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/data/bluesky.dart';
import 'package:e1547/upload/data/client.dart';
import 'package:e1547/upload/data/content_type.dart';
import 'package:e1547/upload/data/deviantart.dart';
import 'package:e1547/upload/data/furaffinity.dart';
import 'package:e1547/upload/data/sheezy.dart';
import 'package:e1547/upload/data/tumblr.dart';
import 'package:e1547/upload/data/newgrounds.dart';
import 'package:e1547/upload/data/pawpalz.dart';

/// §641 (Okami, 2026-12-16): one canonical Submit form,
/// adapted automatically to each destination's equivalents —
/// the user never re-types the same information under another
/// name. Explicit is Pixiv's R-18, Danbooru's `e`, FurAffinity's
/// Adult, Bluesky's `sexual` label and DeviantArt's
/// mature/strict; tags, title, description, sources,
/// anonymity, thumbnail and content type/category adapt the
/// same way.
///
/// This is the single source both the per-destination preview
/// on the Upload page and the actual upload calls read, so
/// what the preview says will be sent is what is sent. No
/// route is invented: a host with no wired upload (Pixiv)
/// still shows its equivalents, marked not sent.
/// §651: a per-source Submit field left empty inherits the
/// global field; writing in it customizes only that source.
/// Applies to every repeated global element (title,
/// description, tags, sources, thumbnail, file).
String uploadFieldOrGlobal(String perSource, String global) =>
    perSource.trim().isEmpty ? global : perSource;

class UploadAdaptation {
  const UploadAdaptation({
    required this.host,
    required this.wired,
    required this.ratingLabel,
    required this.title,
    required this.description,
    required this.tags,
    required this.sources,
    required this.anonymousLabel,
    required this.thumbnailLabel,
    required this.categoryLabel,
    required this.notes,
  });

  final String host;

  /// Whether the app has a wired upload route for this host.
  final bool wired;

  /// The rating as this destination names/sends it.
  final String ratingLabel;

  /// Title as sent, or null when the destination has no title
  /// field (the note says where it went instead).
  final String? title;

  /// Description / post text / artist comments as sent.
  final String description;

  /// Tags/keywords/hashtags as sent, in destination format.
  final List<String> tags;

  /// Sources as sent (already capped per destination).
  final List<String> sources;

  final String anonymousLabel;
  final String thumbnailLabel;

  /// Content type as this destination categories it.
  final String categoryLabel;

  /// Every adaptation applied, in plain words, for the
  /// per-destination preview.
  final List<String> notes;
}

/// Rating synonyms a user may type as tags; the picker is the
/// canonical rating, so these never travel as tags and never
/// contradict it on the destination.
const Set<String> uploadRatingSynonyms = {
  'safe',
  'suggestive',
  'questionable',
  'explicit',
  'general',
  'mature',
  'adult',
  'r-18',
  'r18',
  'r-18g',
  'all_ages',
  'all-ages',
};

String _cap(String word) =>
    word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);

List<String> _tokens(String tagText) {
  final List<String> tokens = [];
  for (final String raw in tagText.split(RegExp(r'[\s,]+'))) {
    final String token = raw
        .trim()
        .replaceFirst(RegExp(r'^#+'), '')
        .toLowerCase();
    if (token.isEmpty) continue;
    if (!tokens.contains(token)) tokens.add(token);
  }
  return tokens;
}

bool _isRatingSynonym(String token) =>
    uploadRatingSynonyms.contains(token) ||
    uploadRatingSynonyms.contains(token.replaceAll(' ', '_'));

/// Drops namespace prefixes (`artist:name` → `name`) for
/// destinations with flat keywords/hashtags.
String _flat(String token) {
  final int colon = token.indexOf(':');
  return colon > 0 ? token.substring(colon + 1) : token;
}

List<String> _dedupe(Iterable<String> values) {
  final List<String> out = [];
  for (final String value in values) {
    if (value.isEmpty) continue;
    if (!out.contains(value)) out.add(value);
  }
  return out;
}

String _fileStem(String fileName) =>
    fileName.replaceAll(RegExp(r'\.[^.]+$'), '').trim();

/// §641 wiki formats: Derpibooru/Philomena namespaces are
/// artist:/creator:/oc:/series:/comic:/spoiler: — species and
/// canon characters are plain tags there. e621 categories are
/// artist/character/species/copyright/meta/lore. Convert the
/// other family's namespace instead of sending it verbatim.
String _philomenaTag(String token, String host) {
  final int colon = token.indexOf(':');
  if (colon <= 0) return token.replaceAll('_', ' ');
  final String ns = token.substring(0, colon);
  final String name = token.substring(colon + 1).replaceAll('_', ' ');
  return switch (ns) {
    'character' || 'species' || 'copyright' || 'meta' || 'lore' => name,
    'creator' => host.contains('tantabus') ? 'creator:$name' : 'artist:$name',
    'artist' => host.contains('tantabus') ? 'creator:$name' : 'artist:$name',
    _ => '$ns:$name',
  };
}

String _danbooruTag(String token) {
  final int colon = token.indexOf(':');
  if (colon <= 0) return token;
  final String ns = token.substring(0, colon);
  final String name = token.substring(colon + 1);
  return switch (ns) {
    'oc' => 'character:$name',
    'series' || 'comic' || 'fanfic' => 'copyright:$name',
    'creator' || 'colorist' || 'editor' || 'photographer' => 'artist:$name',
    'spoiler' => name,
    _ => token,
  };
}

/// Adapts the canonical form to [host]'s equivalents.
UploadAdaptation adaptUploadForHost({
  required String host,
  required UploadContentType contentType,
  required String rating,
  required String title,
  required String description,
  required List<String> sources,
  required String tagText,
  required bool anonymous,
  required bool thumbnailChosen,
  String fileName = '',
}) {
  final List<String> notes = [];
  final List<String> tokens = _tokens(tagText);
  final List<String> typedRatings = tokens.where(_isRatingSynonym).toList();
  final List<String> plainTokens = tokens
      .where((token) => !_isRatingSynonym(token))
      .toList();
  if (typedRatings.isNotEmpty) {
    notes.add(
      'Rating word${typedRatings.length == 1 ? '' : 's'} '
      '(${typedRatings.join(', ')}) taken from the picker '
      '(${_cap(rating)}), not sent as tags.',
    );
  }
  final String cleanTitle = title.trim();
  final String cleanDescription = description.trim();
  final String thumbnailLabel = thumbnailChosen
      ? 'Chosen thumbnail previews here; the site generates '
            'its own on upload (no wired route accepts a custom '
            'thumbnail).'
      : 'Site-generated thumbnail.';

  if (isPhilomenaHost(host)) {
    final List<String> tags = _dedupe([
      for (final String token in plainTokens) _philomenaTag(token, host),
      rating,
    ]);
    if (plainTokens.any(
      (token) =>
          token.startsWith('character:') ||
          token.startsWith('species:') ||
          token.startsWith('copyright:'),
    )) {
      notes.add(
        'e621-style character:/species:/copyright: become plain '
        'tags here (artist:/oc: keep their namespace).',
      );
    }
    if (plainTokens.any((token) => token.contains('_'))) {
      notes.add('Underscores become spaces in tag names.');
    }
    notes.add('Rating sent as the “$rating” tag.');
    if (cleanTitle.isNotEmpty) {
      notes.add('No title field here — the title is not sent.');
    }
    final List<String> capped = sources
        .take(philomenaUploadMaxSources)
        .toList();
    if (capped.length < sources.length) {
      notes.add(
        'Sources capped at $philomenaUploadMaxSources '
        '(${sources.length - capped.length} dropped).',
      );
    }
    return UploadAdaptation(
      host: host,
      wired: true,
      ratingLabel: '${_cap(rating)} (rating tag)',
      title: null,
      description: cleanDescription,
      tags: tags,
      sources: capped,
      anonymousLabel: anonymous
          ? 'Posted anonymously.'
          : 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  if (isDanbooruUploadHost(host)) {
    final String letter = danbooruRatingLetter(rating);
    final String label = switch (letter) {
      'e' => 'Explicit (e)',
      'q' => 'Questionable (q)',
      _ => 'Safe (s)',
    };
    if (rating == 'suggestive') {
      notes.add(
        'Suggestive has no own letter here — sent as Questionable (q).',
      );
    }
    if (isE926Host(host) && rating != 'safe') {
      notes.add('e926 only allows Safe uploads.');
    }
    if (cleanTitle.isNotEmpty) {
      notes.add('No title field here — the title is not sent.');
    }
    if (anonymous) {
      notes.add(
        'Anonymous posting does not exist here — posts under your account.',
      );
    }
    final List<String> capped = sources.take(danbooruUploadMaxSources).toList();
    if (capped.length < sources.length) {
      notes.add(
        'Sources capped at $danbooruUploadMaxSources '
        '(${sources.length - capped.length} dropped).',
      );
    }
    return UploadAdaptation(
      host: host,
      wired: true,
      ratingLabel: label,
      title: null,
      description: cleanDescription,
      tags: _dedupe([
        for (final String token in plainTokens) _danbooruTag(token),
      ]),
      sources: capped,
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: [
        ...notes,
        if (plainTokens.any(
          (token) => token.startsWith('oc:') || token.startsWith('series:'),
        ))
          'Derpibooru-style oc:/series: become character:/copyright: here.',
      ],
    );
  }

  if (isFurAffinityHost(host)) {
    final String label = switch (rating) {
      'explicit' => 'Adult',
      'suggestive' || 'questionable' => 'Mature',
      _ => 'General',
    };
    if (rating == 'suggestive' || rating == 'questionable') {
      notes.add('${_cap(rating)} is Mature here.');
    }
    String effectiveTitle = cleanTitle.isNotEmpty
        ? cleanTitle
        : _fileStem(fileName);
    if (cleanTitle.isEmpty && effectiveTitle.isNotEmpty) {
      notes.add('Title taken from the file name (FurAffinity requires one).');
    }
    if (effectiveTitle.length > furAffinityUploadMaxTitleLength) {
      effectiveTitle =
          '${effectiveTitle.substring(0, furAffinityUploadMaxTitleLength - 1)}…';
      notes.add(
        'Title shortened to $furAffinityUploadMaxTitleLength characters.',
      );
    }
    final List<String> keywords = _dedupe([
      for (final String token in plainTokens) _flat(token),
    ]);
    if (plainTokens.any((token) => token.contains(':'))) {
      notes.add(
        'Namespaces (artist:, character:…) dropped — keywords are flat.',
      );
    }
    final String message = [
      if (cleanDescription.isNotEmpty) cleanDescription,
      if (sources.isNotEmpty) 'Sources:\n${sources.join('\n')}',
    ].join('\n\n');
    if (sources.isNotEmpty) {
      notes.add('Sources appended to the description (no source field).');
    }
    if (anonymous) {
      notes.add(
        'Anonymous posting does not exist here — posts under your account.',
      );
    }
    return UploadAdaptation(
      host: host,
      wired: true,
      ratingLabel: label,
      title: effectiveTitle.isEmpty ? null : effectiveTitle,
      description: message,
      tags: keywords,
      sources: const [],
      anonymousLabel: 'Posted under your account.',
      // §643: FurAffinity's form takes an optional custom
      // thumbnail (jpg/png/gif) for every type, but the
      // wired route does not send one yet.
      thumbnailLabel: thumbnailChosen
          ? 'Chosen thumbnail previews here; FurAffinity '
                'accepts an optional custom thumbnail '
                '(JPG/PNG/GIF) but the wired route does not '
                'send it yet, so the site generates its own.'
          : 'No custom thumbnail — FurAffinity generates '
                'one (optional JPG/PNG/GIF thumbnail exists '
                'on the site form).',
      categoryLabel: switch (contentType) {
        UploadContentType.writing => 'Story / Poetry',
        UploadContentType.music => 'Music',
        _ => 'Artwork',
      },
      notes: notes,
    );
  }

  if (isBlueskyHost(host)) {
    final String? label = blueskyUploadSelfLabel(rating);
    final List<String> hashtags = _dedupe([
      for (final String token in plainTokens)
        _flat(token).replaceAll(RegExp(r'[^a-z0-9_]'), '_'),
    ]);
    if (plainTokens.any((token) => token.contains(':'))) {
      notes.add('Namespaces dropped — tags post as hashtags.');
    }
    final List<String> capped = hashtags.take(blueskyUploadMaxTags).toList();
    if (capped.length < hashtags.length) {
      notes.add(
        'Hashtags capped at $blueskyUploadMaxTags '
        '(${hashtags.length - capped.length} dropped).',
      );
    }
    final String text = blueskyUploadText(
      description: cleanDescription,
      tags: capped,
      sources: sources,
    );
    notes.add('Description, sources and hashtags join into the post text.');
    if (cleanTitle.isNotEmpty) {
      notes.add('Title sent as the image alt text.');
    }
    if (anonymous) {
      notes.add(
        'Anonymous posting does not exist here — posts under your account.',
      );
    }
    return UploadAdaptation(
      host: host,
      wired: true,
      ratingLabel: label == null ? 'No content label (safe)' : 'Label: $label',
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: text,
      tags: capped,
      sources: const [],
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  if (isDeviantArtHost(host)) {
    final flags = deviantArtMatureFlags(rating);
    final String label = !flags.isMature
        ? 'Not mature'
        : 'Mature / ${flags.matureLevel} '
              '(${flags.matureClassification.join(', ')})';
    if (rating == 'suggestive' || rating == 'questionable') {
      notes.add('${_cap(rating)} publishes as mature/moderate.');
    }
    String effectiveTitle = cleanTitle.isNotEmpty
        ? cleanTitle
        : _fileStem(fileName);
    if (cleanTitle.isEmpty && effectiveTitle.isNotEmpty) {
      notes.add('Title taken from the file name (DeviantArt requires one).');
    }
    final List<String> tags = _dedupe([
      for (final String token in plainTokens) _flat(token),
    ]);
    if (plainTokens.any((token) => token.contains(':'))) {
      notes.add('Namespaces dropped — tags are plain words.');
    }
    final String comments = [
      if (cleanDescription.isNotEmpty) cleanDescription,
      if (sources.isNotEmpty) 'Sources:\n${sources.join('\n')}',
    ].join('\n\n');
    if (sources.isNotEmpty) {
      notes.add('Sources appended to the artist comments.');
    }
    if (anonymous) {
      notes.add(
        'Anonymous posting does not exist here — posts under your account.',
      );
    }
    return UploadAdaptation(
      host: host,
      wired: true,
      ratingLabel: label,
      title: effectiveTitle.isEmpty ? null : effectiveTitle,
      description: comments,
      tags: tags,
      sources: const [],
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  if (isPixivHost(host)) {
    // No wired route (no official upload API) — equivalents
    // shown so the same form reads correctly there, never sent.
    final String label = switch (rating) {
      'explicit' || 'questionable' => 'R-18',
      _ => 'All ages',
    };
    notes.add(
      '${_cap(rating)} is $label on Pixiv. Upload is not '
      'wired (no official upload API) — nothing is sent; '
      'post from pixiv.net with these equivalents.',
    );
    if (rating == 'suggestive') {
      notes.add(
        'Suggestive stays All ages on Pixiv; Questionable and Explicit are R-18.',
      );
    }
    return UploadAdaptation(
      host: host,
      wired: false,
      ratingLabel: label,
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: cleanDescription,
      tags: _dedupe([for (final String token in plainTokens) _flat(token)]),
      sources: sources,
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  if (isWildDreamHost(host)) {
    notes.add(
      'WildDream upload is not wired in the app yet '
      '(needs a sanitized HAR of the submit flow) — '
      'nothing is sent; the WildDream panel prepares '
      'Artwork/Collection Comic/Article/Video for '
      'manual posting.',
    );
    return UploadAdaptation(
      host: host,
      wired: false,
      ratingLabel: _cap(rating),
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: cleanDescription,
      tags: _dedupe([for (final String token in plainTokens) _flat(token)]),
      sources: sources,
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  if (isFListHost(host)) {
    // §645: adults-only character, no wired route.
    notes.add(
      'F-List is adults-only; character creation is not '
      'wired in the app yet (needs a sanitized HAR of '
      'the create-character flow) — nothing is sent; '
      'the F-List panel prepares name, BBCode '
      'description, avatar, settings, images, profile '
      'info and kinks for manual posting. Under-18 '
      'ages and minor signals are hard-blocked with no '
      'unlock.',
    );
    return UploadAdaptation(
      host: host,
      wired: false,
      ratingLabel: 'Adult',
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: cleanDescription,
      tags: _dedupe([for (final String token in plainTokens) _flat(token)]),
      sources: sources,
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: 'Character',
      notes: notes,
    );
  }

  if (isSheezyHost(host)) {
    final SheezyRating sheezyRating = SheezyRating.fromUploadRating(rating);
    notes.add(
      '${_cap(rating)} is ${sheezyRating.code} '
      '${sheezyRating.label} on Sheezy.Art. Upload is '
      'not wired yet (needs a sanitized HAR) — nothing '
      'is sent; the Sheezy panel prepares '
      'Journal/Literature/Artwork.',
    );
    return UploadAdaptation(
      host: host,
      wired: false,
      ratingLabel: '${sheezyRating.code} ${sheezyRating.label}',
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: cleanDescription,
      tags: _dedupe([for (final String token in plainTokens) _flat(token)]),
      sources: sources,
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  if (isTumblrHost(host)) {
    notes.add(
      'Tumblr posting needs your own registered Tumblr '
      'app (OAuth) and is not wired yet — nothing is '
      'sent; the Tumblr panel prepares the post and '
      'the blog RSS already works in Feeds.',
    );
    return UploadAdaptation(
      host: host,
      wired: false,
      ratingLabel: _cap(rating),
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: cleanDescription,
      tags: _dedupe([for (final String token in plainTokens) _flat(token)]),
      sources: sources,
      anonymousLabel: 'Posted under your blog.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  if (isPawpalzHost(host)) {
    notes.add(
      'PawPalz (18+) posting is not wired yet — no public API/RSS was found; nothing is sent, the PawPalz panel prepares it with the manual website session and a sanitized HAR wires it.',
    );
    return UploadAdaptation(
      host: host,
      wired: false,
      ratingLabel: 'Adults only (18+)',
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: cleanDescription,
      tags: _dedupe([for (final String token in plainTokens) _flat(token)]),
      sources: sources,
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }
  if (isNewgroundsHost(host)) {
    notes.add(
      'Newgrounds upload is not wired yet (needs a '
      'sanitized HAR) — nothing is sent; the '
      'Newgrounds panel prepares Game/Animation/Audio/'
      'Art/Dump/Blog, own work only.',
    );
    return UploadAdaptation(
      host: host,
      wired: false,
      ratingLabel: _cap(rating),
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: cleanDescription,
      tags: _dedupe([
        for (final String token in plainTokens) _flat(token),
      ]).take(newgroundsMaxTags).toList(),
      sources: sources,
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  if (isFanboxHost(host)) {
    // §644: no wired route — equivalents shown, never sent.
    notes.add(
      'FANBOX upload is not wired in the app yet (needs a '
      'sanitized HAR of the create-post flow) — nothing '
      'is sent; the FANBOX panel prepares Blog/Image/'
      'File/Text/Video-music for manual posting.',
    );
    return UploadAdaptation(
      host: host,
      wired: false,
      ratingLabel: _cap(rating),
      title: cleanTitle.isEmpty ? null : cleanTitle,
      description: cleanDescription,
      tags: _dedupe([
        for (final String token in plainTokens) _flat(token),
      ]).take(6).toList(),
      sources: sources,
      anonymousLabel: 'Posted under your account.',
      thumbnailLabel: thumbnailLabel,
      categoryLabel: contentType.label,
      notes: notes,
    );
  }

  return UploadAdaptation(
    host: host,
    wired: false,
    ratingLabel: _cap(rating),
    title: cleanTitle.isEmpty ? null : cleanTitle,
    description: cleanDescription,
    tags: _dedupe(plainTokens),
    sources: sources,
    anonymousLabel: anonymous
        ? 'Anonymous if supported.'
        : 'Under your account.',
    thumbnailLabel: thumbnailLabel,
    categoryLabel: contentType.label,
    notes: [...notes, 'No wired upload route for this host — nothing is sent.'],
  );
}
