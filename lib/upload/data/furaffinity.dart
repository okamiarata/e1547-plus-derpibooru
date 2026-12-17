// FurAffinity upload data: the submit form's option lists,
// validation and HTML parsing.
//
// The upload is a 3-step scraped web form, verified against
// PostyBirb's FurAffinity implementation
// (`fur-affinity.website.ts`, `onPostFileSubmission`) and its
// model files (categories, themes, species, genders — the values
// below are copied from those files, which PostyBirb refreshes
// from the live `select[name='cat'|'atype'|'species']` on the
// finalize page):
//
// 1. `GET /submit/` — scrape the form `key` from
//    `#upload_form input[name="key"]` (fallback
//    `#myform input[name="key"]`).
// 2. `POST /submit/upload` (multipart: `key`,
//    `submission_type`, `submission` file) — scrape the second
//    `key` from `#myform input[name="key"]` in the answer.
// 3. `POST /submit/finalize` (urlencoded: `key`, `title`,
//    `message`, `keywords`, `rating`, `atype`, `species`,
//    `gender`, `cat`, `folder_ids`, `scrap`, `lock_comments`) —
//    success is a redirect whose URL contains
//    `?upload-successful`.
//
// The option lists are the site's own values. Categories and
// themes are the full lists; species is a curated subset (the
// site has ~400, most of them individual breeds — the list here
// keeps the common species plus every "(Other)" catch-all, and
// the default `Unspecified / Any` covers anything not listed).
// Folders are NOT a static list: they belong to the account, so
// they are fetched from `GET /controls/submissions`
// (`select[name=assign_folder_id]`, like PostyBirb's login flow)
// when an FA target is selected; an empty folder list just means
// the root gallery.

import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' show parse;

/// One option of a FurAffinity submit-form select: the value the
/// form sends, the label the user sees, and the optgroup it
/// belongs to (null for ungrouped options).
class FurAffinityUploadOption {
  const FurAffinityUploadOption(this.value, this.label, [this.group]);

  final String value;
  final String label;
  final String? group;
}

/// One of the user's folders, fetched from the account (see
/// [furAffinityFoldersFromHtml]): the value the form sends, the
/// label, and the optgroup it belongs to, if any.
typedef FurAffinityFolder = ({String value, String label, String? group});

/// §643 (Okami captures 2026-12-16): FurAffinity's own
/// Submission Type radio — Artwork / Story / Poetry / Music —
/// each with the formats and limits its submit page shows.
/// Story and Poetry share the writing formats; every type
/// allows an optional custom thumbnail (jpg/jpeg/png/gif).
/// Only Artwork is wired in the app today (the scraped
/// 3-step route sends `submission_type: submission`); Story,
/// Poetry and Music need a sanitized HAR of the full
/// submit+finalize flow before their route is wired — their
/// `submission_type` values and finalize fields are not
/// guessed here.
enum FurAffinitySubmissionType {
  artwork('Artwork', 'Drawn or rendered artwork, illustrations and sketches.', {
    'jpg',
    'jpeg',
    'png',
    'gif',
  }),
  story(
    'Story',
    'Short stories, epic tales and other fanciful forms of '
        'creative writing.',
    {'txt', 'doc', 'docx', 'odt', 'rtf', 'pdf'},
  ),
  poetry('Poetry', 'Poetry, prose and alliteration.', {
    'txt',
    'doc',
    'docx',
    'odt',
    'rtf',
    'pdf',
  }),
  music('Music', 'Music, audio logs and rants!', {'mp3', 'wav', 'mid'});

  const FurAffinitySubmissionType(
    this.label,
    this.description,
    this.extensions,
  );

  final String label;
  final String description;

  /// Formats the submit page lists for this type.
  final Set<String> extensions;

  /// Every type caps at the same 10 MB.
  int get maxFileSizeBytes => furAffinityUploadMaxFileSizeBytes;

  /// Optional custom thumbnail formats, same for every type.
  Set<String> get thumbnailExtensions => furAffinityUploadThumbnailExtensions;

  bool get isWriting => this == story || this == poetry;

  /// Whether the app's wired route can send this type today.
  bool get routeWired => this == artwork;

  /// The finalize `cat` value this type implies (Story 13,
  /// Poetry 14, Music 16 in the category list); Artwork keeps
  /// the user's chosen visual category.
  String? get impliedCategory => switch (this) {
    FurAffinitySubmissionType.story => '13',
    FurAffinitySubmissionType.poetry => '14',
    FurAffinitySubmissionType.music => '16',
    FurAffinitySubmissionType.artwork => null,
  };

  String get formatsLabel =>
      (extensions.toList()..sort()).join(', ').toUpperCase();

