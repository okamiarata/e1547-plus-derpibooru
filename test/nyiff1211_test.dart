import 'package:e1547/files/data/cache.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    '§1211 Nyiff covers/pages carry own Referer + browser UA, no cookie',
    () {
      for (final String url in [
        'https://nyiff.net/content/13472/t/1.webp',
        'https://nyiff.net/content/13472/1.webp',
        'https://www.nyiff.net/content/13472/t/2.webp',
      ]) {
        final Map<String, String>? headers = mediaHttpHeaders(url);
        expect(headers?['Referer'], 'https://nyiff.net/', reason: url);
        expect(headers?['User-Agent'], contains('Mozilla/5.0'), reason: url);
        expect(headers?.containsKey('Cookie'), isFalse, reason: url);
      }
    },
  );

  test('§1211 other hosts untouched, lookalike gets nothing', () {
    expect(mediaHttpHeaders('https://example.com/w.jpg'), isNull);
    expect(mediaHttpHeaders('https://notnyiff.net/content/1/t/1.webp'), isNull);
  });

  test('§1211 enmienda log: solo host Nyiff deja línea de fallo media', () {
    expect(nyiffMediaLogHost('nyiff.net'), isTrue);
    expect(nyiffMediaLogHost('www.NYIFF.net'), isTrue);
    expect(nyiffMediaLogHost('notnyiff.net'), isFalse);
    expect(nyiffMediaLogHost('example.com'), isFalse);
  });
}
