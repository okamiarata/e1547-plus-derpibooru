import 'dart:convert';

import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/data/content_type.dart';
import 'package:e1547/upload/data/flist.dart';
import 'package:e1547/upload/data/tumblr.dart';
import 'package:e1547/upload/data/pawpalz.dart';

/// §642 (Okami, 2026-12-16): multi-upload / series in Submit.
///
/// Some sources take several files as one post or series
/// (SoFurry multi-upload, Inkbunny multi-file submissions,
/// Pixiv multi-page, Itaku multi-image, Bluesky up to 4 images
/// in one post). Turning multi-upload on must disable every
/// source that cannot take it, with the reason, and deselect
/// it — the same rule §640 applies to content types.
///
/// Capability is what the app's *wired* routes accept, never
/// invented: today only Bluesky's wired route really sends
/// several files in one post (`app.bsky.embed.images`, max 4).
/// SoFurry / Inkbunny / Pixiv / Itaku support multi on the
/// site, but their upload routes are not wired in the app, so
/// they show disabled saying exactly that (a sanitized HAR of
/// the multi submit flow is what wires them — see the §642
/// delivery). Philomena, Danbooru, FurAffinity, DeviantArt and
/// Weasyl are one file per post on the site itself.
///
/// Per file the form carries what SoFurry's multi-upload asks
/// per slot: title, description (required there), type
/// (Drawing/Comic/Animation/Other), age (Clean/Mature/Adult),
/// tags (5 recommended there) and thumbnail; the series level
/// keeps the shared title/tags/thumbnail/description, the
/// publish-immediately choice and apply-rating-to-all.

/// SoFurry per-file submission type in multi-upload.
enum UploadItemType {
  drawing('Drawing'),
  comic('Comic'),
  animation('Animation'),
  model3d('3D Model'),
  other('Other');

  const UploadItemType(this.label);

  final String label;

  static UploadItemType fromName(String? name) =>
      UploadItemType.values.firstWhere(
        (type) => type.name == name,
        orElse: () => UploadItemType.drawing,
      );
}

/// SoFurry per-file age rating in multi-upload. The form's
/// shared rating picker adapts onto it (safe→Clean,
/// suggestive/questionable→Mature, explicit→Adult) when
/// apply-rating-to-all is on.
enum UploadItemAge {
  clean('Clean'),
  mature('Mature'),
  adult('Adult');

  const UploadItemAge(this.label);

  final String label;

  static UploadItemAge fromName(String? name) => UploadItemAge.values
      .firstWhere((age) => age.name == name, orElse: () => UploadItemAge.clean);

  /// The age a shared rating word adapts to.
  static UploadItemAge fromRatingWord(String ratingWord) =>
      switch (ratingWord) {
        'explicit' => UploadItemAge.adult,
        'suggestive' || 'questionable' => UploadItemAge.mature,
        _ => UploadItemAge.clean,
      };
}

/// SoFurry individual-submission category (Okami capture
/// 2026-12-16): Artwork/Writing/Photography/Music/Video/3D/
/// Games, per file.
enum UploadItemCategory {
  artwork('Artwork'),
  writing('Writing'),
  photography('Photography'),
  music('Music'),
  video('Video'),
  model3d('3D'),
  games('Games');

  const UploadItemCategory(this.label);

  final String label;

  static UploadItemCategory fromName(String? name) =>
      UploadItemCategory.values.firstWhere(
        (c) => c.name == name,
        orElse: () => UploadItemCategory.artwork,
      );
}

/// SoFurry per-file privacy: Private/Unlisted/Public.
enum UploadItemPrivacy {
  private('Private'),
  unlisted('Unlisted'),
  public('Public');

  const UploadItemPrivacy(this.label);

  final String label;

  static UploadItemPrivacy fromName(String? name) =>
      UploadItemPrivacy.values.firstWhere(
        (p) => p.name == name,
        orElse: () => UploadItemPrivacy.public,
      );
}

