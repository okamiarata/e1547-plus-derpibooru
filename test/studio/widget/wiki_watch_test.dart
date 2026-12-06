import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Part C widget test: the 'Watch in wiki' button in the tag
/// info actions (TagListActions) and the [openTagWikiPage]
/// helper behind it.
///
/// The button itself is checked through the real tag prompt
/// (it is there, next to Follow and Bookmark). The no-wiki
/// path is checked by calling [openTagWikiPage] directly with
/// a scripted fallback client: the test env's client host is
/// the fake server URL — not a Danbooru host — so the lookup
/// takes the WikiFur/Wikipedia fallback, which the scripted
/// client answers with no results; the helper then shows the
/// short "No wiki page for this tag" message, never a browser,
/// never a crash.
///
/// The success path (a tag WITH a wiki page opening the
/// reader) is covered at the data level in `wiki_source_test.dart`
/// — the fake e621 server has no wiki page for a test tag.
void main() {
  setUpAll(initializeTestApp);

  late TestEnvironment env;

  setUp(() async => env = await TestEnvironment.start());

  tearDown(() => env.dispose());

  Future<void> openPrompt(WidgetTester tester) async {
    await tester.runAsync(
      () => tester.pumpWidget(
        env.app(
          Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showTagSearchPrompt(context: context, tag: 'fox'),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await env.settle(tester, animating: true);
  }

  displayTest('the tag actions include Watch in wiki', (tester) async {
    await openPrompt(tester);

    expect(find.text('Watch in wiki'), findsOneWidget);
    expect(find.text('Follow'), findsOneWidget);
    expect(find.text('Bookmark'), findsOneWidget);
  });

  displayTest('Watch in wiki with no wiki page shows a message', (
    tester,
  ) async {
    // The fallback search answers with no results for any wiki.
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              data: <String, Object?>{
                'query': <String, Object?>{'search': <Object?>[]},
              },
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openTagWikiPage(
                context,
                tag: 'fox',
                wikiClient: WikiClient(dio: dio),
              ),
              child: const Text('watch in wiki'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('watch in wiki'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('No wiki page for this tag'), findsOneWidget);
    // No reader opened: the button is still showing.
    expect(find.text('watch in wiki'), findsOneWidget);
  });
}
