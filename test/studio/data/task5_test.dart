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
      expect((await repo.allDownloads()).length, 5);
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
}
