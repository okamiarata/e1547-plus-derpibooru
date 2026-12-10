import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Philomena Hot is Wilson score within the window', () {
    expect(
      translateE621QueryToPhilomena('order:rank hotwindow:30years'),
      'first_seen_at.gt:30 years ago',
    );
    expect(philomenaSortFromQuery('order:rank'), {
      'sf': 'wilson_score',
      'sd': 'desc',
    });
    expect(
      translateE621QueryToPhilomena('order:rank hotwindow:2weeks'),
      'first_seen_at.gt:2 weeks ago',
    );
    for (final String unit in philomenaHotWindowUnits) {
      expect(
        translateE621QueryToPhilomena('order:rank hotwindow:5$unit'),
        'first_seen_at.gt:5 $unit ago',
      );
    }
  });

  test('Hot window tags replace the window and keep other tags', () {
    expect(
      philomenaHotWindowTags(null, number: 5, unit: 'years'),
      'order:rank hotwindow:5years',
    );
    expect(
      philomenaHotWindowTags(
        'pony order:score hotwindow:30years -explicit',
        number: 5,
        unit: 'years',
      ),
      'pony -explicit order:rank hotwindow:5years',
    );
    expect(philomenaHotWindowFromTags('pony order:rank hotwindow:5years'), (
      number: 5,
      unit: 'years',
    ));
    expect(philomenaHotWindowFromTags('pony'), isNull);
  });

  test('foreground Philomena search jumps queued background work', () async {
    final List<String> order = [];
    Future<void> slot(String name, {bool background = false}) async {
      await philomenaSearchSlot(background: background);
      order.add(name);
    }

    await Future.wait([
      slot('background-1', background: true),
      slot('background-2', background: true),
      slot('background-3', background: true),
      slot('background-4', background: true),
      slot('foreground'),
    ]);
    // The first background slot may already be pacing; the
    // foreground search must not wait behind the rest of the queue.
    expect(order.indexOf('foreground'), lessThan(3));
    expect(order.last, 'background-4');
  });
}
