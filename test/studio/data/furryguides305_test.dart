import 'package:e1547/studio/data/furryguides.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§305 JSON-LD events parse with prices and dedupe uid', () {
    final events = parseFurryGuidesEvents('''
<html><head><script type="application/ld+json">
{"@context":"https://schema.org","@graph":[
 {"@type":"Event","name":"Confuror","startDate":"2027-10-29",
  "endDate":"2027-11-01",
  "url":"https://furryguides.com/conventions/confuror-convention",
  "location":{"@type":"Place","name":"Expo Guadalajara",
   "address":{"addressLocality":"Guadalajara","addressCountry":"Mexico"}},
  "offers":[{"@type":"Offer","name":"Attendee","price":"800",
   "priceCurrency":"MXN"}]},
 {"@type":"Event","name":"Confuror","startDate":"2027-10-29",
  "url":"https://furryguides.com/conventions/confuror-convention"}
]}
</script></head><body></body></html>''');
    expect(events, hasLength(1));
    final event = events.single;
    expect(event.name, 'Confuror');
    expect(event.location, contains('Guadalajara'));
    expect(event.prices.single, contains('800 MXN'));
    expect(event.externalUid, 'furryguides:confuror-convention:2027-10-29');
    final task = event.toStudioTask();
    expect(task.kind, StudioTaskKind.event);
    expect(task.eventType, StudioEventType.convention);
    expect(task.dueDate, DateTime(2027, 10, 29));
    expect(task.notes, contains('2027-11-01'));
    expect(task.notes, contains('FurryGuides'));
    expect(task.linkedItems.single.ref, contains('confuror'));
  });

  test('§305 rendered Events list fallback (When/Where/prices)', () {
    final events = parseFurryGuidesEvents('''
<html><body><h2>Events</h2>
<h3>Garras Abiertas</h3>
<ul><li>When: 2027-02-27 to 2027-02-28</li>
<li>Where: Morelia, Mexico</li>
<li>Attendee: 500 MXN</li></ul>
<h3>Not a convention</h3><p>No dates here.</p>
</body></html>''');
    expect(events, hasLength(1));
    expect(events.single.name, 'Garras Abiertas');
    expect(events.single.end, DateTime(2027, 2, 28));
    expect(events.single.location, 'Morelia, Mexico');
    expect(events.single.prices.single, contains('500 MXN'));
  });
}