/// One file of a multi-upload/series, with its own metadata.
/// [fileName] is the stored draft file name when the item
/// comes from a saved draft, else the picked file's name;
/// [thumbnail] is NoteImage JSON (file/URL/post) or empty.
class UploadMultiItem {
  const UploadMultiItem({
    required this.fileName,
    this.title = '',
    this.description = '',
    this.tags = '',
    this.type = UploadItemType.drawing,
    this.age = UploadItemAge.clean,
    this.thumbnail = '',
    this.category = UploadItemCategory.artwork,
    this.privacy = UploadItemPrivacy.public,
    this.purchaseLink = '',
    this.folders = '',
    this.optimize = true,
    this.pixelPerfect = false,
    this.allowDownloads = true,
    this.allowComments = true,
    this.workInProgress = false,
    this.advertisement = false,
    this.inkbunny = '',
    this.weasyl = '',
    this.itaku = '',
    this.pixiv = '',
    this.fanbox = '',
    this.wilddream = '',
    this.flist = '',
    this.sheezy = '',
    this.tumblr = '',
    this.channels = '',
    this.newgrounds = '',
    this.pawpalz = '',
    this.deviantart = '',
    this.submitExtra = '',
  });

  final String fileName;
  final String title;

  /// Required per file on SoFurry multi-upload.
  final String description;

  /// Per-item tag text; empty inherits the series tags.
  final String tags;

  final UploadItemType type;
  final UploadItemAge age;

  /// Per-item thumbnail as NoteImage JSON, empty = none.
  final String thumbnail;

  /// SoFurry individual fields, per file: category, privacy,
  /// purchase link, folders (names, comma-separated until a
  /// wired route can list the account's folders), optimize /
  /// pixel-perfect rendering, downloads and comments
  /// switches, WIP and advertisement marks. Tags accept
  /// commas, Enter or spaces (5+ recommended there).
  final UploadItemCategory category;
  final UploadItemPrivacy privacy;
  final String purchaseLink;
  final String folders;
  final bool optimize;
  final bool pixelPerfect;
  final bool allowDownloads;
  final bool allowComments;
  final bool workInProgress;
  final bool advertisement;

  /// §642 Inkbunny submission details JSON, carried on the
  /// first series item (submission-level there).
  final String inkbunny;

  /// §642 Weasyl submission details JSON, first item.
  final String weasyl;

  /// §643 Itaku submission details JSON, first item.
  final String itaku;

  /// §643 Pixiv submission details JSON, first item.
  final String pixiv;

  /// §644 FANBOX submission details JSON, first item.
  final String fanbox;

  /// §644 WildDream submission details JSON, first item.
  final String wilddream;

  /// §645 F-List character details JSON, first item.
  final String flist;

  /// §646 Sheezy/Tumblr/channel details JSON, first item.
  final String sheezy;
  final String tumblr;
  final String channels;
  final String newgrounds;
  final String pawpalz;

  /// §652 DeviantArt panel JSON (submit type + details),
  /// first item.
  final String deviantart;

  /// §652 first-step extra category name (SubmitExtraCategory)
  /// when this draft is an extra, empty for single/multi.
  /// Carried in the existing multi-items JSON column, so no
  /// database migration; older drafts infer it from the panel
  /// types instead.
  final String submitExtra;