  /// The type a file name most likely is, or null.
  static FurAffinitySubmissionType? forFileName(String fileName) {
    final String extension = fileName.split('.').last.toLowerCase();
    for (final FurAffinitySubmissionType type in values) {
      if (type.extensions.contains(extension)) return type;
    }
    return null;
  }
}

/// File types FurAffinity accepts for an Artwork upload
/// (capture: jpg, jpeg, png, gif — no WebP, no SVG, no video).
const Set<String> furAffinityUploadAllowedExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
};

/// Optional custom thumbnail formats for every submission
/// type (capture: jpg, jpeg, png, gif).
const Set<String> furAffinityUploadThumbnailExtensions = {
  'jpg',
  'jpeg',
  'png',
  'gif',
};

/// Largest file FurAffinity accepts for any type: 10 MB, the
/// tightest cap of any upload target in the app.
const int furAffinityUploadMaxFileSizeBytes = 10 * 1024 * 1024;

/// Artwork resolution cap before the site resizes down:
/// 3.7 MPix (QHD / WQHD / 1440p / 2K); FA+ members get more.
const int furAffinityUploadMaxPixels = 3700000;

/// Warning when an artwork image will be resized by
/// FurAffinity, or null when it fits (or dimensions unknown).
String? furAffinityResizeWarning({int? width, int? height}) {
  if (width == null || height == null || width <= 0 || height <= 0) {
    return null;
  }
  if (width * height <= furAffinityUploadMaxPixels) return null;
  return 'FurAffinity resizes artwork over 3.7 MPix '
      '(QHD/WQHD/1440p/2K) down to the site limit '
      '(FA+ members get a higher limit) — this image is '
      '${width}x$height. Resize it yourself first to '
      'control the result.';
}

/// Validates a thumbnail file name for FurAffinity, or null.
/// The thumbnail is optional for every type; when chosen it
/// must be jpg/jpeg/png/gif.
String? validateFurAffinityUploadThumbnail(String? fileName) {
  if (fileName == null || fileName.trim().isEmpty) return null;
  final String clean = fileName.split('?').first.split('#').first;
  final String extension = clean.split('.').last.toLowerCase();
  if (!furAffinityUploadThumbnailExtensions.contains(extension)) {
    return 'FurAffinity custom thumbnails must be JPG, PNG '
        'or GIF — not .$extension.';
  }
  return null;
}

/// Whether [bytes] decode as strict UTF-8 (the encoding
/// FurAffinity asks for plain-text Story/Poetry files;
/// anything else corrupts punctuation on the site).
bool furAffinityTextIsUtf8(List<int> bytes) {
  try {
    utf8.decode(bytes);
    return true;
  } on FormatException {
    return false;
  }
}

/// UTF-8 problem for a Story/Poetry .txt file, or null when
/// the file is not plain text or already decodes as UTF-8.
String? furAffinityUtf8Problem({
  required String fileName,
  required List<int>? bytes,
}) {
  if (!fileName.toLowerCase().endsWith('.txt') || bytes == null) {
    return null;
  }
  return furAffinityTextIsUtf8(bytes)
      ? null
      : 'FurAffinity asks plain-text Story/Poetry files in '
            'UTF-8 — this .txt is not, so punctuation would '
            'corrupt. Re-save it as UTF-8 first.';
}

/// Longest title the finalize form accepts (PostyBirb's
/// `TitleField({maxLength: 60})`).
const int furAffinityUploadMaxTitleLength = 60;

/// Longest the space-joined keywords may be in total (PostyBirb
/// enforces the same 500).
const int furAffinityUploadMaxKeywordsLength = 500;

/// Fewest keywords an upload needs (PostyBirb's `TagField` sets
/// `minTags: 3` for FurAffinity).
const int furAffinityUploadMinKeywords = 3;

