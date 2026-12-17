import 'package:e1547/identity/identity.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter_test/flutter_test.dart';

Identity _identity(int id, String host) =>
    Identity(id: id, host: host, username: 'okamiarata', headers: null);

void main() {
  group('§652 organic Submit flow', () {
    final List<Identity> accounts = [
      _identity(1, 'https://e621.net'),
      _identity(2, 'https://www.pixiv.net'),
      _identity(3, 'https://www.fanbox.cc'),
      _identity(4, 'https://f-list.net'),
      _identity(5, 'https://booth.pm'),
      _identity(6, 'https://yerf.metafur.org'),
      _identity(7, 'https://www.furaffinity.net'),
      _identity(8, 'https://bsky.app'),
      _identity(9, 'https://sofurry.com'),
      _identity(10, 'https://itaku.ee'),
      _identity(11, 'https://www.newgrounds.com'),
      _identity(12, 'https://e926.net'),
    ];

    test('extra categories show per account family, itch.io disabled', () {
      final List<SubmitExtraCategory> extras = submitExtraCategoriesFor(
        accounts,
      );
      expect(extras, contains(SubmitExtraCategory.fanboxPlan));
      expect(extras, contains(SubmitExtraCategory.itakuCommission));
      expect(extras, contains(SubmitExtraCategory.flistCharacter));
      expect(extras, contains(SubmitExtraCategory.newgroundsGame));
      expect(extras, contains(SubmitExtraCategory.sofurry3d));
      expect(extras, contains(SubmitExtraCategory.pixivCollections));
      expect(extras, isNot(contains(SubmitExtraCategory.weasylCharacter)));
      expect(extras.last, SubmitExtraCategory.itchIo);
      expect(SubmitExtraCategory.itchIo.enabled, isFalse);
      // The itch.io future slot shows even with no accounts.
      expect(submitExtraCategoriesFor(const []), [SubmitExtraCategory.itchIo]);
    });

    test('single artwork lists only available sources', () {
      final List<int> ids = submitAvailableSources(
        accounts,
        contentType: UploadContentType.artwork,
        multiUpload: false,
      ).map((identity) => identity.id).toList();
      expect(ids, containsAll([1, 2, 3, 7, 8, 9, 10, 11, 12]));
      // F-List (extra only), BOOTH (shop) and Yerf (§651) absent.
      expect(ids, isNot(contains(4)));
      expect(ids, isNot(contains(5)));
      expect(ids, isNot(contains(6)));
    });

    test('music hides image-only families', () {
      final List<int> ids = submitAvailableSources(
        accounts,
        contentType: UploadContentType.music,
        multiUpload: false,
      ).map((identity) => identity.id).toList();
      expect(ids, containsAll([3, 7, 9, 11]));
      expect(ids, isNot(contains(1))); // e621
      expect(ids, isNot(contains(2))); // Pixiv
      expect(ids, isNot(contains(8))); // Bluesky
      expect(ids, isNot(contains(10))); // Itaku
    });

    test('multi hides one-file-per-post families', () {
      final List<int> ids = submitAvailableSources(
        accounts,
        contentType: UploadContentType.artwork,
        multiUpload: true,
      ).map((identity) => identity.id).toList();
      expect(ids, containsAll([2, 8, 9, 10]));
      expect(ids, isNot(contains(1))); // e621
      expect(ids, isNot(contains(7))); // FurAffinity
      expect(ids, isNot(contains(11))); // Newgrounds
    });

    test('extra category lists only its family', () {
      final List<Identity> sources = submitAvailableSources(
        accounts,
        contentType: UploadContentType.artwork,
        multiUpload: false,
        extra: SubmitExtraCategory.fanboxPlan,
      );
      expect(sources.map((identity) => identity.id), [3]);
    });

    test('e926 stays Safe-only in the filtered list', () {
      final Identity e926 = accounts.last;
      expect(
        isSubmitSourceAvailable(
          e926,
          contentType: UploadContentType.artwork,
          multiUpload: false,
          rating: 'safe',
        ),
        isTrue,
      );
      expect(
        isSubmitSourceAvailable(
          e926,
          contentType: UploadContentType.artwork,
          multiUpload: false,
          rating: 'explicit',
        ),
        isFalse,
      );
    });

    test('DeviantArt panel draft JSON round-trips Sell', () {
      final String json = deviantArtDraftJson(
        DeviantArtSubmitType.sell,
        const DeviantArtSubmissionDetails(
          title: 'Print',
          sellKind: DeviantArtSellKind.premium,
        ),
      );
      final restored = deviantArtDraftFromJson(json);
      expect(restored?.type, DeviantArtSubmitType.sell);
      expect(restored?.details.title, 'Print');
      expect(restored?.details.sellKind, DeviantArtSellKind.premium);
      expect(deviantArtDraftFromJson(''), isNull);
      expect(deviantArtDraftFromJson('not json'), isNull);
    });

    test('draft item carries extra category, old JSON defaults empty', () {
      const UploadMultiItem item = UploadMultiItem(
        fileName: '',
        submitExtra: 'fanboxPlan',
      );
      final List<UploadMultiItem> restored = uploadMultiItemsFromJson(
        uploadMultiItemsToJson([item]),
      );
      expect(restored.single.submitExtra, 'fanboxPlan');
      final List<UploadMultiItem> old = uploadMultiItemsFromJson(
        '[{"file_name":"a.png"}]',
      );
      expect(old.single.submitExtra, '');
      expect(old.single.deviantart, '');
    });
  });
}
