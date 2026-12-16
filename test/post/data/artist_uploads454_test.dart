import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§454 artist uploads fallback', () {
    test('danbooru artist token is the plain artist tag', () {
      expect(danbooruArtistQuery('artist:junoandmaxx'), 'junoandmaxx');
      expect(
        danbooruArtistQuery('artist:junoandmaxx animated'),
        'junoandmaxx animated',
      );
      expect(danbooruArtistQuery('uploader:okamiarata'), 'user:okamiarata');
      expect(danbooruArtistQuery('user:okamiarata'), 'user:okamiarata');
    });

    test('danbooru user with no uploads falls back to artist tag', () {
      expect(danbooruUserArtistFallback('user:junoandmaxx'), 'junoandmaxx');
      expect(
        danbooruUserArtistFallback('user:junoandmaxx animated'),
        'junoandmaxx animated',
      );
      expect(danbooruUserArtistFallback('junoandmaxx'), isNull);
    });

    test('philomena uploader falls back to artist tag', () {
      expect(
        philomenaUploaderArtistFallback('uploader:junoandmaxx'),
        'artist:junoandmaxx',
      );
      expect(philomenaUploaderArtistFallback('artist:okami'), isNull);
    });
  });
}
