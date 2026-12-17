import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

/// §663 lyrics/subtitles: LRCLIB (no key), local sidecar
/// .lrc/.srt/.vtt next to a media file, and OpenSubtitles
/// search only with the user's own API key. Nothing is
/// bundled and no key is embedded.
class TimedTextLine {
  const TimedTextLine({required this.start, required this.text, this.end});

  final Duration start;
  final Duration? end;
  final String text;
}

class LyricsResult {
  const LyricsResult({
    required this.trackName,
    required this.artistName,
    this.albumName = '',
    this.plainLyrics = '',
    this.syncedLyrics = '',
    this.instrumental = false,
  });

  final String trackName;
  final String artistName;
  final String albumName;
  final String plainLyrics;
  final String syncedLyrics;
  final bool instrumental;

  List<TimedTextLine> get syncedLines => parseLrc(syncedLyrics);
  bool get hasLyrics =>
      plainLyrics.trim().isNotEmpty || syncedLyrics.trim().isNotEmpty;
}

LyricsResult? parseLrclibTrack(Object? data) {
  if (data is! Map) return null;
  String text(Object? value) => value?.toString().trim() ?? '';
  final LyricsResult result = LyricsResult(
    trackName: text(data['trackName']),
    artistName: text(data['artistName']),
    albumName: text(data['albumName']),
    plainLyrics: text(data['plainLyrics']),
    syncedLyrics: text(data['syncedLyrics']),
    instrumental: data['instrumental'] == true,
  );
  return result.trackName.isEmpty && !result.hasLyrics ? null : result;
}

List<LyricsResult> parseLrclibSearch(Object? data) {
  if (data is! List) return const [];
  return [
    for (final Object? row in data)
      if (parseLrclibTrack(row) case final LyricsResult result) result,
  ];
}

Future<LyricsResult?> fetchLrclibLyrics({
  required String trackName,
  required String artistName,
  String albumName = '',
  Duration? duration,
  Dio? dio,
}) async {
  final Dio client = dio ?? Dio();
  final Options options = Options(
    headers: const {
      'User-Agent':
          'FluffyHoofs/21.2 (https://github.com/okamiarata/e1547-plus-derpibooru)',
      'Accept': 'application/json',
    },
    validateStatus: (status) => status != null && status < 600,
  );
  Object? decode(Object? data) {
    if (data is String && data.trim().isNotEmpty) {
      try {
        return jsonDecode(data);
      } on Object {
        return null;
      }
    }
    return data;
  }

  if (trackName.trim().isNotEmpty && artistName.trim().isNotEmpty) {
    final Response response = await client.get(
      'https://lrclib.net/api/get',
      queryParameters: {
        'track_name': trackName.trim(),
        'artist_name': artistName.trim(),
        if (albumName.trim().isNotEmpty) 'album_name': albumName.trim(),
        if (duration != null && duration.inSeconds > 0)
          'duration': duration.inSeconds,
      },
      options: options,
    );
    final LyricsResult? exact = parseLrclibTrack(decode(response.data));
    if (exact != null && (exact.hasLyrics || exact.instrumental)) return exact;
  }
  final String query = [
    artistName.trim(),
    trackName.trim(),
  ].where((part) => part.isNotEmpty).join(' ');
  if (query.isEmpty) return null;
  final Response response = await client.get(
    'https://lrclib.net/api/search',
    queryParameters: {'q': query},
    options: options,
  );
  final List<LyricsResult> results = parseLrclibSearch(decode(response.data));
  for (final LyricsResult result in results) {
    if (result.hasLyrics || result.instrumental) return result;
  }
  return results.firstOrNull;
}

Duration? _parseTimestamp(String raw) {
  final String value = raw.trim().replaceAll(',', '.');
  final List<String> parts = value.split(':');
  try {
    if (parts.length == 3) {
      return Duration(
        hours: int.parse(parts[0]),
        minutes: int.parse(parts[1]),
        milliseconds: (double.parse(parts[2]) * 1000).round(),
      );
    }
    if (parts.length == 2) {
      return Duration(
        minutes: int.parse(parts[0]),
        milliseconds: (double.parse(parts[1]) * 1000).round(),
      );
    }
  } on Object {
    return null;
  }
  return null;
}

List<TimedTextLine> parseLrc(String text) {
  final RegExp stamp = RegExp(r'\[(\d{1,2}:\d{2}(?:[.:]\d{1,3})?)\]');
  final List<TimedTextLine> lines = [];
  for (final String raw in text.split(RegExp(r'\r?\n'))) {
    final List<RegExpMatch> matches = stamp.allMatches(raw).toList();
    if (matches.isEmpty) continue;
    final String lyric = raw.replaceAll(stamp, '').trim();
    for (final RegExpMatch match in matches) {
      final Duration? start = _parseTimestamp(match.group(1)!);
      if (start != null) lines.add(TimedTextLine(start: start, text: lyric));
    }
  }
  lines.sort((a, b) => a.start.compareTo(b.start));
  return lines;
}

