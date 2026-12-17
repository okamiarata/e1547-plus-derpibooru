import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/upload/data/bluesky.dart';
import 'package:e1547/upload/data/client.dart';
import 'package:e1547/upload/data/deviantart.dart';
import 'package:e1547/upload/data/furaffinity.dart';
import 'package:e1547/upload/data/tumblr.dart';
import 'package:e1547/upload/data/pawpalz.dart';

/// §640 (Okami, 2026-12-16): what kind of content a Submit /
/// Upload is. The Upload page offers every type the sources
/// know; a target that cannot take the chosen type shows
/// disabled with the reason instead of silently accepting a
/// file it will reject (or silently missing from the list).
///
/// Capability is what the app's *wired* upload routes accept —
/// no route is invented here. §643: FurAffinity's own types
/// are Artwork/Story/Poetry/Music (formats/limits in
/// `furaffinity.dart`); music and writing exist there and on
/// DeviantArt, but the app's wired routes
/// there are image-only today, so those types honestly disable
/// every target with that reason until a real route is wired
/// and proven.
enum UploadContentType {
  artwork('Artwork (image)'),
  animation('Animation'),
  video('Video'),
  music('Music'),
  writing('Writing'),
  comic('Comic');

  const UploadContentType(this.label);

  final String label;

  static UploadContentType fromName(String? name) =>
      UploadContentType.values.firstWhere(
        (type) => type.name == name,
        orElse: () => UploadContentType.artwork,
      );

  /// File extensions that belong to this type, before any one
  /// source narrows them further.
  Set<String> get extensions => switch (this) {
    UploadContentType.artwork => const {
      'jpg',
      'jpeg',
      'png',
      'gif',
      'svg',
      'webp',
      'apng',
      'bmp',
      'avif',
    },
    UploadContentType.animation => const {'gif', 'apng', 'webm', 'webp'},
    UploadContentType.video => const {
      'mp4',
      'webm',
      'mov',
      'mkv',
      'avi',
      'm4v',
    },
    UploadContentType.music => const {
      'mp3',
      'wav',
      'flac',
      'ogg',
      'oga',
      'opus',
      'm4a',
      'aac',
      'mid',
      'midi',
    },
    UploadContentType.writing => const {
      'txt',
      'md',
      'rtf',
      'doc',
      'docx',
      'odt',
      'pdf',
      'epub',
    },
    UploadContentType.comic => const {'cbz', 'cbr', 'zip', 'pdf'},
  };

  /// Whether a picked file name belongs to this type.
  bool acceptsFileName(String fileName) =>
      extensions.contains(fileName.split('.').last.toLowerCase());
}

/// The content type a picked file most likely is, or `null`
/// when no type claims its extension. GIF/APNG read as
/// animation, WebM as video (the sources treat it as one).
UploadContentType? uploadContentTypeForFileName(String fileName) {
  final String extension = fileName.split('.').last.toLowerCase();
  return switch (extension) {
    'jpg' ||
    'jpeg' ||
    'png' ||
    'svg' ||
    'webp' ||
    'bmp' ||
    'avif' => UploadContentType.artwork,
    'gif' || 'apng' => UploadContentType.animation,
    'mp4' ||
    'webm' ||
    'mov' ||
    'mkv' ||
    'avi' ||
    'm4v' => UploadContentType.video,
    'mp3' ||
    'wav' ||
    'flac' ||
    'ogg' ||
    'oga' ||
    'opus' ||
    'm4a' ||
    'aac' ||
    'mid' ||
    'midi' => UploadContentType.music,
    'txt' ||
    'md' ||
    'rtf' ||
    'doc' ||
    'docx' ||
    'odt' ||
    'epub' => UploadContentType.writing,
    'cbz' || 'cbr' || 'zip' || 'pdf' => UploadContentType.comic,
    _ => null,
  };
}

