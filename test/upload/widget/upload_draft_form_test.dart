import 'package:e1547/studio/studio.dart';
import 'package:e1547/upload/widget/draft_form.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  UploadDraft testDraft({DateTime? scheduledAt, int? id}) => UploadDraft(
    id: id,
    title: 'Moon sketch',
    fileName: '123_moon.png',
    tags: const ['oc', 'moon', 'night'],
    description: 'A night sketch.',
    sources: const ['https://example.com/moon'],
    targetIds: const [3, 7],
    anonymous: true,
    faCategory: '1',
    faTheme: '2',
    faSpecies: '3',
    faGender: '4',
    faScrap: true,
    faLockComments: true,
    faFolderIds: const ['10'],
    workId: 42,
    scheduledAt: scheduledAt,
  );

  group('draftFromFormData / formDataFromDraft', () {
    test('form data round-trips through a draft', () {
      const UploadFormData data = UploadFormData(
        draftId: 5,
        title: 'Moon sketch',
        fileName: '123_moon.png',
        tags: ['oc', 'moon'],
        rating: 'questionable',
        description: 'A night sketch.',
        sources: ['https://example.com/moon'],
        targetIds: [3, 7],
        anonymous: true,
        faCategory: '1',
        faTheme: '2',
        faSpecies: '3',
        faGender: '4',
        faScrap: true,
        faLockComments: true,
        faFolderIds: ['10'],
        workId: 42,
      );
      final UploadDraft draft = draftFromFormData(data);
      expect(draft.id, 5);
      expect(draft.title, 'Moon sketch');
      expect(draft.fileName, '123_moon.png');
      expect(draft.tags, ['oc', 'moon']);
      expect(draft.rating, 'questionable');
      expect(draft.description, 'A night sketch.');
      expect(draft.sources, ['https://example.com/moon']);
      expect(draft.targetIds, [3, 7]);
      expect(draft.anonymous, isTrue);
      expect(draft.faCategory, '1');
      expect(draft.faTheme, '2');
      expect(draft.faSpecies, '3');
      expect(draft.faGender, '4');
      expect(draft.faScrap, isTrue);
      expect(draft.faLockComments, isTrue);
      expect(draft.faFolderIds, ['10']);
      expect(draft.workId, 42);
      expect(draft.scheduledAt, isNull);
      expect(draft.isScheduled, isFalse);

      final UploadFormData restored = formDataFromDraft(draft);
      expect(restored.draftId, 5);
      expect(restored.title, 'Moon sketch');
      expect(restored.fileName, '123_moon.png');
      expect(restored.tags, ['oc', 'moon']);
      expect(restored.targetIds, [3, 7]);
      expect(restored.workId, 42);
      expect(restored.faFolderIds, ['10']);
    });

    test('a draft round-trips through the database row', () {
      final UploadDraft draft = testDraft(
        scheduledAt: DateTime(2026, 12, 4, 10, 30),
      );
      final UploadDraft restored = UploadDraft.fromRow(draft.toJson());
      final UploadFormData data = formDataFromDraft(restored);
      expect(data.title, 'Moon sketch');
      expect(data.fileName, '123_moon.png');
      expect(data.tags, ['oc', 'moon', 'night']);
      expect(data.sources, ['https://example.com/moon']);
      expect(data.targetIds, [3, 7]);
      expect(data.workId, 42);
      expect(data.scheduledAt, DateTime(2026, 12, 4, 10, 30));
      expect(data.faScrap, isTrue);
      expect(data.faFolderIds, ['10']);
    });

    test('a plain draft keeps a null schedule', () {
      final UploadDraft draft = draftFromFormData(
        const UploadFormData(title: 'Plain'),
      );
      expect(draft.scheduledAt, isNull);
      expect(draft.isScheduled, isFalse);
      expect(draft.isDue, isFalse);
    });

    test('a scheduled draft keeps its time', () {
      final DateTime at = DateTime(2026, 12, 4, 10, 30);
      final UploadDraft draft = draftFromFormData(
        UploadFormData(title: 'Timed', scheduledAt: at),
      );
      expect(draft.scheduledAt, at);
      expect(draft.isScheduled, isTrue);
    });
  });

  group('draftDisplayTitle', () {
    test('prefers the title, then the file name, then a fallback', () {
      expect(draftDisplayTitle(testDraft()), 'Moon sketch');
      expect(
        draftDisplayTitle(testDraft().copyWith(title: '  ')),
        '123_moon.png',
      );
      expect(draftDisplayTitle(UploadDraft(title: '')), 'Untitled draft');
    });
  });

  group('unscheduleDraft', () {
    test('clears only the schedule, keeping id, work and file', () {
      final UploadDraft draft = testDraft(
        id: 9,
        scheduledAt: DateTime(2026, 12, 4, 10, 30),
      );
      final UploadDraft cleared = unscheduleDraft(draft);
      expect(cleared.scheduledAt, isNull);
      expect(cleared.isScheduled, isFalse);
      expect(cleared.id, 9);
      expect(cleared.title, 'Moon sketch');
      expect(cleared.fileName, '123_moon.png');
      expect(cleared.tags, ['oc', 'moon', 'night']);
      expect(cleared.targetIds, [3, 7]);
      expect(cleared.workId, 42);
    });
  });

  group('dueDraftsIn / pendingScheduledDraftsIn', () {
    final DateTime now = DateTime(2026, 12, 3, 12);
    final List<UploadDraft> drafts = [
      testDraft(scheduledAt: DateTime(2026, 12, 3, 11)),
      testDraft(scheduledAt: DateTime(2026, 12, 3, 13)),
      testDraft(scheduledAt: DateTime(2026, 12, 3, 10)),
      testDraft(),
      testDraft(scheduledAt: DateTime(2026, 12, 4, 9)),
    ];

    test('due drafts are past ones, oldest first', () {
      final List<UploadDraft> due = dueDraftsIn(drafts, now);
      expect(due.length, 2);
      expect(due[0].scheduledAt, DateTime(2026, 12, 3, 10));
      expect(due[1].scheduledAt, DateTime(2026, 12, 3, 11));
    });

    test('a draft due exactly now counts as due', () {
      final List<UploadDraft> due = dueDraftsIn([
        testDraft(scheduledAt: now),
      ], now);
      expect(due.length, 1);
    });

    test('pending drafts are future ones, soonest first', () {
      final List<UploadDraft> pending = pendingScheduledDraftsIn(drafts, now);
      expect(pending.length, 2);
      expect(pending[0].scheduledAt, DateTime(2026, 12, 3, 13));
      expect(pending[1].scheduledAt, DateTime(2026, 12, 4, 9));
    });

    test('plain drafts are neither due nor pending', () {
      expect(dueDraftsIn([testDraft()], now), isEmpty);
      expect(pendingScheduledDraftsIn([testDraft()], now), isEmpty);
    });
  });
}