  UploadMultiItem copyWith({
    String? fileName,
    String? title,
    String? description,
    String? tags,
    UploadItemType? type,
    UploadItemAge? age,
    String? thumbnail,
    UploadItemCategory? category,
    UploadItemPrivacy? privacy,
    String? purchaseLink,
    String? folders,
    bool? optimize,
    bool? pixelPerfect,
    bool? allowDownloads,
    bool? allowComments,
    bool? workInProgress,
    bool? advertisement,
    String? inkbunny,
    String? weasyl,
    String? itaku,
    String? pixiv,
    String? fanbox,
    String? wilddream,
    String? flist,
    String? sheezy,
    String? tumblr,
    String? channels,
    String? newgrounds,
    String? pawpalz,
    String? deviantart,
    String? submitExtra,
  }) => UploadMultiItem(
    fileName: fileName ?? this.fileName,
    title: title ?? this.title,
    description: description ?? this.description,
    tags: tags ?? this.tags,
    type: type ?? this.type,
    age: age ?? this.age,
    thumbnail: thumbnail ?? this.thumbnail,
    category: category ?? this.category,
    privacy: privacy ?? this.privacy,
    purchaseLink: purchaseLink ?? this.purchaseLink,
    folders: folders ?? this.folders,
    optimize: optimize ?? this.optimize,
    pixelPerfect: pixelPerfect ?? this.pixelPerfect,
    allowDownloads: allowDownloads ?? this.allowDownloads,
    allowComments: allowComments ?? this.allowComments,
    workInProgress: workInProgress ?? this.workInProgress,
    advertisement: advertisement ?? this.advertisement,
    inkbunny: inkbunny ?? this.inkbunny,
    weasyl: weasyl ?? this.weasyl,
    itaku: itaku ?? this.itaku,
    pixiv: pixiv ?? this.pixiv,
    fanbox: fanbox ?? this.fanbox,
    wilddream: wilddream ?? this.wilddream,
    flist: flist ?? this.flist,
    sheezy: sheezy ?? this.sheezy,
    tumblr: tumblr ?? this.tumblr,
    channels: channels ?? this.channels,
    newgrounds: newgrounds ?? this.newgrounds,
    pawpalz: pawpalz ?? this.pawpalz,
    deviantart: deviantart ?? this.deviantart,
    submitExtra: submitExtra ?? this.submitExtra,
  );

  Map<String, dynamic> toJson() => {
    'file_name': fileName,
    'title': title,
    'description': description,
    'tags': tags,
    'type': type.name,
    'age': age.name,
    'thumbnail': thumbnail,
    'category': category.name,
    'privacy': privacy.name,
    'purchase_link': purchaseLink,
    'folders': folders,
    'optimize': optimize,
    'pixel_perfect': pixelPerfect,
    'allow_downloads': allowDownloads,
    'allow_comments': allowComments,
    'wip': workInProgress,
    'advertisement': advertisement,
    'inkbunny': inkbunny,
    'weasyl': weasyl,
    'itaku': itaku,
    'pixiv': pixiv,
    'fanbox': fanbox,
    'wilddream': wilddream,
    'flist': flist,
    'sheezy': sheezy,
    'tumblr': tumblr,
    'channels': channels,
    'newgrounds': newgrounds,
    'pawpalz': pawpalz,
    'deviantart': deviantart,
    'submit_extra': submitExtra,
  };

  factory UploadMultiItem.fromJson(Map<String, dynamic> json) =>
      UploadMultiItem(
        fileName: json['file_name'] as String? ?? '',
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        tags: json['tags'] as String? ?? '',
        type: UploadItemType.fromName(json['type'] as String?),
        age: UploadItemAge.fromName(json['age'] as String?),
        thumbnail: json['thumbnail'] as String? ?? '',
        category: UploadItemCategory.fromName(json['category'] as String?),
        privacy: UploadItemPrivacy.fromName(json['privacy'] as String?),
        purchaseLink: json['purchase_link'] as String? ?? '',
        folders: json['folders'] as String? ?? '',
        optimize: json['optimize'] as bool? ?? true,
        pixelPerfect: json['pixel_perfect'] as bool? ?? false,
        allowDownloads: json['allow_downloads'] as bool? ?? true,
        allowComments: json['allow_comments'] as bool? ?? true,
        workInProgress: json['wip'] as bool? ?? false,
        advertisement: json['advertisement'] as bool? ?? false,
        inkbunny: json['inkbunny'] as String? ?? '',
        weasyl: json['weasyl'] as String? ?? '',
        itaku: json['itaku'] as String? ?? '',
        pixiv: json['pixiv'] as String? ?? '',
        fanbox: json['fanbox'] as String? ?? '',
        wilddream: json['wilddream'] as String? ?? '',
        flist: json['flist'] as String? ?? '',
        sheezy: json['sheezy'] as String? ?? '',
        tumblr: json['tumblr'] as String? ?? '',
        channels: json['channels'] as String? ?? '',
        newgrounds: json['newgrounds'] as String? ?? '',
        pawpalz: json['pawpalz'] as String? ?? '',
        deviantart: json['deviantart'] as String? ?? '',
        submitExtra: json['submit_extra'] as String? ?? '',
      );
}

