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
  });
}
