import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

Identity _identity(int id, String host) =>
    Identity(id: id, host: host, username: 'okamiarata', headers: null);

void main() {
  group('§651 Submit target list omissions', () {
    final Identity yerf = _identity(1, 'https://yerf.metafur.org');
    final Identity pixiv = _identity(2, 'https://www.pixiv.net');
    final Identity pixivR18 = _identity(3, 'https://www.pixiv.net/r18');
    final Identity e621 = _identity(4, 'https://e621.net');
    final Identity anthroArt = _identity(7, 'https://anthro.art');

    test('Yerf is omitted completely, not listed disabled', () {
      expect(isUploadTargetListed(yerf), isFalse);
      expect(uploadTargetIdentities([yerf, e621]), [e621]);
    });

    test('anthro.art is omitted completely, not listed disabled', () {
      expect(isUploadTargetListed(anthroArt), isFalse);
      expect(uploadTargetIdentities([anthroArt, e621]), [e621]);
      expect(isUploadTargetSelectable(anthroArt), isFalse);
    });

    test('Pixiv R-18 duplicate is omitted and general Pixiv stays', () {
      expect(isUploadTargetListed(pixivR18), isFalse);
      expect(isUploadTargetListed(pixiv), isTrue);
      expect(uploadTargetIdentities([pixivR18, pixiv, e621]), [pixiv, e621]);
    });

    test('omitted identities cannot become eligible targets', () {
      expect(isEligibleUploadTarget(yerf), isFalse);
      expect(isEligibleUploadTarget(pixivR18), isFalse);
    });

    test('preparation sources are selectable but not uploadable', () {
      expect(isUploadTargetSelectable(pixiv), isTrue);
      expect(isEligibleUploadTarget(pixiv), isFalse);
      final Identity fa = _identity(5, 'https://www.furaffinity.net');
      expect(
        isUploadTargetSelectable(fa, contentType: UploadContentType.writing),
        isTrue,
      );
      expect(
        isEligibleUploadTarget(fa, contentType: UploadContentType.writing),
        isFalse,
      );
    });

    test('e926 non-Safe and omitted sources are not selectable', () {
      final Identity e926 = _identity(6, 'https://e926.net');
      expect(isUploadTargetSelectable(e926, rating: 'safe'), isTrue);
      expect(isUploadTargetSelectable(e926, rating: 'explicit'), isFalse);
      expect(isUploadTargetSelectable(yerf), isFalse);
      expect(isUploadTargetSelectable(pixivR18), isFalse);
    });

    test('only selected listed sources contribute details', () {
      expect(
        uploadSelectedIdentities([yerf, pixiv, pixivR18, e621], {1, 2, 3}),
        [pixiv],
      );
      expect(uploadSelectedIdentities([pixiv, e621], <int>{}), isEmpty);
    });

    test('empty per-source field inherits global, written customizes', () {
      expect(uploadFieldOrGlobal('', 'Global title'), 'Global title');
      expect(
        uploadFieldOrGlobal('  ', 'Global description'),
        'Global description',
      );
      expect(uploadFieldOrGlobal('Pixiv only', 'Global title'), 'Pixiv only');
    });
  });
}
