import 'dart:io';

import 'package:e1547/post/data/post.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1283 (Okami 2026-12-31): Weasyl also has writings,
// missing from Fiction/Stories sources.
void main() {
  test('shared search list includes Weasyl', () {
    expect(fanficSearchSources, contains(weasylSource));
    expect(fanficSourceLabel(weasylSource), 'Weasyl');
  });

  test('weasyl literary only: txt enters, image does not', () {
    Post post(String ext) => Post(
      id: 789,
      file: null,
      sample: null,
      preview: null,
      width: 400,
      height: 400,
      ext: ext,
      size: 0,
      variants: null,
      tags: const {
        'general': ['furry', 'story', 'literary'],
      },
      uploaderId: 1,
      uploaderName: 'Writer',
      createdAt: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.q,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: 'My Story\n\nOnce upon a time.',
      sources: const [],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: false,
        children: [],
      ),
    );
    expect(weasylWritingSearchResult(post('jpg')), isNull);
    final result = weasylWritingSearchResult(post('txt'));
    expect(result!.title, 'My Story');
    expect(result.nsfw, isTrue);
    expect(result.tags, contains('furry'));
    final story = weasylWritingStory(post('txt'));
    expect(story.chapters.single.blocks, isNotEmpty);
    expect(story.authorUrl, contains('/~Writer'));
    expect(
      weasylWritingStory(
        post('txt'),
        documentText: 'Full document text.',
      ).chapters.single.blocks,
      isNotEmpty,
    );
    expect(
      parseWeasylWritingId('https://www.weasyl.com/submission/789'),
      '789',
    );
    expect(
      parseWeasylWritingId('https://www.weasyl.com/~Writer/submissions/789/x'),
      '789',
    );
    expect(
      isFanficImportInput('https://www.weasyl.com/submission/789'),
      isTrue,
    );
    expect(isWritingGalleryImportHost('www.weasyl.com'), isTrue);
    expect(
      galleryWritingImportIdentityForUrl(
        'https://www.weasyl.com/submission/789',
      )?.source,
      weasylSource,
    );
  });

  test('picker host, search dispatch and session reuse wired', () {
    final String widget = File(
      'lib/studio/widget/fanfics.dart',
    ).readAsStringSync();
    expect(widget, contains("weasylSource => 'www.weasyl.com'"));
    final String sessions = File(
      'lib/studio/widget/fanfic_sessions.dart',
    ).readAsStringSync();
    expect(sessions, contains('weasylIdentity'));
    expect(sessions, contains('weasylUsername: weasylIdentity?.username'));
    final String data = File('lib/studio/data/fanfic.dart').readAsStringSync();
    expect(data, contains('_searchWeasylWriting'));
    expect(data, contains('_fetchWeasylWriting'));
    expect(data, contains('weasylWebSearch('));
  });
}
