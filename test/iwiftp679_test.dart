import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §679 IWIFTP test source (Okami 2026-12-18):
/// iwiftp.yerf.org copyparty archive — PROPFIND guest
/// 401, `?ls` JSON listing guest, ~search JSON API.
/// One file-listing core, types per section: Gallery
/// image/video, Multimedia audio/video, Fiction
/// text/PDF/ebook. NSFW preset, read-only, no Submit.
class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

void main() {
  test('§679 copyparty ?ls listing parses folders and files', () {
    final List<FileListingEntry>? entries = parseCopypartyListing({
      'dirs': [
        {'href': 'Books/', 'sz': 4096, 'ext': '---', 'ts': 1700000000},
      ],
      'files': [
        {'href': 'a%20story.txt', 'sz': 123, 'ext': 'txt', 'ts': 1700000001},
        {'href': 'pic.jpg', 'sz': 456, 'ext': 'jpg', 'ts': 1700000002},
      ],
    }, 'https://iwiftp.yerf.org/Furry/');
    expect(entries, isNotNull);
    expect(entries!.map((e) => e.name), ['Books', 'a story.txt', 'pic.jpg']);
    expect(entries.first.isFolder, isTrue);
    expect(entries[1].url, 'https://iwiftp.yerf.org/Furry/a%20story.txt');
    expect(parseCopypartyListing('<html>no</html>', iwiftpBaseUrl), isNull);
  });

  test('§679 PROPFIND listing parses all types, drops self', () {
    final List<FileListingEntry> entries = parsePropfindListing(
      '''<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:">
<d:response><d:href>/dav/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/dav/song.mp3</d:href><d:propstat><d:prop><d:getcontentlength>99</d:getcontentlength></d:prop></d:propstat></d:response>
<d:response><d:href>/dav/book.epub</d:href><d:propstat><d:prop><d:getcontentlength>100</d:getcontentlength></d:prop></d:propstat></d:response>
</d:multistatus>''',
      'https://example.com/dav/',
    );
    expect(entries.map((e) => e.name), ['book.epub', 'song.mp3']);
    expect(entries.first.kind, FileEntryKind.ebook);
  });

  test('§679 types per section', () {
    FileListingEntry f(String name) =>
        FileListingEntry(name: name, url: 'https://x/$name');
    expect(fileEntryFitsGallery(f('a.jpg')), isTrue);
    expect(fileEntryFitsGallery(f('a.mp4')), isTrue);
    expect(fileEntryFitsGallery(f('a.txt')), isFalse);
    expect(fileEntryFitsMultimedia(f('a.mp3')), isTrue);
    expect(fileEntryFitsMultimedia(f('a.jpg')), isFalse);
    expect(fileEntryFitsFiction(f('a.pdf')), isTrue);
    expect(fileEntryFitsFiction(f('a.epub')), isTrue);
    expect(fileEntryFitsFiction(f('a.txt')), isTrue);
    expect(fileEntryFitsFiction(f('a.mp4')), isFalse);
  });

  test('§679 fetch falls back PROPFIND 401 to copyparty ?ls', () async {
    final _Adapter adapter = _Adapter((options) {
      if (options.method == 'PROPFIND') {
        return ResponseBody.fromString('authenticate', 401);
      }
      return _json({
        'dirs': [
          {'href': 'Furry/', 'sz': 4096, 'ext': '---', 'ts': 1},
        ],
        'files': <Object>[],
      });
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final List<FileListingEntry> entries = await fetchFileListing(
      dio,
      iwiftpBaseUrl,
    );
    expect(entries.single.name, 'Furry');
    expect(adapter.requests.map((r) => r.method), ['PROPFIND', 'GET']);
    expect(adapter.requests.last.uri.queryParameters, {'ls': ''});
  });

  test('§679 iwiftp search API parses rows and errors honestly', () {
    final result = parseIwiftpSearch({
      'total': 2,
      'capped': false,
      'rows': [
        {'n': 'Books', 'p': 'Furry', 'k': 1, 's': 0, 't': 1700000000},
        {
          'n': 'a story.pdf',
          'p': 'Furry/Books',
          'k': 0,
          's': 42,
          't': 1700000001,
        },
      ],
    });
    expect(result.total, 2);
    expect(result.entries.first.isFolder, isTrue);
    expect(result.entries.first.url, 'https://iwiftp.yerf.org/Furry/Books/');
    expect(
      result.entries.last.url,
      'https://iwiftp.yerf.org/Furry/Books/a%20story.pdf',
    );
    expect(
      () => parseIwiftpSearch({'error': 'Type at least one word'}),
      throwsA(isA<FileListingException>()),
    );
  });

  test('§679 Gallery post mapping: rating e, path tags, stable id', () {
    const FileListingEntry entry = FileListingEntry(
      name: 'pic.jpg',
      url: 'https://iwiftp.yerf.org/Furry/Art/pic.jpg',
      size: 10,
    );
    final Post post = iwiftpPostFromEntry(entry);
    expect(post.rating, Rating.e);
    expect(post.file, entry.url);
    expect(post.allTags, containsAll(['iwiftp', 'furry', 'art', 'jpg']));
    expect(post.id, iwiftpPostId(entry.url));
    expect(
      iwiftpPostsFromEntries([
        entry,
        const FileListingEntry(
          name: 'story.txt',
          url: 'https://iwiftp.yerf.org/story.txt',
        ),
      ]).length,
      1,
    );
  });

  test('§679 presets: Gallery NSFW guest, Multimedia NSFW guest', () {
    final SourcePreset gallery = sourcePresets.firstWhere((p) => p.isIwiftp);
    expect(gallery.host, 'https://iwiftp.yerf.org');
    expect(sourceHiddenWhenNsfwOff(gallery.host), isTrue);
    expect(sourceGuestAllowed(gallery.host), isTrue);
    expect(sourceOffersApiKeyField(gallery.host), isFalse);
    expect(sourceCategoryForHost(gallery.host), SourceCategory.furry);
    final StreamingPreset multimedia = streamingPresets.firstWhere(
      (p) => p.name == iwiftpName,
    );
    expect(multimedia.kind, StreamingSourceKind.webdav);
    expect(multimedia.nsfw, isTrue);
    expect(multimedia.defaultUrl, iwiftpBaseUrl);
    expect(multimedia.authOptions, ['none']);
  });

  test('§679 Multimedia browse/search keep audio/video only', () async {
    final _Adapter adapter = _Adapter((options) {
      if (options.uri.path.contains('~search')) {
        return _json({
          'total': 3,
          'rows': [
            {'n': 'song.mp3', 'p': 'Furry/Music', 'k': 0, 's': 1, 't': 1},
            {'n': 'pic.jpg', 'p': 'Furry/Art', 'k': 0, 's': 1, 't': 1},
            {'n': 'clip.mp4', 'p': 'Furry/Movies', 'k': 0, 's': 1, 't': 1},
          ],
        });
      }
      if (options.method == 'PROPFIND') {
        return ResponseBody.fromString('authenticate', 401);
      }
      return _json({
        'dirs': [
          {'href': 'Music/', 'sz': 1, 'ext': '---', 'ts': 1},
        ],
        'files': [
          {'href': 'song.mp3', 'sz': 1, 'ext': 'mp3', 'ts': 1},
          {'href': 'book.pdf', 'sz': 1, 'ext': 'pdf', 'ts': 1},
        ],
      });
    });
    final Dio dio = Dio()..httpClientAdapter = adapter;
    const StreamingSource source = StreamingSource(
      name: iwiftpName,
      kind: StreamingSourceKind.webdav,
      baseUrl: iwiftpBaseUrl,
      nsfw: true,
    );
    final List<StreamingEntry> browse = await browseStreamingSource(
      source,
      dio: dio,
    );
    expect(browse.map((e) => e.title), ['Music', 'song.mp3']);
    final List<StreamingEntry> search = await searchStreamingSource(
      source,
      'song',
      dio: dio,
    );
    expect(search.map((e) => e.title), ['song.mp3', 'clip.mp4']);
    expect(search.every((e) => e.nsfw), isTrue);
  });

  test('§679 Fiction search keeps text/PDF/ebook, NSFW marked', () async {
    final _Adapter adapter = _Adapter(
      (options) => _json({
        'total': 3,
        'rows': [
          {'n': 'story.txt', 'p': 'Furry/Fan-fiction', 'k': 0, 's': 1, 't': 1},
          {'n': 'book.pdf', 'p': 'Furry/Books', 'k': 0, 's': 1, 't': 1},
          {'n': 'clip.mp4', 'p': 'Furry/Movies', 'k': 0, 's': 1, 't': 1},
        ],
      }),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final FanficSearchPage page = await FanficClient(
      dio: dio,
    ).search('story', sources: const {iwiftpSource});
    expect(page.results.map((r) => r.title), ['story.txt', 'book.pdf']);
    expect(
      page.results.every((r) => r.nsfw && r.source == iwiftpSource),
      isTrue,
    );
    expect(fanficSourceLabel(iwiftpSource), iwiftpSourceLabel);
  });

  test('§679 Fiction txt import reads chapter text', () async {
    final _Adapter adapter = _Adapter(
      (options) => ResponseBody.fromString(
        'First paragraph.\n\nSecond paragraph.',
        200,
        headers: {
          Headers.contentTypeHeader: ['text/plain'],
        },
      ),
    );
    final Dio dio = Dio()..httpClientAdapter = adapter;
    final FanficStory story = await FanficClient(
      dio: dio,
    ).fetchStory('https://iwiftp.yerf.org/Furry/Fan-fiction/story.txt');
    expect(story.source, iwiftpSource);
    expect(story.nsfw, isTrue);
    expect(story.hasChapterText, isTrue);
    expect(story.chapters.single.blocks.length, 2);
  });
}