/// Categories of the finalize form's `cat` select, grouped as on
/// the site (PostyBirb's `FurAffinityCategories`).
const List<FurAffinityUploadOption> furAffinityUploadCategories = [
  FurAffinityUploadOption('1', 'All', 'Visual Art'),
  FurAffinityUploadOption('34', '3D Models', 'Visual Art'),
  FurAffinityUploadOption('2', 'Artwork (Digital)', 'Visual Art'),
  FurAffinityUploadOption('3', 'Artwork (Traditional)', 'Visual Art'),
  FurAffinityUploadOption('4', 'Cel Shading', 'Visual Art'),
  FurAffinityUploadOption('5', 'Crafting', 'Visual Art'),
  FurAffinityUploadOption('6', 'Designs', 'Visual Art'),
  FurAffinityUploadOption('32', 'Food / Recipes', 'Visual Art'),
  FurAffinityUploadOption('8', 'Fursuiting', 'Visual Art'),
  FurAffinityUploadOption('9', 'Icons', 'Visual Art'),
  FurAffinityUploadOption('10', 'Mosaics', 'Visual Art'),
  FurAffinityUploadOption('11', 'Photography', 'Visual Art'),
  FurAffinityUploadOption('36', 'Pixel Art', 'Visual Art'),
  FurAffinityUploadOption('12', 'Sculpting', 'Visual Art'),
  FurAffinityUploadOption('35', 'Virtual Photography', 'Visual Art'),
  FurAffinityUploadOption('37', '2D Animation', 'Animation & Media'),
  FurAffinityUploadOption('38', '3D Animation', 'Animation & Media'),
  FurAffinityUploadOption('39', 'Pixel Animation', 'Animation & Media'),
  FurAffinityUploadOption('7', 'Flash', 'Animation & Media'),
  FurAffinityUploadOption('40', 'Interactive Media', 'Animation & Media'),
  FurAffinityUploadOption('13', 'Story', 'Readable Art'),
  FurAffinityUploadOption('14', 'Poetry', 'Readable Art'),
  FurAffinityUploadOption('15', 'Prose', 'Readable Art'),
  FurAffinityUploadOption('16', 'Music', 'Audio Art'),
  FurAffinityUploadOption('17', 'Podcasts', 'Audio Art'),
  FurAffinityUploadOption('18', 'Skins', 'Downloadable'),
  FurAffinityUploadOption('19', 'Handhelds', 'Downloadable'),
  FurAffinityUploadOption('20', 'Resources', 'Downloadable'),
  FurAffinityUploadOption('21', 'Adoptables', 'Other Stuff'),
  FurAffinityUploadOption('22', 'Auctions', 'Other Stuff'),
  FurAffinityUploadOption('23', 'Contests', 'Other Stuff'),
  FurAffinityUploadOption('24', 'Current Events', 'Other Stuff'),
  FurAffinityUploadOption('26', 'Stockart', 'Other Stuff'),
  FurAffinityUploadOption('27', 'Screenshots', 'Other Stuff'),
  FurAffinityUploadOption('28', 'Scraps', 'Other Stuff'),
  FurAffinityUploadOption('29', 'Wallpaper', 'Other Stuff'),
  FurAffinityUploadOption('30', 'YCH / Sale', 'Other Stuff'),
  FurAffinityUploadOption('31', 'Other', 'Other Stuff'),
];

/// Themes of the finalize form's `atype` select, grouped as on
/// the site (PostyBirb's `FurAffinityThemes`).
const List<FurAffinityUploadOption> furAffinityUploadThemes = [
  FurAffinityUploadOption('1', 'All', 'General Things'),
  FurAffinityUploadOption('2', 'Abstract', 'General Things'),
  FurAffinityUploadOption('3', 'Animal related (non-anthro)', 'General Things'),
  FurAffinityUploadOption('4', 'Anime', 'General Things'),
  FurAffinityUploadOption('5', 'Comics', 'General Things'),
  FurAffinityUploadOption('6', 'Doodle', 'General Things'),
  FurAffinityUploadOption('7', 'Fanart', 'General Things'),
  FurAffinityUploadOption('8', 'Fantasy', 'General Things'),
  FurAffinityUploadOption('9', 'Human', 'General Things'),
  FurAffinityUploadOption('10', 'Portraits', 'General Things'),
  FurAffinityUploadOption('11', 'Scenery', 'General Things'),
  FurAffinityUploadOption('12', 'Still Life', 'General Things'),
  FurAffinityUploadOption('13', 'Tutorials', 'General Things'),
  FurAffinityUploadOption('14', 'Miscellaneous', 'General Things'),
  FurAffinityUploadOption('100', 'General Furry Art', 'Specialty'),
  FurAffinityUploadOption('122', 'ABDL', 'Specialty'),
  FurAffinityUploadOption('101', 'Baby fur', 'Specialty'),
  FurAffinityUploadOption('102', 'Bondage', 'Specialty'),
  FurAffinityUploadOption('103', 'Digimon', 'Specialty'),
  FurAffinityUploadOption('104', 'Fat Furs', 'Specialty'),
  FurAffinityUploadOption('105', 'Fetish Other', 'Specialty'),
  FurAffinityUploadOption('106', 'Fursuit', 'Specialty'),
  FurAffinityUploadOption('119', 'Gore / Macabre Art', 'Specialty'),
  FurAffinityUploadOption('107', 'Hyper', 'Specialty'),
  FurAffinityUploadOption('121', 'Hypnosis', 'Specialty'),
  FurAffinityUploadOption('108', 'Inflation', 'Specialty'),
  FurAffinityUploadOption('109', 'Macro / Micro', 'Specialty'),
  FurAffinityUploadOption('110', 'Muscle', 'Specialty'),
  FurAffinityUploadOption('111', 'My Little Pony / Brony', 'Specialty'),
  FurAffinityUploadOption('112', 'Paw', 'Specialty'),
  FurAffinityUploadOption('113', 'Pokemon', 'Specialty'),
  FurAffinityUploadOption('114', 'Pregnancy', 'Specialty'),
  FurAffinityUploadOption('115', 'Sonic', 'Specialty'),
  FurAffinityUploadOption('116', 'Transformation', 'Specialty'),
  FurAffinityUploadOption('120', 'TF / TG', 'Specialty'),
  FurAffinityUploadOption('117', 'Vore', 'Specialty'),
  FurAffinityUploadOption('118', 'Water Sports', 'Specialty'),
  FurAffinityUploadOption('201', 'Techno', 'Music'),
  FurAffinityUploadOption('202', 'Trance', 'Music'),
  FurAffinityUploadOption('203', 'House', 'Music'),
  FurAffinityUploadOption('204', '90s', 'Music'),
  FurAffinityUploadOption('205', '80s', 'Music'),
  FurAffinityUploadOption('206', '70s', 'Music'),
  FurAffinityUploadOption('207', '60s', 'Music'),
  FurAffinityUploadOption('208', 'Pre-60s', 'Music'),
  FurAffinityUploadOption('209', 'Classical', 'Music'),
  FurAffinityUploadOption('210', 'Game Music', 'Music'),
  FurAffinityUploadOption('211', 'Rock', 'Music'),
  FurAffinityUploadOption('212', 'Pop', 'Music'),
  FurAffinityUploadOption('213', 'Rap', 'Music'),
  FurAffinityUploadOption('214', 'Industrial', 'Music'),
  FurAffinityUploadOption('200', 'Other Music', 'Music'),
];

