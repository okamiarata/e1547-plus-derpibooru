import 'package:e1547/studio/data/external_events.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§309 ponycon.info cards parse to Convention', () {
    final events = parsePonyConEvents('''
<html><body>
<h1>PonyCon Countdown</h1>
<p>All dates are shown in your local timezone.</p>
<article>
  <h2>HarmonyCon 2027: Soaring Higher IRL Convention</h2>
  <p>MLP fan convention in Dallas TX</p>
  <p><b>Starts:</b> Fri, Feb 26 2027</p>
  <p><b>Ends:</b> Sun, Feb 28 2027</p>
  <p><b>Location:</b>
    <a href="https://www.openstreetmap.org/search?query=Dallas">Hyatt Regency Dallas, Texas, USA</a></p>
</article>
<article>
  <h2>Everfree Northwest 2027 IRL Convention</h2>
  <p>North America's largest MLP fan convention.</p>
  <p><b>Starts:</b> Fri, Jul 09 2027</p>
  <p><b>Ends:</b> Sun, Jul 11 2027</p>
  <p><b>Location:</b>
    <a href="https://www.openstreetmap.org/search?query=Bellevue">Hyatt Regency Bellevue on Seattle's Eastside, Washington, USA</a></p>
</article>
<article>
  <h2>PonyFest Online 2026 Online Convention</h2>
  <p><b>Starts:</b> Sat, Dec 19 2026</p>
  <p><b>Ends:</b> Sun, Dec 20 2026</p>
  <p><b>Location:</b> Online</p>
</article>
</body></html>''');
    expect(events, hasLength(3));
    // Sorted by start; the page title never becomes an event.
    final online = events.first;
    expect(online.name, 'PonyFest Online 2026');
    expect(online.start, DateTime(2026, 12, 19));
    expect(online.location, 'Online');

    final harmony = events[1];
    expect(harmony.name, 'HarmonyCon 2027: Soaring Higher');
    expect(harmony.start, DateTime(2027, 2, 26));
    expect(harmony.end, DateTime(2027, 2, 28));
    expect(harmony.location, 'Hyatt Regency Dallas, Texas, USA');
    // No detail link on the card: source home, never OSM.
    expect(harmony.url, 'https://ponycon.info/');
    expect(
      harmony.externalUid,
      'ponycon:harmonycon 2027: soaring higher:2027-02-26',
    );
    final task = harmony.toStudioTask();
    expect(task.eventType, StudioEventType.convention);
    expect(task.dueDate, DateTime(2027, 2, 26));
    expect(task.notes, contains('Runs 2027-02-26 to 2027-02-28.'));
    expect(task.notes, contains('ponycon.info'));
    expect(events[2].name, 'Everfree Northwest 2027');
  });
}
