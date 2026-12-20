import 'dart:convert';

import 'package:dio/dio.dart';

/// §679 file-server sources (Okami 2026-12-18):
/// https://iwiftp.yerf.org/ is a copyparty file archive
/// ("I Watch It For The Plot") with texts, images, videos,
/// PDFs and ebooks — a public test source for WebDAV-style
/// browsing in Gallery, Multimedia and Fiction. Verified
/// live guest from the VM 2026-12-18:
/// - PROPFIND answers 401 (Basic realm) even though the
///   archive is public-read; OPTIONS advertises DAV 1,2.
/// - The copyparty directory listing answers guest:
///   `GET <folder>?ls` → JSON `{dirs, files}` with
///   href/sz/ext/ts per entry, `perms: [read, get]`.
/// - Its search page (~search/, Okami) is a JSON API:
///   `GET /~search/api/search?q=&o=&l=` → `{total, rows}`
///   with rows `{n: name, p: parent path, k: folder flag,
///   s: size, t: mtime}`; `m=path`, `k=f|d`, `x=<ext>`,
///   `in=<path>`, `s=<sort>`, `d=1` refine it.
/// So one shared listing core serves every section: a real
/// WebDAV server answers PROPFIND, a copyparty server falls
/// back to its `?ls` JSON, and the section keeps only the
/// file types it shows (Gallery images/video, Multimedia
/// audio/video, Fiction text/PDF/ebook). Read-only guest;
/// credentials, when the user adds their own server, only
/// ever travel to that server as Basic auth.
const String iwiftpBaseUrl = 'https://iwiftp.yerf.org/';
const String iwiftpName = 'IWIFTP (Yerf files)';

enum FileEntryKind {
  folder,
  image,
  video,
  audio,
  text,
  pdf,
  ebook,
  comic,
  other,
}

const Set<String> _imageExt = {
  'jpg',
  'jpeg',
  'png',
  'gif',
  'webp',
  'bmp',
  'avif',
  'svg',
  'tif',
  'tiff',
};
const Set<String> _videoExt = {
  'mp4',
  'webm',
  'mkv',
  'mov',
  'avi',
  'm4v',
  'ts',
  'm3u8',
  'wmv',
  'flv',
  'mpg',
  'mpeg',
};
const Set<String> _audioExt = {
  'mp3',
  'ogg',
  'oga',
  'opus',
  'flac',
  'wav',
  'm4a',
  'aac',
  'wma',
  'mid',
  'midi',
};
const Set<String> _textExt = {
  'txt',
  'md',
  'rtf',
  'doc',
  'docx',
  'odt',
  'html',
  'htm',
  'log',
};
const Set<String> _ebookExt = {'epub', 'mobi', 'azw', 'azw3', 'fb2', 'lit'};
const Set<String> _comicExt = {'cbz', 'cbr', 'cb7', 'cbt'};

String fileEntryExtension(String name) {
  final String clean = name.split('?').first.split('#').first;
  final int dot = clean.lastIndexOf('.');
  if (dot <= 0 || dot == clean.length - 1) return '';
  return clean.substring(dot + 1).toLowerCase();
}

FileEntryKind fileEntryKindForName(String name, {bool isFolder = false}) {
  if (isFolder) return FileEntryKind.folder;
  final String ext = fileEntryExtension(name);
  if (_imageExt.contains(ext)) return FileEntryKind.image;
  if (_videoExt.contains(ext)) return FileEntryKind.video;
  if (_audioExt.contains(ext)) return FileEntryKind.audio;
  if (ext == 'pdf') return FileEntryKind.pdf;
  if (_ebookExt.contains(ext)) return FileEntryKind.ebook;
  if (_comicExt.contains(ext)) return FileEntryKind.comic;
  if (_textExt.contains(ext)) return FileEntryKind.text;
  return FileEntryKind.other;
}

/// Which kinds each section shows from a file source.
/// Folders always stay so the user can navigate.
bool fileEntryFitsGallery(FileListingEntry entry) =>
    entry.isFolder ||
    entry.kind == FileEntryKind.image ||
    entry.kind == FileEntryKind.video;

bool fileEntryFitsMultimedia(FileListingEntry entry) =>
    entry.isFolder ||
    entry.kind == FileEntryKind.audio ||
    entry.kind == FileEntryKind.video;

bool fileEntryFitsFiction(FileListingEntry entry) =>
    entry.isFolder ||
    entry.kind == FileEntryKind.text ||
    entry.kind == FileEntryKind.pdf ||
    entry.kind == FileEntryKind.ebook ||
    entry.kind == FileEntryKind.comic;

class FileListingEntry {
  const FileListingEntry({
    required this.name,
    required this.url,
    this.isFolder = false,
    this.size = 0,
    this.modified,
  });

  final String name;

  /// Absolute URL of the file/folder (no credentials).
  final String url;
  final bool isFolder;
  final int size;
  final DateTime? modified;

  FileEntryKind get kind => fileEntryKindForName(name, isFolder: isFolder);
  String get extension => fileEntryExtension(name);