/// Why [host] cannot take [type] through the app's wired
/// upload route, or `null` when it can. Account-level blocks
/// (no API key, guest, read-only) live in `uploadTargetGuard`;
/// this is only the type capability of the family.
String? uploadContentTypeBlockReason(String host, UploadContentType type) {
  if (isPhilomenaHost(host)) {
    return switch (type) {
      UploadContentType.artwork ||
      UploadContentType.animation ||
      UploadContentType.video => null,
      _ =>
        'Philomena sites take images, animations and WebM '
            'video — no ${type.label.toLowerCase()} uploads.',
    };
  }
  if (isDanbooruUploadHost(host)) {
    return switch (type) {
      UploadContentType.artwork ||
      UploadContentType.animation ||
      UploadContentType.video => null,
      _ =>
        'e621/e926/blep.art take images, animations and '
            'video — no ${type.label.toLowerCase()} uploads.',
    };
  }
  if (isFurAffinityHost(host)) {
    return switch (type) {
      UploadContentType.artwork || UploadContentType.animation => null,
      UploadContentType.video =>
        'FurAffinity video upload is not wired in the app '
            'yet (the wired route is images only).',
      UploadContentType.music =>
        'FurAffinity Music takes MP3, WAV or MID up to '
            '10 MB with an optional JPG/PNG/GIF thumbnail, '
            'but that route is not wired in the app yet '
            '(needs a sanitized HAR of the Music '
            'submit+finalize flow).',
      UploadContentType.writing =>
        'FurAffinity Story/Poetry take TXT, DOC, DOCX, '
            'ODT, RTF or PDF up to 10 MB (plain text in '
            'UTF-8) with an optional JPG/PNG/GIF thumbnail, '
            'but that route is not wired in the app yet '
            '(needs a sanitized HAR of the Story/Poetry '
            'submit+finalize flow).',
      UploadContentType.comic =>
        'FurAffinity comic upload is not wired in the app '
            'yet (the wired route is one image only).',
    };
  }
  if (isBlueskyHost(host)) {
    return type == UploadContentType.artwork
        ? null
        : 'Bluesky upload here is images only — no '
              '${type.label.toLowerCase()} posts.';
  }
  if (isDeviantArtHost(host)) {
    return switch (type) {
      UploadContentType.artwork || UploadContentType.animation => null,
      UploadContentType.writing =>
        'DeviantArt literature upload is not wired in the '
            'app yet (the wired Sta.sh route is images only).',
      _ =>
        'DeviantArt upload here is images only — no '
            '${type.label.toLowerCase()} uploads.',
    };
  }
  if (isWildDreamHost(host)) {
    return 'WildDream ${type.label.toLowerCase()} upload '
        'is not wired in the app yet (needs a sanitized '
        'HAR of the submit flow); the WildDream panel '
        'prepares the details.';
  }
  if (isFListHost(host)) {
    return 'F-List character ${type.label.toLowerCase()} '
        'creation is not wired in the app yet (needs a '
        'sanitized HAR of the create-character flow); '
        'the F-List panel prepares the character.';
  }
  if (isSheezyHost(host)) {
    return 'Sheezy.Art ${type.label.toLowerCase()} '
        'upload is not wired in the app yet (needs a '
        'sanitized HAR of the submit flow); the Sheezy '
        'panel prepares Journal/Literature/Artwork.';
  }
  if (isTumblrHost(host)) {
    return 'Tumblr ${type.label.toLowerCase()} posting '
        'needs your own registered Tumblr app (OAuth) '
        'and is not wired in the app yet; the Tumblr '
        'panel prepares the post.';
  }
  if (isPawpalzHost(host)) {
    return 'PawPalz ${type.label.toLowerCase()} posting '
        'is not wired yet (18+, manual website session, '
        'needs a sanitized HAR); the PawPalz panel '
        'prepares it.';
  }
  if (isNewgroundsHost(host)) {
    return 'Newgrounds ${type.label.toLowerCase()} '
        'upload is not wired in the app yet (needs a '
        'sanitized HAR of the submit flow); the '
        'Newgrounds panel prepares it.';
  }
  if (isFanboxHost(host)) {
    return 'FANBOX ${type.label.toLowerCase()} upload is '
        'not wired in the app yet (needs a sanitized HAR '
        'of the create-post flow); the FANBOX panel '
        'prepares the details.';
  }
  return null;
}

/// Whether [identity]'s family can take [type] at all (account
/// eligibility is `uploadTargetGuard`'s half).
bool uploadHostAcceptsContentType(String host, UploadContentType type) =>
    uploadContentTypeBlockReason(host, type) == null;

/// Validates a picked file for one target and content type:
/// the file must belong to the type, the family must accept
/// the type, and the family's own format/size validator must
/// pass. `null` when acceptable; otherwise the reason shown
/// next to that target / in the form errors.
String? validateUploadFileForTarget({
  required Identity identity,
  required UploadContentType type,
  required String fileName,
  required int fileSize,
}) {
  final String? block = uploadContentTypeBlockReason(identity.host, type);
  if (block != null) return block;
  if (!type.acceptsFileName(fileName)) {
    final String extension = fileName.split('.').last.toLowerCase();
    return 'A .$extension file is not ${type.label.toLowerCase()} — '
        'pick a ${type.label.toLowerCase()} file or change the '
        'content type.';
  }
  if (isPhilomenaHost(identity.host)) {
    return validatePhilomenaUploadFile(fileName: fileName, fileSize: fileSize);
  }
  if (isDanbooruUploadHost(identity.host)) {
    return validateDanbooruUploadFile(fileName: fileName, fileSize: fileSize);
  }
  if (isFurAffinityHost(identity.host)) {
    // §643: validate against the FurAffinity submission
    // type's own formats (Artwork jpg/png/gif, Story/Poetry
    // documents, Music mp3/wav/mid — all 10 MB).
    return validateFurAffinityUploadFile(
      fileName: fileName,
      fileSize: fileSize,
      type: switch (type) {
        UploadContentType.writing => FurAffinitySubmissionType.story,
        UploadContentType.music => FurAffinitySubmissionType.music,
        _ => FurAffinitySubmissionType.artwork,
      },
    );
  }
  if (isBlueskyHost(identity.host)) {
    return validateBlueskyUploadFile(fileName: fileName, fileSize: fileSize);
  }
  if (isDeviantArtHost(identity.host)) {
    return validateDeviantArtUploadFile(fileName: fileName, fileSize: fileSize);
  }
  return 'Upload is not supported for this host.';
}

/// Extensions the file picker offers for [type]: the type's
/// own, narrowed to what at least one wired family accepts
/// for it, so the picker never offers a file every target
/// would reject. Music/writing/comic keep their full set —
/// the file can still be drafted while no route is wired.
List<String> uploadPickerExtensions(UploadContentType type) {
  final Set<String> wired = switch (type) {
    UploadContentType.artwork => {
      ...philomenaUploadAllowedExtensions,
      ...danbooruUploadAllowedExtensions,
      ...furAffinityUploadAllowedExtensions,
      ...blueskyUploadAllowedExtensions,
      ...deviantArtUploadAllowedExtensions,
    },
    UploadContentType.animation => const {'gif', 'apng', 'webm'},
    UploadContentType.video => const {'webm', 'mp4'},
    UploadContentType.music ||
    UploadContentType.writing ||
    UploadContentType.comic => type.extensions,
  };
  return wired.intersection(type.extensions).toList()..sort();
}