/// Genders of the finalize form's `gender` select (PostyBirb's
/// `FurAffinityFileSubmission` gender options).
const List<FurAffinityUploadOption> furAffinityUploadGenders = [
  FurAffinityUploadOption('0', 'Any'),
  FurAffinityUploadOption('2', 'Male'),
  FurAffinityUploadOption('3', 'Female'),
  FurAffinityUploadOption('4', 'Herm'),
  FurAffinityUploadOption('11', 'Intersex'),
  FurAffinityUploadOption('8', 'Trans (Male)'),
  FurAffinityUploadOption('9', 'Trans (Female)'),
  FurAffinityUploadOption('10', 'Non-Binary'),
  FurAffinityUploadOption('6', 'Multiple characters'),
  FurAffinityUploadOption('7', 'Other / Not Specified'),
];

/// Species of the finalize form's `species` select: a curated
/// subset of the site's ~400 values (PostyBirb's
/// `FurAffinitySpecies`) — the common species plus every
/// "(Other)" catch-all, with `Unspecified / Any` as the default
/// for anything not listed.
const List<FurAffinityUploadOption> furAffinityUploadSpecies = [
  FurAffinityUploadOption('1', 'Unspecified / Any'),
  FurAffinityUploadOption('6016', 'Wolf', 'Canine'),
  FurAffinityUploadOption('6008', 'Coyote', 'Canine'),
  FurAffinityUploadOption('14117', 'Red Fox', 'Canine'),
  FurAffinityUploadOption('14009', 'Arctic Fox', 'Canine'),
  FurAffinityUploadOption('6072', 'Fennec', 'Canine'),
  FurAffinityUploadOption('14051', 'Gray Fox', 'Canine'),
  FurAffinityUploadOption('14134', 'Silver Fox', 'Canine'),
  FurAffinityUploadOption('6014', 'Husky', 'Canine'),
  FurAffinityUploadOption('6012', 'German Shepherd', 'Canine'),
  FurAffinityUploadOption('14067', 'Labrador', 'Canine'),
  FurAffinityUploadOption('14036', 'Corgi', 'Canine'),
  FurAffinityUploadOption('14129', 'Shiba Inu', 'Canine'),
  FurAffinityUploadOption('14085', 'Maned Wolf', 'Canine'),
  FurAffinityUploadOption('6013', 'Jackal', 'Canine'),
  FurAffinityUploadOption('6011', 'Dingo', 'Canine'),
  FurAffinityUploadOption('14003', 'African Wild Dog', 'Canine'),
  FurAffinityUploadOption('6017', 'Canine (Other)', 'Canine'),
  FurAffinityUploadOption('6010', 'Dog (Other)', 'Canine'),
  FurAffinityUploadOption('6020', 'Housecat', 'Feline'),
  FurAffinityUploadOption('6025', 'Lion', 'Feline'),
  FurAffinityUploadOption('6029', 'Tiger', 'Feline'),
  FurAffinityUploadOption('6024', 'Leopard', 'Feline'),
  FurAffinityUploadOption('6023', 'Jaguar', 'Feline'),
  FurAffinityUploadOption('6021', 'Cheetah', 'Feline'),
  FurAffinityUploadOption('6026', 'Lynx', 'Feline'),
  FurAffinityUploadOption('6028', 'Panther', 'Feline'),
  FurAffinityUploadOption('6062', 'Red Panda', 'Feline'),
  FurAffinityUploadOption('6022', 'Cougar / Puma', 'Feline'),
  FurAffinityUploadOption('6027', 'Ocelot', 'Feline'),
  FurAffinityUploadOption('14127', 'Serval', 'Feline'),
  FurAffinityUploadOption('14137', 'Snow Leopard', 'Feline'),
  FurAffinityUploadOption('6030', 'Feline (Other)', 'Feline'),
  FurAffinityUploadOption('6034', 'Horse', 'Equine'),
  FurAffinityUploadOption('6073', 'Pony', 'Equine'),
  FurAffinityUploadOption('5023', 'Unicorn', 'Equine'),
  FurAffinityUploadOption('12028', 'Pegasus', 'Equine'),
  FurAffinityUploadOption('6019', 'Donkey / Mule', 'Equine'),
  FurAffinityUploadOption('6071', 'Zebra', 'Equine'),
  FurAffinityUploadOption('10009', 'Equine (Other)', 'Equine'),
  FurAffinityUploadOption('4004', 'Western Dragon', 'Dragons'),
  FurAffinityUploadOption('4001', 'Eastern Dragon', 'Dragons'),
  FurAffinityUploadOption('4005', 'Wyvern', 'Dragons'),
  FurAffinityUploadOption('4002', 'Hydra', 'Dragons'),
  FurAffinityUploadOption('4003', 'Serpent Dragon', 'Dragons'),
  FurAffinityUploadOption('12035', 'Water Dragon', 'Dragons'),
  FurAffinityUploadOption('13004', 'Bubble Dragon', 'Dragons'),
  FurAffinityUploadOption('4000', 'Dragon (Other)', 'Dragons'),
  FurAffinityUploadOption('3007', 'Gryphon', 'Mythical'),
  FurAffinityUploadOption('3010', 'Phoenix', 'Mythical'),
  FurAffinityUploadOption('12022', 'Kitsune', 'Mythical'),
  FurAffinityUploadOption('12021', 'Kirin', 'Mythical'),
  FurAffinityUploadOption('12001', 'Angel', 'Mythical'),
  FurAffinityUploadOption('12007', 'Demon', 'Mythical'),
  FurAffinityUploadOption('5011', 'Elf', 'Mythical'),
  FurAffinityUploadOption('12036', 'Werewolf / Lycanthrope', 'Mythical'),
  FurAffinityUploadOption('12002', 'Centaur', 'Mythical'),
  FurAffinityUploadOption('12003', 'Cerberus', 'Mythical'),
  FurAffinityUploadOption('12004', 'Chimera', 'Mythical'),
  FurAffinityUploadOption('12026', 'Minotaur', 'Mythical'),
  FurAffinityUploadOption('5020', 'Satyr', 'Mythical'),
  FurAffinityUploadOption('12020', 'Jackalope', 'Mythical'),
  FurAffinityUploadOption('12016', 'Hippogriff', 'Mythical'),
  FurAffinityUploadOption('6060', 'Raccoon', 'Other animals'),
  FurAffinityUploadOption('6059', 'Rabbit / Hare', 'Other animals'),
  FurAffinityUploadOption('6047', 'Otter', 'Other animals'),
  FurAffinityUploadOption('6069', 'Skunk', 'Other animals'),
  FurAffinityUploadOption('6035', 'Hyena', 'Other animals'),
  FurAffinityUploadOption('6038', 'Kangaroo', 'Other animals'),
  FurAffinityUploadOption('14018', 'Brown Bear', 'Other animals'),
  FurAffinityUploadOption('6052', 'Panda', 'Other animals'),
  FurAffinityUploadOption('6065', 'Mouse', 'Other animals'),
  FurAffinityUploadOption('6061', 'Rat', 'Other animals'),
  FurAffinityUploadOption('6070', 'Squirrel', 'Other animals'),
  FurAffinityUploadOption('6001', 'Bat', 'Other animals'),
  FurAffinityUploadOption('3009', 'Owl', 'Other animals'),
  FurAffinityUploadOption('3004', 'Eagle', 'Other animals'),
  FurAffinityUploadOption('2006', 'Shark', 'Other animals'),
  FurAffinityUploadOption('2002', 'Dolphin', 'Other animals'),
  FurAffinityUploadOption('2003', 'Whale', 'Other animals'),
  FurAffinityUploadOption('7007', 'Turtle / Tortoise', 'Other animals'),
  FurAffinityUploadOption('7006', 'Snake / Serpent', 'Other animals'),
  FurAffinityUploadOption('1001', 'Frog', 'Other animals'),
  FurAffinityUploadOption('6055', 'Human', 'Other animals'),
  FurAffinityUploadOption('5022', 'Tanuki', 'Other animals'),
  FurAffinityUploadOption('5021', 'Sergal', 'Fandom species'),
  FurAffinityUploadOption('11007', 'Protogen', 'Fandom species'),
  FurAffinityUploadOption('11003', 'Dutch Angel Dragon', 'Fandom species'),
  FurAffinityUploadOption('11012', 'Avali', 'Fandom species'),
  FurAffinityUploadOption('5019', 'Pokemon', 'Fandom species'),
  FurAffinityUploadOption('13023', 'Pony (MLP)', 'Fandom species'),
  FurAffinityUploadOption('13001', 'Alicorn (MLP)', 'Fandom species'),
  FurAffinityUploadOption('5004', 'Chocobo', 'Fandom species'),
  FurAffinityUploadOption('5017', 'Moogle', 'Fandom species'),
  FurAffinityUploadOption('5008', 'Digimon', 'Fandom species'),
  FurAffinityUploadOption('3000', 'Avian (Other)', 'Catch-all'),
  FurAffinityUploadOption('7000', 'Reptilian (Other)', 'Catch-all'),
  FurAffinityUploadOption('2000', 'Aquatic (Other)', 'Catch-all'),
  FurAffinityUploadOption('6000', 'Mammal (Other)', 'Catch-all'),
  FurAffinityUploadOption('6058', 'Primate (Other)', 'Catch-all'),
  FurAffinityUploadOption('6067', 'Rodent (Other)', 'Catch-all'),
  FurAffinityUploadOption('6051', 'Mustelid (Other)', 'Catch-all'),
  FurAffinityUploadOption('6042', 'Marsupial (Other)', 'Catch-all'),
  FurAffinityUploadOption('8003', 'Insect (Other)', 'Catch-all'),
  FurAffinityUploadOption('1000', 'Amphibian (Other)', 'Catch-all'),
  FurAffinityUploadOption('5001', 'Alien (Other)', 'Catch-all'),
  FurAffinityUploadOption('5000', 'Exotic (Other)', 'Catch-all'),
  FurAffinityUploadOption('6075', 'Fox (Other)', 'Catch-all'),
  FurAffinityUploadOption('6015', 'Vulpine (Other)', 'Catch-all'),
  FurAffinityUploadOption('6002', 'Bear (Other)', 'Catch-all'),
  FurAffinityUploadOption('6007', 'Bovine (Other)', 'Catch-all'),
  FurAffinityUploadOption('6018', 'Cervine (Other)', 'Catch-all'),
  FurAffinityUploadOption('5025', 'Taur (Other)', 'Catch-all'),
  FurAffinityUploadOption('10002', 'Hybrid Species', 'Catch-all'),
  FurAffinityUploadOption('10004', 'Robot / Android / Cyborg', 'Catch-all'),
  FurAffinityUploadOption('10007', 'Goo / Slime', 'Catch-all'),
  FurAffinityUploadOption('10006', 'Inanimate', 'Catch-all'),
  FurAffinityUploadOption('10008', 'Plant / Fungus', 'Catch-all'),
];