  /// Parent folder path for display (`Furry/Books`).
  String get parentPath {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null) return '';
    final List<String> segments = [
      for (final String s in uri.pathSegments)
        if (s.isNotEmpty) s,
    ];
    if (segments.length <= 1) return '';
    return segments.sublist(0, segments.length - 1).join('/');
  }
}

/// §754: clean display name for a file's parent folder.
/// A Nextcloud parent path is the raw DAV route
/// (`remote.php/dav/files/admin/Videos`) and showed as
/// the Artist in the detail (Okami 2026-12-19); only the
/// folder inside the user's files is a name worth
/// showing. Empty when the file sits at the DAV root, so
/// callers fall back to the source name.
String cleanFileParentDisplay(String parentPath) {
  List<String> segments = [
    for (final String s in parentPath.split('/'))
      if (s.trim().isNotEmpty) s.trim(),
  ];
  int dav = segments.indexOf('remote.php');
  if (dav >= 0) segments = segments.sublist(dav + 1);
  if (segments.length >= 3 && segments[0] == 'dav' && segments[1] == 'files') {
    segments = segments.sublist(3);
  } else if (segments.isNotEmpty && segments[0] == 'webdav') {
    segments = segments.sublist(1);
  }
  return segments
      .map((s) {
        try {
          return Uri.decodeComponent(s);
        } on Object {
          return s;
        }
      })
      .join(' / ');
}

class FileListingException implements Exception {
  const FileListingException(this.message, {this.status});

  final String message;
  final int? status;

  @override
  String toString() => message;
}

List<FileListingEntry> _sorted(List<FileListingEntry> entries) {
  entries.sort((a, b) {
    if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
    return a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return entries;
}

String _decodeName(String href) {
  final List<String> segments = Uri.parse(href).pathSegments;
  final String last = segments.where((s) => s.isNotEmpty).lastOrNull ?? href;
  try {
    return Uri.decodeComponent(last);
  } on Object {
    return last;
  }
}

/// Copyparty `?ls` JSON (`{dirs: [...], files: [...]}`,
/// each `{href, sz, ext, ts}`) as listing entries.
/// Returns null when [data] is not that shape, so callers
/// can tell "not copyparty" from "empty folder".
List<FileListingEntry>? parseCopypartyListing(Object? data, String baseUrl) {
  Object? decoded = data;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      return null;
    }
  }
  if (decoded is! Map) return null;
  final Object? dirs = decoded['dirs'];
  final Object? files = decoded['files'];
  if (dirs is! List && files is! List) return null;
  final Uri base = Uri.parse(baseUrl);
  final List<FileListingEntry> entries = [];
  void add(Object? raw, {required bool folder}) {
    if (raw is! Map) return;
    final String href = '${raw['href'] ?? ''}';
    if (href.isEmpty || href == '../') return;
    final Uri resolved = base.resolve(href);
    final int? ts = (raw['ts'] as num?)?.toInt();
    entries.add(
      FileListingEntry(
        name: _decodeName(href),
        url: resolved.toString(),
        isFolder: folder,
        size: (raw['sz'] as num?)?.toInt() ?? 0,
        modified: ts == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true),
      ),
    );
  }

  for (final Object? raw in (dirs as List? ?? const [])) {
    add(raw, folder: true);
  }
  for (final Object? raw in (files as List? ?? const [])) {
    add(raw, folder: false);
  }
  return _sorted(entries);
}

/// PROPFIND multistatus XML as listing entries (all file
/// types; sections filter). The requested folder itself is
/// dropped.
List<FileListingEntry> parsePropfindListing(String xml, String requestUrl) {
  final Uri base = Uri.parse(requestUrl);
  final List<FileListingEntry> entries = [];
  for (final RegExpMatch response in RegExp(
    r'<[^>]*response[^>]*>(.*?)</[^>]*response>',
    dotAll: true,
  ).allMatches(xml)) {
    final String body = response.group(1)!;
    final String href =
        RegExp(r'<[^>]*href[^>]*>([^<]+)</').firstMatch(body)?.group(1) ?? '';
    if (href.isEmpty) continue;
    final Uri resolved = base.resolve(Uri.decodeFull(href.trim()));
    if (resolved.path == base.path) continue;
    final bool isFolder =
        body.contains('collection') || resolved.path.endsWith('/');
    final String sizeText =
        RegExp(
          r'<[^>]*getcontentlength[^>]*>(\d+)</',
        ).firstMatch(body)?.group(1) ??
        '';
    final String modifiedText =
        RegExp(
          r'<[^>]*getlastmodified[^>]*>([^<]+)</',
        ).firstMatch(body)?.group(1) ??
        '';
    entries.add(
      FileListingEntry(
        name: _decodeName(resolved.path),
        url: resolved.toString(),
        isFolder: isFolder,
        size: int.tryParse(sizeText) ?? 0,
        modified: DateTime.tryParse(modifiedText.trim()),
      ),
    );
  }
  return _sorted(entries);
}

Map<String, String> _authHeaders(String username, String secret) => {
  if (username.isNotEmpty)
    'Authorization': 'Basic ${base64Encode(utf8.encode('$username:$secret'))}',
};

