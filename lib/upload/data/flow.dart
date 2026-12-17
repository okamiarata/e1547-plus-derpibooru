import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/data/content_type.dart';
import 'package:e1547/upload/data/targets.dart';

/// §652 (Okami, 2026-12-17): Submit opens organically instead
/// of showing the whole giant interface at once.
///
/// Step 1 chooses Single upload, Multi upload, or an extra
/// category that fits neither (FANBOX Plan, Itaku
/// Commissions, a SoFurry 3D model, an F-List character…).
/// Step 2 (single/multi only) chooses the content type —
/// Artwork, Video, Music, Writing, plus Animation and Comic,
/// which already existed. Step 3 is the form, and its
/// "Upload to" list only shows sources available for the
/// chosen single/multi + type filter instead of every account
/// with an incompatibility reason.
///
/// Future slots named by Okami, deliberately not implemented
/// in §652: itch.io publishing (apps/games) and Custom Host
/// uploads as their own first-step category. Custom Hosts are
/// never mixed into Single/Multi here; [SubmitExtraCategory]
/// is where both land when Okami asks for them. No upload
/// route is invented in this file — availability is the wired
/// routes plus the preparation panels §640–§647 already built.

/// A first-step extra category: a submission kind that is
/// neither a normal single upload nor a multi-upload/series.
/// Choosing one presets the existing panel for that source
/// (its fields and draft data are the §640–§647 ones) and
/// jumps straight to the form with only that source listed.
enum SubmitExtraCategory {
  fanboxPlan(
    'FANBOX Plan',
    'fanbox.cc',
    'A FANBOX support plan (name, amount, cover, fan card), '
        'not a post.',
  ),
  itakuCommission(
    'Itaku Commission',
    'itaku.ee',
    'A commission offer/request/adopt/YCH listing on Itaku.',
  ),
  itakuTag('Itaku Tag', 'itaku.ee', 'Create or edit an Itaku tag.'),
  flistCharacter(
    'F-List character',
    'f-list.net',
    'Create an F-List character profile.',
  ),
  newgroundsGame(
    'Newgrounds Game',
    'newgrounds.com',
    'A Flash/HTML5 game submission (own work only).',
  ),
  newgroundsDump(
    'Newgrounds Dump',
    'newgrounds.com',
    'A Newgrounds Dump file share.',
  ),
  sofurry3d(
    'SoFurry 3D model',
    'sofurry.com',
    'A 3D model submission on SoFurry.',
  ),
  weasylCharacter(
    'Weasyl Character',
    'weasyl.com',
    'A Weasyl character profile.',
  ),
  deviantartSell(
    'DeviantArt Sell',
    'deviantart.com',
    'Sell a deviation on DeviantArt.',
  ),
  deviantartDreamUp(
    'DeviantArt DreamUp (AI)',
    'deviantart.com',
    'A DreamUp AI generation on DeviantArt — only ever '
        'chosen explicitly, never a default.',
  ),
  pixivCollections(
    'Pixiv Collections',
    'pixiv.net',
    'A Pixiv collection of works.',
  ),
  pawpalzPoll('PawPalz Poll', 'pawpalz.us', 'A poll post on PawPalz (18+).'),

  /// Future slot (Okami): itch.io publishing is apps/games
  /// and lands here later. Shown disabled with the honest
  /// reason; choosing it is impossible and nothing is sent.
  itchIo(
    'itch.io',
    'itch.io',
    'itch.io publishing (apps/games) comes later as its own '
        'category — publish on itch.io for now.',
  );

  const SubmitExtraCategory(this.label, this.host, this.description);

  final String label;

  /// Favicon host shown on the category card.
  final String host;

  final String description;

  /// Whether an account on [host] can prepare this category.
  bool matchesHost(String host) => switch (this) {
    SubmitExtraCategory.fanboxPlan => isFanboxHost(host),
    SubmitExtraCategory.itakuCommission ||
    SubmitExtraCategory.itakuTag => isItakuHost(host),
    SubmitExtraCategory.flistCharacter => isFListHost(host),
    SubmitExtraCategory.newgroundsGame ||
    SubmitExtraCategory.newgroundsDump => isNewgroundsHost(host),
    SubmitExtraCategory.sofurry3d => isSoFurryHost(host),
    SubmitExtraCategory.weasylCharacter => isWeasylHost(host),
    SubmitExtraCategory.deviantartSell ||
    SubmitExtraCategory.deviantartDreamUp => isDeviantArtHost(host),
    SubmitExtraCategory.pixivCollections => isPixivHost(host),
    SubmitExtraCategory.pawpalzPoll => isPawpalzHost(host),
    SubmitExtraCategory.itchIo => isItchHost(host),
  };

  /// Whether the category can be chosen at all. itch.io is a
  /// future slot: visible, disabled, honest.
  bool get enabled => this != SubmitExtraCategory.itchIo;

  static SubmitExtraCategory? fromName(String? name) {
    for (final SubmitExtraCategory category in values) {
      if (category.name == name) return category;
    }
    return null;
  }
}