/// The multi items column (JSON list) as items; malformed or
/// empty reads as no items, never a crash.
List<UploadMultiItem> uploadMultiItemsFromJson(String raw) {
  if (raw.trim().isEmpty) return const [];
  try {
    final Object? decoded = jsonDecode(raw);
    if (decoded is List) {
      return [
        for (final Object? item in decoded)
          if (item is Map)
            UploadMultiItem.fromJson(item.cast<String, dynamic>()),
      ];
    }
  } on FormatException {
    return const [];
  }
  return const [];
}

String uploadMultiItemsToJson(List<UploadMultiItem> items) =>
    jsonEncode([for (final UploadMultiItem item in items) item.toJson()]);

/// Most files one multi post takes on [host] through the
/// wired route, or null when multi is not wired/possible.
int? uploadMultiMaxItems(String host) =>
    isBlueskyHost(host) ? blueskyUploadMaxImages : null;

/// Bluesky `app.bsky.embed.images` lexicon cap.
const int blueskyUploadMaxImages = 4;

/// Tags SoFurry recommends per file in multi-upload.
const int soFurryMultiRecommendedTags = 5;

/// Why [host] cannot take a multi-upload/series, or null when
/// its wired route really sends several files as one post.
/// Account-level blocks live in `uploadTargetGuard`.
String? uploadMultiBlockReason(String host, UploadContentType type) {
  if (isBlueskyHost(host)) {
    return type == UploadContentType.artwork
        ? null
        : 'Bluesky multi-upload is images only (up to '
              '$blueskyUploadMaxImages in one post) — no '
              '${type.label.toLowerCase()} series.';
  }
  if (isSoFurryHost(host)) {
    return 'SoFurry supports multi-upload/series on the site, '
        'but its upload route is not wired in the app yet — '
        'a sanitized HAR of the multi submit flow wires it.';
  }
  if (isInkbunnyHost(host)) {
    return 'Inkbunny supports multi-file submissions on the '
        'site (up to $inkbunnyMultiMaxFiles files/pages), '
        'but its upload route is not wired in the app yet — '
        'a sanitized HAR of the multi submit flow wires it.';
  }
  if (isPixivHost(host)) {
    return 'Pixiv supports multi-page works on the site, but '
        'it has no official upload API for third-party apps.';
  }
  if (isPawpalzHost(host)) {
    return 'PawPalz posts are prepared in the PawPalz panel, but its route is not wired yet — a sanitized HAR wires it.';
  }
  if (isFanboxHost(host)) {
    return 'FANBOX posts are prepared in the FANBOX panel, '
        'but its upload route is not wired in the app yet '
        '— a sanitized HAR of the create-post flow wires it.';
  }
  if (isFListHost(host)) {
    return 'F-List character images (up to $fListImagesMax) '
        'are prepared in the F-List panel, but its '
        'create-character route is not wired in the app '
        'yet — a sanitized HAR of that flow wires it.';
  }
  if (isWildDreamHost(host)) {
    return 'WildDream Collection Comic is a series on the '
        'site, but its upload route is not wired in the '
        'app yet — a sanitized HAR of the submit flow '
        'wires it.';
  }
  if (isSheezyHost(host)) {
    return 'Sheezy.Art Journal/Literature/Artwork are '
        'prepared in the Sheezy panel, but its upload '
        'route is not wired in the app yet — a sanitized '
        'HAR of the submit flow wires it.';
  }
  if (isTumblrHost(host)) {
    return 'Tumblr posting needs your own registered '
        'Tumblr app (OAuth) and is not wired in the app '
        'yet — the Tumblr panel prepares the post.';
  }
  if (isNewgroundsHost(host)) {
    return 'Newgrounds Game/Animation/Audio/Art/Dump/'
        'Blog are prepared in the Newgrounds panel, but '
        'its upload route is not wired in the app yet — '
        'a sanitized HAR of the submit flow wires it.';
  }
  if (isItakuHost(host)) {
    return 'Itaku supports multi-image posts on the site, '
        'but its upload route is not wired in the app yet — '
        'a sanitized HAR of the submit flow wires it.';
  }
  if (isDeviantArtHost(host)) {
    return 'DeviantArt multi takes up to 10 files on the '
        'site, but its multi route is not wired in the app '
        'yet — a sanitized HAR of the multi submit flow '
        'wires it. Single Deviation uploads today.';
  }
  if (isPhilomenaHost(host) ||
      isDanbooruUploadHost(host) ||
      isFurAffinityHost(host) ||
      isWeasylHost(host)) {
    return 'One file per post here — no multi-upload/series. '
        'Turn multi-upload off to select this source.';
  }
  return 'Multi-upload/series is not supported for this host.';
}