/// Maps the upload form's rating picker word to the finalize
/// form's `rating` value. Note the non-obvious order (PostyBirb's
/// `getRating`): General is `0`, Mature is `2`, Adult is `1`.
String furAffinityRatingValue(String ratingWord) => switch (ratingWord) {
  'suggestive' || 'questionable' => '2',
  'explicit' => '1',
  _ => '0',
};

/// FurAffinity's rating names for the picker word:
/// Safe = General, Suggestive/Questionable = Mature,
/// Explicit = Adult.
String furAffinityRatingLabel(String ratingWord) => switch (ratingWord) {
  'explicit' => 'Adult',
  'suggestive' || 'questionable' => 'Mature',
  _ => 'General',
};

/// Label of an option value in one of the finalize lists.
String furAffinityOptionLabel(
  List<FurAffinityUploadOption> options,
  String value,
) => options
    .firstWhere(
      (option) => option.value == value,
      orElse: () => FurAffinityUploadOption(value, value),
    )
    .label;

/// §643: the FurAffinity finalize step exactly as it will be
/// sent — one builder shared by the upload client and the
/// form's finalize preview, so the preview can never drift
/// from the request. [fields] is the urlencoded finalize
/// body minus the scraped `key` (folder ids travel as
/// repeated `folder_ids[]`, kept apart in [folderIds]).
class FurAffinityFinalizePreview {
  const FurAffinityFinalizePreview({
    required this.type,
    required this.title,
    required this.description,
    required this.keywords,
    required this.ratingWord,
    required this.category,
    required this.theme,
    required this.species,
    required this.gender,
    required this.folderIds,
    required this.folderLabels,
    required this.newFolderName,
    required this.scrap,
    required this.lockComments,
  });