/// The extra categories worth showing for [identities]: one
/// per matching account family, plus the itch.io future slot,
/// which always shows disabled so its place is visible.
List<SubmitExtraCategory> submitExtraCategoriesFor(
  Iterable<Identity> identities,
) {
  final List<Identity> listed = uploadTargetIdentities(identities);
  return [
    for (final SubmitExtraCategory category in SubmitExtraCategory.values)
      if (category == SubmitExtraCategory.itchIo ||
          listed.any((identity) => category.matchesHost(identity.host)))
        category,
  ];
}

/// Content types [host]'s Submit panel/route can prepare.
/// This is the step-3 availability filter: a source whose
/// family cannot take the chosen type at all does not appear
/// in "Upload to" (before §652 it appeared disabled with the
/// reason, which made the list giant). Account-level blocks
/// (no API key, guest, route not wired) still show on the
/// tile for sources that do appear.
Set<UploadContentType> submitPanelContentTypes(String host) {
  if (isPhilomenaHost(host) || isDanbooruUploadHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.animation,
      UploadContentType.video,
    };
  }
  if (isFurAffinityHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.animation,
      UploadContentType.music,
      UploadContentType.writing,
    };
  }
  if (isBlueskyHost(host)) return const {UploadContentType.artwork};
  if (isDeviantArtHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.animation,
      UploadContentType.video,
      UploadContentType.writing,
    };
  }
  if (isPixivHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.comic,
      UploadContentType.writing,
    };
  }
  if (isItakuHost(host)) {
    return const {UploadContentType.artwork, UploadContentType.video};
  }
  if (isFanboxHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.video,
      UploadContentType.music,
      UploadContentType.writing,
    };
  }
  if (isWildDreamHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.comic,
      UploadContentType.writing,
      UploadContentType.video,
    };
  }
  if (isSheezyHost(host)) {
    return const {UploadContentType.artwork, UploadContentType.writing};
  }
  if (isTumblrHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.animation,
      UploadContentType.video,
      UploadContentType.music,
      UploadContentType.writing,
    };
  }
  if (isNewgroundsHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.animation,
      UploadContentType.video,
      UploadContentType.music,
      UploadContentType.writing,
    };
  }
  if (isPawpalzHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.video,
      UploadContentType.writing,
    };
  }
  if (isSoFurryHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.animation,
      UploadContentType.video,
      UploadContentType.music,
      UploadContentType.writing,
      UploadContentType.comic,
    };
  }
  if (isInkbunnyHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.animation,
      UploadContentType.music,
      UploadContentType.writing,
      UploadContentType.comic,
    };
  }
  if (isWeasylHost(host)) {
    return const {
      UploadContentType.artwork,
      UploadContentType.writing,
      UploadContentType.music,
      UploadContentType.video,
    };
  }
  // F-List is extra-category only (character); BOOTH, itch.io,
  // Reddit, Twitter and Custom Hosts have no Single/Multi
  // Submit presence (§652: Custom Host uploads get their own
  // first-step category later, never mixed in here).
  return const {};
}

/// Whether [host] takes several files as one post/series on
/// the site (wired or preparation panel). One-file-per-post
/// families disappear from the multi list instead of showing
/// disabled.
bool submitHostTakesMulti(String host) =>
    isBlueskyHost(host) ||
    isSoFurryHost(host) ||
    isInkbunnyHost(host) ||
    isPixivHost(host) ||
    isItakuHost(host) ||
    isDeviantArtHost(host) ||
    isWildDreamHost(host);

/// Whether [identity] appears in step 3's "Upload to" for the
/// chosen filter: listed (§651 omissions stay out), its family
/// takes [contentType], it takes multi when [multiUpload],
/// and e926 keeps its Safe-only rule.
bool isSubmitSourceAvailable(
  Identity identity, {
  required UploadContentType contentType,
  required bool multiUpload,
  String rating = 'safe',
}) {
  if (!isUploadTargetListed(identity)) return false;
  if (isE926Host(identity.host) && rating != 'safe') return false;
  if (!submitPanelContentTypes(identity.host).contains(contentType)) {
    return false;
  }
  if (multiUpload && !submitHostTakesMulti(identity.host)) return false;
  return true;
}

/// The step-3 source list for one filter, in account order.
/// With [extra] chosen, only that category's source family
/// appears.
List<Identity> submitAvailableSources(
  Iterable<Identity> identities, {
  required UploadContentType contentType,
  required bool multiUpload,
  String rating = 'safe',
  SubmitExtraCategory? extra,
}) {
  final List<Identity> listed = uploadTargetIdentities(identities);
  if (extra != null) {
    return listed
        .where((identity) => extra.matchesHost(identity.host))
        .toList();
  }
  return listed
      .where(
        (identity) => isSubmitSourceAvailable(
          identity,
          contentType: contentType,
          multiUpload: multiUpload,
          rating: rating,
        ),
      )
      .toList();
}