/// Validates a multi set for one target: at least two files,
/// the wired cap, and every file's type/format/size. Null
/// when acceptable.
String? validateUploadMultiForTarget({
  required Identity identity,
  required UploadContentType type,
  required List<({String fileName, int fileSize})> files,
}) {
  final String? block = uploadMultiBlockReason(identity.host, type);
  if (block != null) return block;
  if (files.length < 2) {
    return 'Multi-upload needs at least 2 files — add another '
        'file or turn multi-upload off.';
  }
  final int? max = uploadMultiMaxItems(identity.host);
  if (max != null && files.length > max) {
    return '${identity.host} takes at most $max files in one '
        'multi post; this series has ${files.length}. Remove '
        '${files.length - max} or split the series.';
  }
  for (final ({String fileName, int fileSize}) file in files) {
    final String? error = validateUploadFileForTarget(
      identity: identity,
      type: type,
      fileName: file.fileName,
      fileSize: file.fileSize,
    );
    if (error != null) return '${file.fileName}: $error';
  }
  return null;
}

/// Per-item problems SoFurry's multi form would reject or
/// warn about, keyed by item index: description is required
/// per file there; fewer than the recommended tags warns but
/// does not block (returned as warnings, not errors).
({List<String> errors, List<String> warnings}) soFurryMultiItemProblems(
  List<UploadMultiItem> items, {
  List<int> fileSizes = const [],
}) {
  final List<String> errors = [];
  final List<String> warnings = [];
  for (int i = 0; i < items.length; i++) {
    final UploadMultiItem item = items[i];
    final String label = item.title.trim().isNotEmpty
        ? item.title.trim()
        : item.fileName;
    if (i < fileSizes.length) {
      final String? formatError = validateSoFurryMultiFile(
        fileName: item.fileName,
        fileSize: fileSizes[i],
      );
      if (formatError != null) {
        errors.add('File ${i + 1} ($label): $formatError');
      }
    }
    if (item.description.trim().isEmpty) {
      errors.add(
        'File ${i + 1} ($label): SoFurry requires a '
        'description for every file in multi-upload.',
      );
    }
    final int tagCount = item.tags
        .split(RegExp(r'[\s,]+'))
        .where((tag) => tag.trim().isNotEmpty)
        .length;
    if (tagCount < soFurryMultiRecommendedTags) {
      warnings.add(
        'File ${i + 1} ($label): SoFurry recommends '
        '$soFurryMultiRecommendedTags tags per file '
        '(this one has $tagCount).',
      );
    }
  }
  return (errors: errors, warnings: warnings);
}

/// SoFurry multi-upload accepted formats and per-file size
/// caps in MB, from Okami's capture of the SoFurry form
/// (2026-12-16): images 50, audio 100, video 500, GIF 100,
/// text 20, 3D models 30.
const Map<String, int> soFurryMultiFormatLimitsMb = {
  'jpeg': 50,
  'jpg': 50,
  'png': 50,
  'mp3': 100,
  'ogg': 100,
  'webm': 500,
  'mp4': 500,
  'gif': 100,
  'txt': 20,
  'html': 20,
  'glb': 30,
  'gltf': 30,
};

