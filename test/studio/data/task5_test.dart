import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase db;
  late StudioRepository repo;
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = StudioRepository(database: db);
  });
  tearDown(() => db.close());

  test(
    '§168 offers, shop list finished only bought+paid, auto list once',
    () async {
      final materialId = await repo.insertMaterial(StudioMaterial(name: 'Fur'));
      await repo.saveMaterialOffer(
        MaterialOffer(
          materialId: materialId,
          provider: 'B',
          price: 20,
          currency: 'USD',
        ),
      );
      await repo.saveMaterialOffer(
        MaterialOffer(
          materialId: materialId,
          provider: 'A',
          price: 10,
          currency: 'USD',
        ),
      );
      expect((await repo.materialOffers(materialId)).first.provider, 'A');
      final listId = await repo.ensureShopListForWork(
        workId: 7,
        title: 'Suit',
        materials: [
          (materialId: materialId, name: 'Fur', price: 99, currency: 'MXN'),
        ],
      );
      expect(
        await repo.ensureShopListForWork(
          workId: 7,
          title: 'Suit',
          materials: const [],
        ),
        listId,
      );
      var list = (await repo.allShopLists()).single;
      expect(list.items.single.provider, 'A');
      expect(list.isFinished, isFalse);
      await repo.saveShopListItem(list.items.single.copyWith(bought: true));
      list = (await repo.allShopLists()).single;
      expect(list.isFinished, isFalse);
      await repo.saveShopListItem(list.items.single.copyWith(paid: true));
      expect((await repo.allShopLists()).single.isFinished, isTrue);
    },
  );

  test(
    '§169 services/wishlist scopes, active toggle, downloads categories',
    () async {
      final id = await repo.saveService(
        const StudioService(
          name: 'Patreon',
          period: ServicePeriod.monthly,
          installmentsTotal: 3,
        ),
      );
      await repo.saveService(
        const StudioService(scope: ServiceScope.wishlist, name: 'BOOTH item'),
      );
      expect(
        (await repo.allServices(ServiceScope.service)).single.isSubscription,
        isTrue,
      );
      expect(
        (await repo.allServices(ServiceScope.wishlist)).single.name,
        'BOOTH item',
      );
      final s = (await repo.allServices(ServiceScope.service)).single;
      await repo.saveService(s.copyWith(active: false, installmentsPaid: 1));
      expect(
        (await repo.allServices(ServiceScope.service)).single.active,
        isFalse,
      );
      await repo.deleteService(id);
      expect(await repo.allServices(ServiceScope.service), isEmpty);
      for (final c in DownloadCategory.values)
        await repo.saveDownload(StudioDownload(category: c, title: c.name));
      // §302: Posts/Comics/Music-Video/Wikis/Feeds/Fanfics/
      // Characters.
      expect((await repo.allDownloads()).length, 7);
      expect(
        (await repo.allDownloads(DownloadCategory.wikis)).single.title,
        'wikis',
      );
    },
  );

  test('§170 drawer destinations exist in agreed places', () {
    final paths = rootDestintations.map((d) => d.path).toList();
    expect(paths.indexOf('/shop-lists'), paths.indexOf('/materials') + 1);
    expect(paths.indexOf('/services'), paths.indexOf('/shop-lists') + 1);
    expect(paths.indexOf('/wishlist'), greaterThan(paths.indexOf('/journal')));
    expect(
      paths.indexOf('/wishlist'),
      lessThan(paths.indexOf('/contact-list')),
    );
    expect(paths, contains('/downloads'));
  });

  test(
    '§201 bought marking, subscription active/inactive, shop list cart',
    () async {
      // Full payment and specific-periods elements can be
      // marked bought; a subscription never can.
      final fullId = await repo.saveService(
        const StudioService(
          scope: ServiceScope.wishlist,
          name: 'Figure',
          productFormat: ProductFormat.merch,
          price: 100,
        ),
      );
      final periodId = await repo.saveService(
        const StudioService(
          scope: ServiceScope.wishlist,
          name: 'Commission',
          productFormat: ProductFormat.service,
          period: ServicePeriod.monthly,
          installmentsTotal: 3,
        ),
      );
      final subId = await repo.saveService(
        const StudioService(
          scope: ServiceScope.wishlist,
          name: 'Patreon',
          productFormat: ProductFormat.subscription,
          period: ServicePeriod.monthly,
          installmentsTotal: 0,
          bought: true,
        ),
      );
      var items = await repo.allServices(ServiceScope.wishlist);
      StudioService byId(int id) => items.firstWhere((s) => s.id == id);
      expect(byId(fullId).canMarkBought, isTrue);
      expect(byId(periodId).canMarkBought, isTrue);
      expect(byId(subId).canMarkBought, isFalse);
      expect(byId(subId).effectiveBought, isFalse);
      expect(byId(subId).wishlistStatusLabel, 'Active');
      await repo.saveService(byId(subId).copyWith(active: false));
      items = await repo.allServices(ServiceScope.wishlist);
      expect(byId(subId).wishlistStatusLabel, 'Inactive');

      // Cart: mark elements in, dedupe, finished when all
      // bought, bought syncs both ways.
      final listId = await repo.saveShopList(
        const ShopList(name: 'Cart', scope: 'wishlist'),
      );
      await repo.addWishlistItemToShopList(listId: listId, item: byId(fullId));
      await repo.addWishlistItemToShopList(listId: listId, item: byId(fullId));
      await repo.addWishlistItemToShopList(
        listId: listId,
        item: byId(periodId),
      );
      expect(
        () => repo.addWishlistItemToShopList(listId: listId, item: byId(subId)),
        throwsStateError,
      );
      var list = (await repo.allShopLists(scope: 'wishlist')).single;
      expect(list.items.length, 2);
      expect(list.isFinished, isFalse);
      // Creator lists stay apart.
      expect(await repo.allShopLists(scope: 'creator'), isEmpty);

      await repo.setShopListItemBought(
        list.items.firstWhere((e) => e.serviceId == fullId),
        true,
      );
      items = await repo.allServices(ServiceScope.wishlist);
      expect(byId(fullId).effectiveBought, isTrue);
      list = (await repo.allShopLists(scope: 'wishlist')).single;
      expect(list.isFinished, isFalse);

      // Marking bought on the element finishes the cart.
      await repo.saveService(byId(periodId).copyWith(bought: true));
      list = (await repo.allShopLists(scope: 'wishlist')).single;
      expect(list.isFinished, isTrue);

      // Closed list takes no new elements; reopening does.
      await repo.saveShopList(list.copyWith(closed: true));
      final otherId = await repo.saveService(
        const StudioService(
          scope: ServiceScope.wishlist,
          name: 'Plushie',
          productFormat: ProductFormat.product,
        ),
      );
      items = await repo.allServices(ServiceScope.wishlist);
      expect(
        () =>
            repo.addWishlistItemToShopList(listId: listId, item: byId(otherId)),
        throwsStateError,
      );
      list = (await repo.allShopLists(scope: 'wishlist')).single;
      await repo.saveShopList(list.copyWith(closed: false));
      await repo.addWishlistItemToShopList(listId: listId, item: byId(otherId));
      list = (await repo.allShopLists(scope: 'wishlist')).single;
      expect(list.items.length, 3);
      expect(list.isFinished, isFalse);

      // Removing from the list keeps the Wishlist element.
      await repo.deleteShopListItem(
        list.items.firstWhere((e) => e.serviceId == otherId).id!,
      );
      list = (await repo.allShopLists(scope: 'wishlist')).single;
      expect(list.items.length, 2);
      expect(list.isFinished, isTrue);
      items = await repo.allServices(ServiceScope.wishlist);
      expect(byId(otherId).name, 'Plushie');
    },
  );

  test('§576 shop list hover file/url/post round-trips', () async {
    for (final NoteImage hover in [
      NoteImage.file('hover.png'),
      NoteImage.url('https://example.com/hover.png'),
      NoteImage.post('https://derpibooru.org/images/3942193'),
    ]) {
      final int id = await repo.saveShopList(
        ShopList(name: 'Hover ${hover.kind}', hover: hover),
      );
      final ShopList saved = (await repo.allShopLists()).firstWhere(
        (l) => l.id == id,
      );
      expect(saved.hover, hover);
    }
    // Edit: change then clear the hover; closed toggle keeps it.
    ShopList list = (await repo.allShopLists()).first;
    await repo.saveShopList(list.copyWith(closed: true));
    list = (await repo.allShopLists()).firstWhere((l) => l.id == list.id);
    expect(list.hover, isNotNull);
    await repo.saveShopList(list.copyWith(clearHover: true));
    list = (await repo.allShopLists()).firstWhere((l) => l.id == list.id);
    expect(list.hover, isNull);
  });
}
