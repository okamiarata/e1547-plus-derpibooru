import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §773 Kick 403 headers + numeric title.
void main() {
  const source = StreamingSource(
    name: 'Kick',
    kind: StreamingSourceKind.kick,
    baseUrl: 'https://kick.com',
    secret: 'session=x',
  );

  test('§773 api headers carry desktop browser shape', () {
    final headers = kickApiHeaders(source, 'https://kick.com/following');
    expect(headers['x-app-platform'], 'web');
    expect(headers['User-Agent'], contains('Windows NT'));
    expect(headers['Cookie'], 'session=x');
  });

  test('§773 numeric slug never becomes the title', () {
    final entries = parseKickLivestreams({
      'data': [
        {'slug': '12345678', 'username': 'canal', 'title': 'En vivo'},
      ],
    }, source);
    expect(entries.single.title, isNot(contains('12345678')));
    expect(entries.single.title, contains('canal'));
  });
}
