import 'package:e1547/studio/data/external_events.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§308 mlpcon.info table + Happening Now parse to Convention', () {
    final events = parseMlpConEvents('''
<html><body>
<div id="wrapper">
  <h1>Trotcon 2026</h1>
  <div><b>Start Date: </b> 12/12/2026</div>
  <div><b>End Date: </b> 12/13/2026</div>
  <div><b>Venue: </b> Online</div>
  <div><b> Location: </b> Online </div>
  <i>Submit an update <a href="/submit?q=trotcon2026">here</a></i>
</div>
<table>
<tr><th>Name</th><th>Start</th><th>End</th><th>Venue</th><th>Location</th><th>Time</th></tr>
<tr class="clickable-row" data-href="/vanhooverponyexpo2027">
  <td><a href="/vanhooverponyexpo2027"><img alt="icon"><span>Vanhoover Pony Expo 2027</span></a></td>
  <td>1/8/2027</td><td>1/10/2027</td>
  <td>Executive Hotel Vancouver Airport</td>
  <td>Richmond, British Columbia, Canada</td>
  <td><span class="countdown-timer">25d</span></td>
</tr>
<tr><td><a href="/marecon2027">marecon 2027</a></td>
  <td>2/19/2027</td><td>2/21/2027</td><td></td><td></td><td></td></tr>
</table>
</body></html>''');
    expect(events, hasLength(3));
    // Happening-now con first (earliest start), Online not doubled.
    final trotcon = events.first;
    expect(trotcon.name, 'Trotcon 2026');
    expect(trotcon.start, DateTime(2026, 12, 12));
    expect(trotcon.end, DateTime(2026, 12, 13));
    expect(trotcon.location, 'Online');
    expect(trotcon.url, 'https://www.mlpcon.info/trotcon2026');
    expect(trotcon.externalUid, 'mlpcon:trotcon2026:2026-12-12');

    final vanhoover = events[1];
    final task = vanhoover.toStudioTask();
    expect(task.eventType, StudioEventType.convention);
    expect(task.dueDate, DateTime(2027, 1, 8));
    expect(task.location, contains('Executive Hotel Vancouver Airport'));
    expect(task.location, contains('Richmond'));
    expect(task.notes, contains('Runs 2027-01-08 to 2027-01-10.'));
    expect(task.notes, contains('mlpcon.info'));
    expect(vanhoover.externalUid, 'mlpcon:vanhooverponyexpo2027:2027-01-08');
    expect(events[2].name, 'marecon 2027');
  });
}
