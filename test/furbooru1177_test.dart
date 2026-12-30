import 'package:e1547/shared/data/philomena.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('§1177 Video fallback ends with animated tag', () {
    expect(philomenaAnimatedFallbackTags('animated:true', 3), 'animated');
    expect(philomenaAnimatedFallbackTags('animated:true', 4), isNull);
  });
  test('§1177 no web session detected honestly', () {
    expect(hasPhilomenaWebSession(null), isFalse);
    expect(hasPhilomenaWebSession({'cookie': '_philomena_key=x'}), isTrue);
  });
}