  final FurAffinitySubmissionType type;
  final String title;

  /// Sent as the `message` field; FurAffinity takes BBCode
  /// there and plain text is valid BBCode.
  final String description;
  final List<String> keywords;
  final String ratingWord;
  final String category;
  final String theme;
  final String species;
  final String gender;
  final List<String> folderIds;
  final List<String> folderLabels;

  /// A folder the user wants created. Creating folders is
  /// not a wired route (needs a HAR of the folder controls),
  /// so it previews as a note and is never sent.
  final String newFolderName;
  final bool scrap;
  final bool lockComments;

  String get ratingLabel => furAffinityRatingLabel(ratingWord);
  String get ratingValue => furAffinityRatingValue(ratingWord);
  String get categoryLabel =>
      furAffinityOptionLabel(furAffinityUploadCategories, category);
  String get themeLabel =>
      furAffinityOptionLabel(furAffinityUploadThemes, theme);
  String get speciesLabel =>
      furAffinityOptionLabel(furAffinityUploadSpecies, species);
  String get genderLabel =>
      furAffinityOptionLabel(furAffinityUploadGenders, gender);
  int get keywordsLength => furAffinityKeywordsLength(keywords);

  /// The finalize fields, in send order.
  Map<String, String> get fields => {
    'title': title.trim(),
    'message': description,
    'keywords': keywords.join(' '),
    'rating': ratingValue,
    'atype': theme,
    'species': species,
    'gender': gender,
    'cat': category,
    if (scrap) 'scrap': '1',
    if (lockComments) 'lock_comments': 'on',
  };