/// Lists one folder of a WebDAV/copyparty file source.
/// PROPFIND first (real WebDAV/Nextcloud); when the server
/// refuses it to guests (iwiftp answers 401) or does not
/// speak it, the copyparty `?ls` JSON listing is tried
/// before giving up with an honest error.
Future<List<FileListingEntry>> fetchFileListing(
  Dio dio,
  String url, {
  String username = '',
  String secret = '',
}) async {
  final String folder = url.endsWith('/') ? url : '$url/';
  DioException? propfindError;
  try {
    final Response<String> response = await dio.request<String>(
      folder,
      options: Options(
        method: 'PROPFIND',
        headers: {'Depth': '1', ..._authHeaders(username, secret)},
        responseType: ResponseType.plain,
      ),
    );
    final String body = response.data ?? '';
    if (body.contains('multistatus') || body.contains(':response')) {
      return parsePropfindListing(body, folder);
    }
  } on DioException catch (e) {
    propfindError = e;
    final int? status = e.response?.statusCode;
    if (status != 401 && status != 403 && status != 405 && status != 501) {
      throw FileListingException(
        'The file server answered ${status ?? 'with a network error'}. '
        'Check the server URL and connection, then try again.',
        status: status,
      );
    }
  }
  // Copyparty fallback: public `?ls` JSON listing.
  try {
    final Response<Object?> response = await dio.get<Object?>(
      folder,
      queryParameters: const {'ls': ''},
      options: Options(headers: _authHeaders(username, secret)),
    );
    final List<FileListingEntry>? entries = parseCopypartyListing(
      response.data,
      folder,
    );
    if (entries != null) return entries;
  } on DioException {
    // Fall through to the honest PROPFIND error below.
  }
  final int? status = propfindError?.response?.statusCode;
  throw FileListingException(
    status == 401 || status == 403
        ? 'This file server asks for sign-in. Add your username '
              'and password/app password for it, then try again.'
        : 'This server did not answer as WebDAV or a public '
              'file listing. Check the server URL in Edit account.',
    status: status,
  );
}

/// iwiftp search API (`/~search/api/search`, verified live
/// 2026-12-18): name/path search over the whole archive
/// with offset/limit paging. Rows carry name, parent path,
/// folder flag, size and mtime; file URLs are rebuilt
/// under [baseUrl].
Future<({List<FileListingEntry> entries, int total, bool capped})>
searchIwiftpFiles(
  Dio dio,
  String query, {
  String baseUrl = iwiftpBaseUrl,
  int offset = 0,
  int limit = 100,
  String? extension,
  bool foldersOnly = false,
  bool filesOnly = false,
}) async {
  final String base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
  final Response<Object?> response = await dio.get<Object?>(
    '$base~search/api/search',
    queryParameters: {
      'q': query.trim(),
      'o': offset,
      'l': limit,
      if (extension != null && extension.isNotEmpty) 'x': extension,
      if (foldersOnly) 'k': 'd',
      if (filesOnly) 'k': 'f',
    },
  );
  return parseIwiftpSearch(response.data, baseUrl: base);
}

/// Parses one iwiftp search answer; an `error` body is an
/// honest exception, never an empty page.
({List<FileListingEntry> entries, int total, bool capped}) parseIwiftpSearch(
  Object? data, {
  String baseUrl = iwiftpBaseUrl,
}) {
  Object? decoded = data;
  if (decoded is String) {
    try {
      decoded = jsonDecode(decoded);
    } on Object {
      throw const FileListingException(
        'The IWIFTP search server sent an unreadable reply.',
      );
    }
  }
  if (decoded is! Map) {
    throw const FileListingException(
      'The IWIFTP search server sent an unreadable reply.',
    );
  }
  final Object? error = decoded['error'];
  if (error != null && '$error'.isNotEmpty) {
    throw FileListingException('IWIFTP search: $error');
  }
  final String base = baseUrl.endsWith('/') ? baseUrl : '$baseUrl/';
  final List<FileListingEntry> entries = [];
  for (final Object? raw in (decoded['rows'] as List? ?? const [])) {
    if (raw is! Map) continue;
    final String name = '${raw['n'] ?? ''}';
    if (name.isEmpty) continue;
    final String parent = '${raw['p'] ?? ''}';
    final bool isFolder = (raw['k'] as num? ?? 0) > 0;
    final String path = [if (parent.isNotEmpty) parent, name].join('/');
    final int? ts = (raw['t'] as num?)?.toInt();
    entries.add(
      FileListingEntry(
        name: name,
        url:
            '$base${path.split('/').map(Uri.encodeComponent).join('/')}'
            '${isFolder ? '/' : ''}',
        isFolder: isFolder,
        size: (raw['s'] as num?)?.toInt() ?? 0,
        modified: ts == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(ts * 1000, isUtc: true),
      ),
    );
  }
  return (
    entries: entries,
    total: (decoded['total'] as num?)?.toInt() ?? entries.length,
    capped: decoded['capped'] == true,
  );
}
