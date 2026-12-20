import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §671: Multimedia sources get a search button beside
/// the sources selector (Okami, bsky.app Video): the
/// query runs in the same section/source/account, grid
/// results keep the section type, clear returns to New.
class _CaptureAdapter implements HttpClientAdapter {
  Uri? lastUri;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastUri = options.uri;
    return ResponseBody.fromString(
      jsonEncode({
        'results': [
          {
            'trackName': 'Furry Tales',
            'collectionName': 'Furry Tales',
            'feedUrl': 'https://example.com/feed.xml',
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test('§671 gallery search joins type query and terms', () {
    expect(
      multimediaSearchTags('type:video', 'furry dance'),
      'type:video furry dance',
    );
    expect(multimediaSearchTags('', 'furry'), 'furry');
    expect(multimediaSearchTags('animated:true', ''), 'animated:true');
    expect(multimediaSearchTags('', ''), '');
  });

  test('§671 streaming title match needs every token', () {
    const StreamingEntry entry = StreamingEntry(
      title: 'okami — Furry drawing live',
      url: 'https://example.com/secret?token=hidden',
    );
    expect(streamingEntryMatchesQuery(entry, 'furry live'), isTrue);
    expect(streamingEntryMatchesQuery(entry, 'furry music'), isFalse);
    expect(streamingEntryMatchesQuery(entry, 'hidden'), isFalse);
    expect(streamingEntryMatchesQuery(entry, ''), isTrue);
  });

  test('§671 podcast search asks its corpus with the query', () async {
    final _CaptureAdapter adapter = _CaptureAdapter();
    final Dio dio = Dio()..httpClientAdapter = adapter;
    const StreamingSource source = StreamingSource(
      name: 'Podcasts',
      kind: StreamingSourceKind.podcastSearch,
      baseUrl: 'old terms',
    );
    final List<StreamingEntry> entries = await searchStreamingSource(
      source,
      'furry tales',
      dio: dio,
    );
    expect(adapter.lastUri?.queryParameters['term'], 'furry tales');
    expect(entries.single.title, contains('Furry Tales'));
    // The stored source terms are untouched by searching.
    expect(source.baseUrl, 'old terms');
  });

  testWidgets('§671 search bar submit and clear', (tester) async {
    final TextEditingController controller = TextEditingController();
    String submitted = '';
    bool cleared = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          // §709: yellow bubble at the bottom.
          floatingActionButton: MultimediaSearchFab(
            active: false,
            onPressed: () {},
          ),
          body: MultimediaSearchBar(
            controller: controller,
            hint: 'Search title or channel',
            onSubmitted: (value) => submitted = value,
            onClear: () => cleared = true,
          ),
        ),
      ),
    );
    expect(find.byTooltip('Search this source'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'furry live');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(submitted, 'furry live');
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(cleared, isTrue);
  });
}
