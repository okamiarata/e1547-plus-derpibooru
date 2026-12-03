import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Round 22 widget wave: the pure logic behind the Works /
/// References / Finished UI — reference filters and category
/// defaults, the manual published-URL check, and the Finished /
/// Unfinished splits. Widget rendering itself still needs a real
/// device (see PHILOMENA.md, "What Okami must test").
void main() {
  group('filterReferences', () {
    final List<StudioReference> references = [
      StudioReference(
        title: 'Pose sheet',
        kind: StudioReferenceKind.file,
        path: '123_pose.png',
        workId: 7,
      ),
      StudioReference(
        title: 'Twilight refs',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/twi.png',
        categoryType: StudioReferenceCategory.tag,
        categoryValue: 'twilight_sparkle',
      ),
      StudioReference(
        title: 'Mood board',
        path: 'https://example.com/board',
        categoryType: StudioReferenceCategory.custom,
        categoryValue: 'Pose ideas',
      ),
      StudioReference(
        title: 'Timelapse',
        kind: StudioReferenceKind.video,
        path: 'https://www.youtube.com/watch?v=abc123',
        categoryType: StudioReferenceCategory.custom,
        categoryValue: 'Process',
      ),
    ];

    test('no filter returns everything', () {
      expect(filterReferences(references).length, 4);
    });

    test('work filter selects only that work', () {
      final List<StudioReference> filtered = filterReferences(
        references,
        workId: 7,
      );
      expect(filtered.map((reference) => reference.title), ['Pose sheet']);
      expect(filterReferences(references, workId: 99), isEmpty);
    });

    test('category filter selects only that tag/custom value', () {
      expect(
        filterReferences(
          references,
          categoryValue: 'twilight_sparkle',
        ).map((reference) => reference.title),
        ['Twilight refs'],
      );
      expect(
        filterReferences(
          references,
          categoryValue: 'Process',
        ).map((reference) => reference.title),
        ['Timelapse'],
      );
      expect(filterReferences(references, categoryValue: 'Nope'), isEmpty);
    });

    test('search covers title, note, path and category value', () {
      expect(
        filterReferences(
          references,
          query: 'twilight_sparkle',
        ).map((reference) => reference.title),
        ['Twilight refs'],
      );
      expect(
        filterReferences(
          references,
          query: 'pose ideas',
        ).map((reference) => reference.title),
        ['Mood board'],
      );
      expect(
        filterReferences(
          references,
          query: 'youtube',
        ).map((reference) => reference.title),
        ['Timelapse'],
      );
      expect(filterReferences(references, query: 'zzz'), isEmpty);
    });

    test('work and category filters combine', () {
      expect(
        filterReferences(
          references,
          workId: 7,
          categoryValue: 'twilight_sparkle',
        ),
        isEmpty,
      );
    });
  });

  group('initialReferenceCategory', () {
    test('an existing reference keeps its stored category', () {
      expect(
        initialReferenceCategory(
          reference: StudioReference(
            title: 'T',
            categoryType: StudioReferenceCategory.tag,
            categoryValue: 'twilight_sparkle',
          ),
        ),
        StudioReferenceCategory.tag,
      );
      expect(
        initialReferenceCategory(
          reference: StudioReference(
            title: 'C',
            categoryType: StudioReferenceCategory.custom,
            categoryValue: 'Pose ideas',
          ),
        ),
        StudioReferenceCategory.custom,
      );
    });

    test('a new reference from a work starts in Work', () {
      expect(initialReferenceCategory(workId: 7), StudioReferenceCategory.work);
    });

    test('a new reference from the library starts in Custom', () {
      expect(initialReferenceCategory(), StudioReferenceCategory.custom);
    });
  });

  group('isOpenableReferencePath', () {
    test('http(s) URLs open, local file names do not', () {
      expect(isOpenableReferencePath('https://example.com/twi.png'), isTrue);
      expect(
        isOpenableReferencePath('https://www.youtube.com/watch?v=abc123'),
        isTrue,
      );
      expect(isOpenableReferencePath('123_pose.png'), isFalse);
      expect(isOpenableReferencePath('123_timelapse.mp4'), isFalse);
      expect(isOpenableReferencePath(''), isFalse);
      expect(isOpenableReferencePath('ftp://example.com/v.mp4'), isFalse);
    });
  });

  group('acceptManualPublishedUrl', () {
    test('a post URL on a supported source is canonicalised', () {
      expect(
        acceptManualPublishedUrl(
          'https://www.derpibooru.org/images/1/slug?x=1#frag',
        ),
        'https://derpibooru.org/images/1',
      );
      expect(
        acceptManualPublishedUrl('https://e621.net/posts/123'),
        'https://e621.net/posts/123',
      );
    });

    test('any other valid http(s) URL is stored as typed', () {
      expect(
        acceptManualPublishedUrl('https://example.com/gallery/9'),
        'https://example.com/gallery/9',
      );
      expect(
        acceptManualPublishedUrl('  https://example.com/x  '),
        'https://example.com/x',
      );
    });

    test('anything else is rejected', () {
      expect(acceptManualPublishedUrl(''), isNull);
      expect(acceptManualPublishedUrl('not a url'), isNull);
      expect(acceptManualPublishedUrl('ftp://example.com/x'), isNull);
      expect(acceptManualPublishedUrl('https://'), isNull);
    });
  });

  group('splitFinishedWorks', () {
    test(
      'done is unpublished, published is published, delivered is neither',
      () {
        final List<StudioWork> works = [
          StudioWork(title: 'D', status: StudioWorkStatus.done),
          StudioWork(title: 'P', status: StudioWorkStatus.published),
          StudioWork(title: 'V', status: StudioWorkStatus.delivered),
          StudioWork(title: 'W'),
          StudioWork(title: 'I', status: StudioWorkStatus.inProgress),
        ];
        final ({List<StudioWork> unpublished, List<StudioWork> published})
        split = splitFinishedWorks(works);
        expect(split.unpublished.map((work) => work.title), ['D']);
        expect(split.published.map((work) => work.title), ['P']);
      },
    );
  });

  group('unfinishedWorks', () {
    test('only pending and in-progress works are unfinished', () {
      final List<StudioWork> works = [
        StudioWork(title: 'P'),
        StudioWork(title: 'I', status: StudioWorkStatus.inProgress),
        StudioWork(title: 'D', status: StudioWorkStatus.done),
        StudioWork(title: 'V', status: StudioWorkStatus.delivered),
        StudioWork(title: 'U', status: StudioWorkStatus.published),
      ];
      expect(unfinishedWorks(works).map((work) => work.title), ['P', 'I']);
    });
  });
}
