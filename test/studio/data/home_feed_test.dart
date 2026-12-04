import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// The creator Home feed's pure selection logic (see
/// `home_feed.dart`) and the built-in art events (see
/// `art_events.dart`): no database, no widget pumping.
void main() {
  group('urgentHomeWorks', () {
    test(
      'only open high-urgency works, soonest due first, no due date last',
      () {
        final List<StudioWork> works = [
          StudioWork(title: 'No due high', urgency: StudioWorkUrgency.high),
          StudioWork(
            title: 'Late high',
            urgency: StudioWorkUrgency.high,
            dueDate: DateTime(2026, 12, 10),
          ),
          StudioWork(
            title: 'Soon high',
            urgency: StudioWorkUrgency.high,
            dueDate: DateTime(2026, 12, 2),
          ),
          StudioWork(
            title: 'Medium',
            urgency: StudioWorkUrgency.medium,
            dueDate: DateTime(2026, 12, 1),
          ),
          StudioWork(
            title: 'Low',
            urgency: StudioWorkUrgency.low,
            dueDate: DateTime(2026, 12, 1),
          ),
          StudioWork(
            title: 'Done high',
            urgency: StudioWorkUrgency.high,
            status: StudioWorkStatus.done,
            dueDate: DateTime(2026, 12, 1),
          ),
          StudioWork(
            title: 'Published high',
            urgency: StudioWorkUrgency.high,
            status: StudioWorkStatus.published,
            dueDate: DateTime(2026, 12, 1),
          ),
          StudioWork(
            title: 'In progress high',
            urgency: StudioWorkUrgency.high,
            status: StudioWorkStatus.inProgress,
            dueDate: DateTime(2026, 12, 5),
          ),
        ];
        expect(urgentHomeWorks(works).map((work) => work.title).toList(), [
          'Soon high',
          'In progress high',
          'Late high',
          'No due high',
        ]);
      },
    );
  });

  group('dueThisWeekHomeWorks', () {
    // Wednesday 2026-12-02: the week is Monday 2026-11-30 to
    // Sunday 2026-12-06.
    final DateTime now = DateTime(2026, 12, 2);

    test('Monday–Sunday boundaries, open only, soonest first', () {
      final List<StudioWork> works = [
        StudioWork(title: 'Next Monday', dueDate: DateTime(2026, 12, 7)),
        StudioWork(title: 'Last Sunday', dueDate: DateTime(2026, 11, 29)),
        StudioWork(title: 'Sunday', dueDate: DateTime(2026, 12, 6)),
        StudioWork(title: 'Monday', dueDate: DateTime(2026, 11, 30)),
        StudioWork(
          title: 'Done Wednesday',
          status: StudioWorkStatus.done,
          dueDate: DateTime(2026, 12, 2),
        ),
        StudioWork(title: 'No due date'),
        StudioWork(title: 'Wednesday', dueDate: DateTime(2026, 12, 2)),
      ];
      expect(
        dueThisWeekHomeWorks(
          works,
          now: now,
        ).map((work) => work.title).toList(),
        ['Monday', 'Wednesday', 'Sunday'],
      );
    });
  });

  group('artEvents', () {
    test('Pride Month covers all of June and nothing else', () {
      expect(
        artEventsOn(DateTime(2026, 6, 1)).map((event) => event.name),
        contains('Pride Month'),
      );
      expect(
        artEventsOn(DateTime(2026, 6, 30)).map((event) => event.name),
        contains('Pride Month'),
      );
      expect(
        artEventsOn(DateTime(2026, 7, 1)).map((event) => event.name),
        isNot(contains('Pride Month')),
      );
    });

    test('October 15 is both Inktober and Kinktober', () {
      expect(
        artEventsOn(DateTime(2026, 10, 15)).map((event) => event.name).toList(),
        ['Inktober', 'Kinktober'],
      );
    });

    test('Mermay, ArtFight and Huevember land in their months', () {
      expect(artEventsOn(DateTime(2026, 5, 12)).map((event) => event.name), [
        'Mermay',
      ]);
      expect(artEventsOn(DateTime(2026, 7, 4)).map((event) => event.name), [
        'ArtFight',
      ]);
      expect(artEventsOn(DateTime(2026, 11, 20)).map((event) => event.name), [
        'Huevember',
      ]);
    });

    test('a day with no event returns empty', () {
      expect(artEventsOn(DateTime(2026, 2, 10)), isEmpty);
      expect(artEventsOn(DateTime(2026, 12, 25)), isEmpty);
    });

    test('whole-month events label their month', () {
      expect(
        const ArtEvent(
          name: 'Pride Month',
          month: 6,
          blurb: '',
        ).dateLabel(2026),
        'All of June',
      );
    });
  });
}