/// Why [fileName]/[fileSize] would be rejected by SoFurry
/// multi-upload, or null when it fits its format cap.
String? validateSoFurryMultiFile({
  required String fileName,
  required int fileSize,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  final int? capMb = soFurryMultiFormatLimitsMb[extension];
  if (capMb == null) {
    return 'SoFurry multi-upload does not accept .$extension '
        'files (jpeg/jpg/png, mp3/ogg, webm/mp4, gif, '
        'txt/html, glb/gltf).';
  }
  if (fileSize > capMb * 1024 * 1024) {
    return 'SoFurry multi-upload caps .$extension at '
        '$capMb MB and this file is larger.';
  }
  return null;
}

/// Inkbunny multi-file limits, from Okami's capture of the
/// Inkbunny form (2026-12-16): up to 104 files/pages, an
/// optional thumbnail of at most 300×300, PNG/JPEG/GIF/SWF/
/// FLV/MP4/MP3/DOC/JSON/RTF/TXT, 144 megapixels and 100 MB
/// per file; bulk ZIP upload only with the account's
/// permission for it.
const int inkbunnyMultiMaxFiles = 104;
const int inkbunnyThumbnailMaxSide = 300;
const int inkbunnyUploadMaxMegapixels = 144;
const int inkbunnyUploadMaxFileSizeMb = 100;
const Set<String> inkbunnyUploadExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'swf',
  'flv',
  'mp4',
  'mp3',
  'doc',
  'json',
  'rtf',
  'txt',
};

/// Why an Inkbunny multi set would be rejected, or null when
/// it fits: file/page count, per-file format and 100 MB cap,
/// 144 MP when the image dimensions are known, and the
/// optional thumbnail's 300×300 cap when its size is known.
/// Bulk ZIP is a separate account permission there — a ZIP
/// in the set is refused unless [bulkZipPermitted].
String? validateInkbunnyMultiFiles({
  required List<({String fileName, int fileSize, int? width, int? height})>
  files,
  ({int width, int height})? thumbnailSize,
  bool bulkZipPermitted = false,
}) {
  if (files.length > inkbunnyMultiMaxFiles) {
    return 'Inkbunny takes at most $inkbunnyMultiMaxFiles '
        'files/pages in one submission; this series has '
        '${files.length}.';
  }
  for (final file in files) {
    final String extension = file.fileName.split('.').last.toLowerCase();
    if (extension == 'zip' && !bulkZipPermitted) {
      return '${file.fileName}: Inkbunny bulk ZIP upload '
          'needs the account permission for it.';
    }
    if (extension != 'zip' && !inkbunnyUploadExtensions.contains(extension)) {
      return '${file.fileName}: Inkbunny does not accept '
          '.$extension files (PNG/JPEG/GIF/SWF/FLV/MP4/MP3/'
          ' DOC/JSON/RTF/TXT).';
    }
    if (file.fileSize > inkbunnyUploadMaxFileSizeMb * 1024 * 1024) {
      return '${file.fileName}: Inkbunny caps files at '
          '$inkbunnyUploadMaxFileSizeMb MB and this file is '
          'larger.';
    }
    final int? width = file.width;
    final int? height = file.height;
    if (width != null &&
        height != null &&
        width * height > inkbunnyUploadMaxMegapixels * 1000000) {
      return '${file.fileName}: Inkbunny caps images at '
          '$inkbunnyUploadMaxMegapixels megapixels.';
    }
  }
  if (thumbnailSize != null &&
      (thumbnailSize.width > inkbunnyThumbnailMaxSide ||
          thumbnailSize.height > inkbunnyThumbnailMaxSide)) {
    return 'Inkbunny thumbnail is at most '
        '${inkbunnyThumbnailMaxSide}x$inkbunnyThumbnailMaxSide.';
  }
  return null;
}

