import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('radio page HTML resolves stream generically, no hardcode', () {
    const String html = '''
      <html><head><title>Bronies Radio</title></head><body>
      <div class="player" data-stream-url="https://stream.example.net:8443/bronies.mp3"></div>
      <script>var cfg = {"streamURL":"https:\\/\\/cdn.example.org\\/live\\/radio.aac","title":"x"};</script>
      <audio src="/fallback/stream"></audio>
      </body></html>''';
    final List<String> urls = extractRadioStreamUrls(
      html,
      baseUrl:
          'http://p.onlineradiobox.com/mx/bronies/player/?played=1&cs=mx.bronies&os=android',
    );
    expect(urls.first, 'https://stream.example.net:8443/bronies.mp3');
    expect(urls, contains('https://cdn.example.org/live/radio.aac'));
    expect(urls, contains('http://p.onlineradiobox.com/fallback/stream'));
  });

  test('direct stream and playlist detection', () {
    expect(radioUrlLooksLikeDirectStream('https://x.net/stream'), isTrue);
    expect(radioUrlLooksLikeDirectStream('https://x.net/live.mp3'), isTrue);
    expect(
      radioUrlLooksLikeDirectStream(
        'http://p.onlineradiobox.com/mx/bronies/player/?cs=mx.bronies',
      ),
      isFalse,
    );
    expect(parseRadioPlaylistUrls('[playlist]\nFile1=https://x.net:8000/;\n'), [
      'https://x.net:8000/;',
    ]);
    expect(parseRadioPlaylistUrls('#EXTM3U\nhttps://x.net/radio.aac\n'), [
      'https://x.net/radio.aac',
    ]);
  });
}
