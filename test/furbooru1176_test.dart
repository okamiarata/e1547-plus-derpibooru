import 'package:e1547/shared/data/philomena.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1176 web-session-only Philomena counts as signed for guest retry', () {
    expect(hasPhilomenaWebSession({'cookie': '_philomena_key=x'}), isTrue);
    expect(hasPhilomenaWebSession({'Cookie': 'user_remember_me=y'}), isTrue);
    expect(hasPhilomenaWebSession({'cookie': 'cf_clearance=z'}), isFalse);
    expect(hasPhilomenaWebSession(null), isFalse);
    expect(philomenaAuthQuery({'cookie': '_philomena_key=x'}), isEmpty);
  });
  test('§1176 Video chip query is animated:true', () {
    expect(philomenaAnimatedTags('', animated: true), 'animated:true');
    expect(translateE621QueryToPhilomena('animated:true'), 'animated:true');
  });
  test('§1176 log: animated empty falls back to real field forms', () {
    expect(
      philomenaAnimatedFallbackTags('safe animated:true', 0),
      'safe mime_type:video/webm',
    );
    expect(
      philomenaAnimatedFallbackTags('animated:true', 1),
      'original_format:gif',
    );
    expect(
      philomenaAnimatedFallbackTags('animated:true', 2),
      'mime_type:video/mp4',
    );
    expect(philomenaAnimatedFallbackTags('animated:true', 3), 'animated');
    expect(philomenaAnimatedFallbackTags('safe', 0), isNull);
    expect(philomenaAnimatedFallbackTags('animated:false', 0), isNull);
  });
}