/// Series tags plus every item's own tags, de-duplicated in
/// order — what a one-post multi destination (Bluesky
/// hashtags) sends when items carry their own tags.
List<String> mergedUploadMultiTags({
  required List<String> seriesTags,
  required List<UploadMultiItem> items,
}) {
  final List<String> merged = [];
  void add(String tag) {
    final String clean = tag.trim().toLowerCase();
    if (clean.isNotEmpty && !merged.contains(clean)) merged.add(clean);
  }

  seriesTags.forEach(add);
  for (final UploadMultiItem item in items) {
    item.tags.split(RegExp(r'[\s,]+')).forEach(add);
  }
  return merged;
}

/// §642 Inkbunny submission details (Okami capture
/// 2026-12-16): type, character sheet, scraps, required
/// title, description up to 100k, keywords (min 4, commas,
/// underscores; sex/species/themes/other groups), rating
/// checkboxes general/nudity/violence/sexual/strong, pools,
/// friends-only, block guests, keyword suggestions, lock
/// comments, visibility hidden/visible and notify watchers.
/// The route is not wired yet (HAR), so these prepare and
/// validate exactly what the form asks, like SoFurry's.
enum InkbunnySubmissionType {
  artwork('Artwork'),
  animation('Animation'),
  music('Music'),
  writing('Writing'),
  photography('Photography'),
  other('Other');

  const InkbunnySubmissionType(this.label);
  final String label;

  static InkbunnySubmissionType fromName(String? name) =>
      InkbunnySubmissionType.values.firstWhere(
        (t) => t.name == name,
        orElse: () => InkbunnySubmissionType.artwork,
      );
}

enum InkbunnyRatingFlag {
  general('General'),
  nudity('Nudity'),
  violence('Violence'),
  sexual('Sexual themes'),
  strong('Strong sexual themes');

  const InkbunnyRatingFlag(this.label);
  final String label;

  static InkbunnyRatingFlag? fromName(String name) {
    for (final InkbunnyRatingFlag flag in InkbunnyRatingFlag.values) {
      if (flag.name == name) return flag;
    }
    return null;
  }
}

enum InkbunnyVisibility {
  visible('Visible'),
  hidden('Hidden');

  const InkbunnyVisibility(this.label);
  final String label;

  static InkbunnyVisibility fromName(String? name) =>
      InkbunnyVisibility.values.firstWhere(
        (v) => v.name == name,
        orElse: () => InkbunnyVisibility.visible,
      );
}

const int inkbunnyDescriptionMaxChars = 100000;
const int inkbunnyKeywordsMin = 4;

/// Tappable Inkbunny keyword groups: sex / species /
/// themes / other, underscores inside multi-word keywords.
const Map<String, List<String>> inkbunnyKeywordGroups = {
  'Sex': ['male', 'female', 'herm', 'transgender', 'intersex'],
  'Species': [
    'canine',
    'feline',
    'equine',
    'dragon',
    'rabbit',
    'fox',
    'wolf',
    'original_species',
  ],
  'Themes': [
    'romance',
    'comedy',
    'fantasy',
    'sci_fi',
    'slice_of_life',
    'character_sheet',
  ],
  'Other': ['solo', 'duo', 'group', 'commission', 'ych', 'adoptable'],
};

class InkbunnySubmissionDetails {
  const InkbunnySubmissionDetails({
    this.type = InkbunnySubmissionType.artwork,
    this.characterSheet = false,
    this.scraps = false,
    this.title = '',
    this.description = '',
    this.keywords = '',
    this.ratingFlags = const {InkbunnyRatingFlag.general},
    this.pools = '',
    this.friendsOnly = false,
    this.blockGuests = false,
    this.keywordSuggestions = true,
    this.lockComments = false,
    this.visibility = InkbunnyVisibility.visible,
    this.notifyWatchers = true,
  });

  final InkbunnySubmissionType type;
  final bool characterSheet;
  final bool scraps;

  /// Required on Inkbunny.
  final String title;

  /// Up to [inkbunnyDescriptionMaxChars] characters.
  final String description;

  /// Comma-separated, underscores inside a keyword, at
  /// least [inkbunnyKeywordsMin].
  final String keywords;
  final Set<InkbunnyRatingFlag> ratingFlags;