  /// Everything that would stop the finalize, in form order.
  List<String> get problems => [
    if (validateFurAffinityUploadTitle(title) case final String e) e,
    if (validateFurAffinityUploadKeywords(keywords) case final String e) e,
    if (!type.routeWired)
      'FurAffinity ${type.label} finalize is not wired yet '
          '(needs a sanitized HAR of its submit+finalize flow).',
  ];

  /// Human preview lines for the form.
  List<String> get lines => [
    'Submission type: ${type.label}',
    'Title: ${title.trim().isEmpty ? '(missing)' : title.trim()} '
        '(${title.trim().length}/$furAffinityUploadMaxTitleLength)',
    'Rating: $ratingLabel',
    'Category: $categoryLabel · Theme: $themeLabel',
    'Species: $speciesLabel · Gender: $genderLabel',
    'Keywords: ${keywords.length} '
        '(min $furAffinityUploadMinKeywords, '
        '$keywordsLength/$furAffinityUploadMaxKeywordsLength '
        'characters, space-separated, underscores kept)',
    'Description: ${description.trim().isEmpty ? '(empty)' : '${description.trim().length} characters, sent as BBCode/plain text'}',
    'Folders: ${folderLabels.isEmpty ? 'root gallery' : folderLabels.join(', ')}'
        '${newFolderName.trim().isEmpty ? '' : ' · new folder "${newFolderName.trim()}" is not created by the app yet (needs a HAR)'}',
    'Scraps: ${scrap ? 'yes' : 'no'} · '
        'Comments: ${lockComments ? 'locked' : 'open'}',
  ];
}

/// Parses the upload form's tag text into FurAffinity keywords.
///
/// Keywords are space-separated words with underscores kept
/// (`pinkie_pie` stays one keyword — PostyBirb's `TagField` uses
/// `spaceReplacer: '_'`), lowercased and de-duplicated, exactly
/// like the Danbooru parsing.
List<String> parseFurAffinityUploadKeywords(String text) {
  final List<String> keywords = [];
  for (final String raw in text.split(RegExp(r'\s+'))) {
    final String keyword = raw.trim().toLowerCase();
    if (keyword.isEmpty) continue;
    if (!keywords.contains(keyword)) keywords.add(keyword);
  }
  return keywords;
}

/// The space-joined keywords' length, for the 500-character cap.
int furAffinityKeywordsLength(List<String> keywords) =>
    keywords.join(' ').length;

