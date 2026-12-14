import 'package:e1547/studio/data/external_events.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§306 FurryCons JSON-LD calendar parses to Convention', () {
    final events = parseJsonLdEvents(
      '''
<html><head><script type="application/ld+json">
[{"@type":"Event","name":"Pawercon 2027","startDate":"2027-05-21",
  "endDate":"2027-05-23",
  "url":"https://furrycons.com/calendar/pawercon-2027",
  "location":{"@type":"Place","name":"Expo Reforma",
   "address":{"addressLocality":"Mexico City","addressCountry":"Mexico"}}}]
</script></head><body></body></html>''',
      sourceLabel: 'FurryCons',
      uidPrefix: 'furrycons',
    );
    expect(events, hasLength(1));
    final task = events.single.toStudioTask();
    expect(task.eventType, StudioEventType.convention);
    expect(task.dueDate, DateTime(2027, 5, 21));
    expect(task.location, contains('Expo Reforma'));
    expect(task.notes, contains('FurryCons'));
    expect(events.single.externalUid, 'furrycons:pawercon-2027:2027-05-21');
  });

  test('§306 FurMeetsLA JSON-LD parses to Meet with price', () {
    final events = parseJsonLdEvents(
      '''
<html><head><script type="application/ld+json">
{"@type":"Event","name":"Posada Talavera Furs 2026",
 "startDate":"2026-12-13T18:00:00.000+00:00",
 "endDate":"2026-12-14T00:00:00.000+00:00",
 "url":"https://www.furmeetsla.org/eventos/mexico/posada-talavera",
 "location":{"@type":"Place","name":"MUSA Cultura Visual",
  "address":{"addressLocality":"Puebla"}},
 "offers":{"@type":"Offer","price":"160","priceCurrency":"MXN"}}
</script></head><body></body></html>''',
      sourceLabel: 'FurMeetsLA',
      uidPrefix: 'furmeetsla',
      eventType: StudioEventType.meet,
    );
    expect(events, hasLength(1));
    final task = events.single.toStudioTask();
    expect(task.eventType, StudioEventType.meet);
    expect(task.notes, contains('160 MXN'));
    expect(task.notes, contains('FurMeetsLA'));
  });

  test('§306 WikiFur upcoming list: years, ranges, TBA skipped', () {
    final events = parseWikiFurUpcomingEvents('''
<html><body>
<h3>2026</h3>
<ul>
<li>Dec 11-13: <a href="/wiki/Patas">Patas</a>, SP</li>
<li>Dec 30-Jan 1: <a href="/wiki/New_Year%27s_Furry_Festival">New Year's Furry Festival</a>, GA</li>
</ul>
<h3>2027</h3>
<ul>
<li>Jan 2: <a href="/wiki/Growl_(party)">Growl (party)</a>, NY</li>
<li>Jan 14-18: <a href="/wiki/Further_Confusion">Further Confusion</a>, CA</li>
</ul>
<h3>2027 (to be announced)</h3>
<ul><li>Jan 2027?: Creators Anthro Fair</li></ul>
</body></html>''');
    expect(events, hasLength(4));
    final patas = events.first;
    expect(patas.name, 'Patas');
    expect(patas.start, DateTime(2026, 12, 11));
    expect(patas.end, DateTime(2026, 12, 13));
    expect(patas.location, 'SP');
    expect(patas.url, 'https://en.wikifur.com/wiki/Patas');
    // Cross-year range rolls the end into 2027.
    expect(events[1].end, DateTime(2027, 1, 1));
    expect(events[2].name, 'Growl (party)');
    expect(events[2].end, isNull);
    expect(events[3].start, DateTime(2027, 1, 14));
    expect(events[3].toStudioTask().notes, contains('WikiFur'));
  });
}