List<TimedTextLine> parseSrtOrVtt(String text) {
  final List<TimedTextLine> lines = [];
  final List<String> blocks = text
      .replaceAll('\r\n', '\n')
      .split(RegExp(r'\n\s*\n'));
  final RegExp timing = RegExp(
    r'(\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}|\d{1,2}:\d{2}[,.]\d{1,3})\s+-->\s+(\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}|\d{1,2}:\d{2}[,.]\d{1,3})',
  );
  for (final String block in blocks) {
    final RegExpMatch? match = timing.firstMatch(block);
    if (match == null) continue;
    final Duration? start = _parseTimestamp(match.group(1)!);
    final Duration? end = _parseTimestamp(match.group(2)!);
    if (start == null) continue;
    final String body = block
        .substring(match.end)
        .split('\n')
        .map((line) => line.replaceAll(RegExp(r'<[^>]+>'), '').trim())
        .where((line) => line.isNotEmpty)
        .join('\n');
    if (body.isNotEmpty) {
      lines.add(TimedTextLine(start: start, end: end, text: body));
    }
  }
  lines.sort((a, b) => a.start.compareTo(b.start));
  return lines;
}

TimedTextLine? timedTextAt(List<TimedTextLine> lines, Duration position) {
  TimedTextLine? current;
  for (final TimedTextLine line in lines) {
    if (line.start > position) break;
    if (line.end == null || position <= line.end!) current = line;
  }
  return current;
}

/// Sidecar files beside [mediaPath]: same basename with
/// .lrc/.srt/.vtt, plus language-suffixed variants.
Future<List<File>> localTimedTextSidecars(String mediaPath) async {
  if (mediaPath.trim().isEmpty || mediaPath.contains('://')) return const [];
  final File media = File(mediaPath);
  final Directory dir = media.parent;
  if (!await dir.exists()) return const [];
  final String base = media.uri.pathSegments.last.replaceFirst(
    RegExp(r'\.[^.]+$'),
    '',
  );
  final List<File> found = [];
  await for (final FileSystemEntity entity in dir.list()) {
    if (entity is! File) continue;
    final String name = entity.uri.pathSegments.last;
    final String lower = name.toLowerCase();
    if (!(lower.endsWith('.lrc') ||
        lower.endsWith('.srt') ||
        lower.endsWith('.vtt'))) {
      continue;
    }
    final String stem = name.replaceFirst(RegExp(r'\.[^.]+$'), '');
    if (stem == base || stem.startsWith('$base.')) found.add(entity);
  }
  found.sort((a, b) => a.path.compareTo(b.path));
  return found;
}

Future<List<TimedTextLine>> readTimedTextFile(File file) async {
  final String text = await file.readAsString();
  return file.path.toLowerCase().endsWith('.lrc')
      ? parseLrc(text)
      : parseSrtOrVtt(text);
}

class OpenSubtitleResult {
  const OpenSubtitleResult({
    required this.fileId,
    required this.fileName,
    required this.language,
    required this.release,
  });

  final int fileId;
  final String fileName;
  final String language;
  final String release;
}

List<OpenSubtitleResult> parseOpenSubtitlesSearch(Object? data) {
  if (data is! Map || data['data'] is! List) return const [];
  final List<OpenSubtitleResult> results = [];
  for (final Object? row in data['data'] as List) {
    if (row is! Map) continue;
    final Object? attrs = row['attributes'];
    if (attrs is! Map) continue;
    final Object? files = attrs['files'];
    if (files is! List || files.isEmpty || files.first is! Map) continue;
    final Map first = files.first as Map;
    final int fileId = int.tryParse('${first['file_id'] ?? ''}') ?? 0;
    if (fileId <= 0) continue;
    results.add(
      OpenSubtitleResult(
        fileId: fileId,
        fileName: '${first['file_name'] ?? ''}',
        language: '${attrs['language'] ?? ''}',
        release: '${attrs['release'] ?? ''}',
      ),
    );
  }
  return results;
}

/// Search only; downloading needs the user's OpenSubtitles
/// account token as well, so the app never pretends a key
/// alone can fetch the file.
Future<List<OpenSubtitleResult>> searchOpenSubtitles({
  required String apiKey,
  required String query,
  String languages = 'es,en',
  Dio? dio,
}) async {
  if (apiKey.trim().isEmpty) {
    throw ArgumentError('OpenSubtitles needs your own API key.');
  }
  final Response response = await (dio ?? Dio()).get(
    'https://api.opensubtitles.com/api/v1/subtitles',
    queryParameters: {'query': query.trim(), 'languages': languages},
    options: Options(
      headers: {
        'Api-Key': apiKey.trim(),
        'User-Agent': 'FluffyHoofs v21.2',
        'Accept': 'application/json',
      },
      validateStatus: (status) => status != null && status < 600,
    ),
  );
  Object? data = response.data;
  if (data is String && data.trim().isNotEmpty) {
    try {
      data = jsonDecode(data);
    } on Object {
      data = null;
    }
  }
  return parseOpenSubtitlesSearch(data);
}