/// Validates a picked file for a FurAffinity upload, or `null`
/// when it is acceptable.
String? validateFurAffinityUploadFile({
  required String fileName,
  required int fileSize,
  FurAffinitySubmissionType type = FurAffinitySubmissionType.artwork,
}) {
  final String extension = fileName.split('.').last.toLowerCase();
  if (!type.extensions.contains(extension)) {
    return 'FurAffinity ${type.label} does not accept '
        '.$extension files. Use ${type.formatsLabel}.';
  }
  if (fileSize > type.maxFileSizeBytes) {
    return 'This file is larger than the 10 MB FurAffinity '
        '${type.label} upload limit.';
  }
  return null;
}

/// Validates the title for a FurAffinity upload, or `null` when
/// it is acceptable.
String? validateFurAffinityUploadTitle(String title) {
  if (title.trim().isEmpty) {
    return 'FurAffinity needs a title for the submission.';
  }
  if (title.trim().length > furAffinityUploadMaxTitleLength) {
    return 'The title is longer than '
        '$furAffinityUploadMaxTitleLength characters.';
  }
  return null;
}

/// Validates the parsed keywords for a FurAffinity upload, or
/// `null` when they are acceptable.
String? validateFurAffinityUploadKeywords(List<String> keywords) {
  if (keywords.length < furAffinityUploadMinKeywords) {
    return 'Add at least $furAffinityUploadMinKeywords keywords for '
        'FurAffinity.';
  }
  if (furAffinityKeywordsLength(keywords) >
      furAffinityUploadMaxKeywordsLength) {
    return 'The keywords are longer than '
        '$furAffinityUploadMaxKeywordsLength characters in total.';
  }
  return null;
}

/// The form `key` of a FurAffinity submit page (`/submit/` for
/// the upload step, the finalize page for the finalize step), or
/// `null` when the page has none (not signed in, or the form
/// changed).
///
/// The upload page's form is `#upload_form`; PostyBirb falls back
/// to `#myform` for it, and the finalize page's form is always
/// `#myform`.
String? furAffinityUploadKeyFromHtml(String html, {bool finalize = false}) {
  final Document doc = parse(html);
  final Element? input = finalize
      ? doc.querySelector('#myform input[name="key"]')
      : doc.querySelector('#upload_form input[name="key"]') ??
            doc.querySelector('#myform input[name="key"]');
  final String? value = input?.attributes['value'];
  return value == null || value.isEmpty ? null : value;
}

/// The seconds FurAffinity asks to wait in a flood-protection
/// answer (`Flood protection. Please wait N seconds before trying
/// to upload another submission.`), or `null` when the body is
/// not a flood answer. Same pattern as PostyBirb's
/// `processForRateLimit`.
int? furAffinityUploadFloodSeconds(String body) {
  final RegExpMatch? match = RegExp(
    r'Flood protection\.\s*Please wait\s+(\d+)\s+seconds?\s+before '
    r'trying to upload another submission\.',
    caseSensitive: false,
  ).firstMatch(body);
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

/// The message of a FurAffinity error page (`.redirect-message`,
/// like PostyBirb's `processForError`), or `null` when the page
/// is not an error page.
///
/// A CAPTCHA answer means the account has fewer than 11 gallery
/// submissions: the site only lets established accounts upload
/// through a tool, so the message says so plainly.
String? furAffinityUploadPageError(String html) {
  final Document doc = parse(html);
  final String? message = doc.querySelector('.redirect-message')?.text.trim();
  if (message == null || message.isEmpty) return null;
  if (message.contains('CAPTCHA')) {
    return 'You need at least 11 posts on your account before you '
        'can upload to FurAffinity from the app.';
  }
  return message;
}

/// The user's folders from a `/controls/submissions` page, parsed
/// from `select[name=assign_folder_id]` like PostyBirb's login
/// flow: plain options (skipping the `0` root value) and optgroup
/// children, with the group's label kept. Empty when the page has
/// no folder select (or the account has no folders): the upload
/// then just goes to the root gallery.
List<FurAffinityFolder> furAffinityFoldersFromHtml(String html) {
  final Document doc = parse(html);
  final Element? select = doc.querySelector('select[name="assign_folder_id"]');
  if (select == null) return const [];
  final List<FurAffinityFolder> folders = [];
  void addOptions(Element parent, String? group) {
    for (final Element child in parent.children) {
      if (child.localName == 'option') {
        final String value = child.attributes['value'] ?? '';
        if (value.isEmpty || value == '0') continue;
        final String label = child.text.trim();
        if (label.isEmpty) continue;
        folders.add((value: value, label: label, group: group));
      } else if (child.localName == 'optgroup') {
        addOptions(child, child.attributes['label']?.trim());
      }
    }
  }

  addOptions(select, null);
  return folders;
}