  /// Pool names/ids, comma-separated until a wired route
  /// can list the account's pools.
  final String pools;
  final bool friendsOnly;
  final bool blockGuests;
  final bool keywordSuggestions;
  final bool lockComments;
  final InkbunnyVisibility visibility;
  final bool notifyWatchers;

  List<String> get keywordList => [
    for (final String raw in keywords.split(','))
      if (raw.trim().isNotEmpty) raw.trim().replaceAll(' ', '_'),
  ];

  /// Problems the Inkbunny form would reject, in order.
  List<String> get problems => [
    if (title.trim().isEmpty) 'Inkbunny requires a title.',
    if (description.length > inkbunnyDescriptionMaxChars)
      'Inkbunny description is at most '
          '$inkbunnyDescriptionMaxChars characters '
          '(${description.length} written).',
    if (keywordList.length < inkbunnyKeywordsMin)
      'Inkbunny needs at least $inkbunnyKeywordsMin keywords, '
          'comma-separated with underscores '
          '(this one has ${keywordList.length}).',
    if (ratingFlags.isEmpty)
      'Tick at least one Inkbunny rating checkbox '
          '(general/nudity/violence/sexual/strong).',
  ];

  InkbunnySubmissionDetails copyWith({
    InkbunnySubmissionType? type,
    bool? characterSheet,
    bool? scraps,
    String? title,
    String? description,
    String? keywords,
    Set<InkbunnyRatingFlag>? ratingFlags,
    String? pools,
    bool? friendsOnly,
    bool? blockGuests,
    bool? keywordSuggestions,
    bool? lockComments,
    InkbunnyVisibility? visibility,
    bool? notifyWatchers,
  }) => InkbunnySubmissionDetails(
    type: type ?? this.type,
    characterSheet: characterSheet ?? this.characterSheet,
    scraps: scraps ?? this.scraps,
    title: title ?? this.title,
    description: description ?? this.description,
    keywords: keywords ?? this.keywords,
    ratingFlags: ratingFlags ?? this.ratingFlags,
    pools: pools ?? this.pools,
    friendsOnly: friendsOnly ?? this.friendsOnly,
    blockGuests: blockGuests ?? this.blockGuests,
    keywordSuggestions: keywordSuggestions ?? this.keywordSuggestions,
    lockComments: lockComments ?? this.lockComments,
    visibility: visibility ?? this.visibility,
    notifyWatchers: notifyWatchers ?? this.notifyWatchers,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'character_sheet': characterSheet,
    'scraps': scraps,
    'title': title,
    'description': description,
    'keywords': keywords,
    'rating_flags': [for (final f in ratingFlags) f.name],
    'pools': pools,
    'friends_only': friendsOnly,
    'block_guests': blockGuests,
    'keyword_suggestions': keywordSuggestions,
    'lock_comments': lockComments,
    'visibility': visibility.name,
    'notify_watchers': notifyWatchers,
  };

  factory InkbunnySubmissionDetails.fromJson(Map<String, dynamic> json) =>
      InkbunnySubmissionDetails(
        type: InkbunnySubmissionType.fromName(json['type'] as String?),
        characterSheet: json['character_sheet'] as bool? ?? false,
        scraps: json['scraps'] as bool? ?? false,
        title: json['title'] as String? ?? '',
        description: json['description'] as String? ?? '',
        keywords: json['keywords'] as String? ?? '',
        ratingFlags: {
          for (final Object? name in (json['rating_flags'] as List? ?? []))
            if (name is String && InkbunnyRatingFlag.fromName(name) != null)
              InkbunnyRatingFlag.fromName(name)!,
        },
        pools: json['pools'] as String? ?? '',
        friendsOnly: json['friends_only'] as bool? ?? false,
        blockGuests: json['block_guests'] as bool? ?? false,
        keywordSuggestions: json['keyword_suggestions'] as bool? ?? true,
        lockComments: json['lock_comments'] as bool? ?? false,
        visibility: InkbunnyVisibility.fromName(json['visibility'] as String?),
        notifyWatchers: json['notify_watchers'] as bool? ?? true,
      );

  String toJsonString() => jsonEncode(toJson());

  static InkbunnySubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return InkbunnySubmissionDetails.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
