import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:provider/provider.dart';

import '../_support/environment.dart';
import '../_support/harness.dart';

/// §188 attendees + Notify me, §189 Playlist,
/// §190 Creator sections, §191–§194 Wishlist product
/// type, payment type, subscription, currency, importing
/// a product from its link, §195 images/examples,
/// §196 service type by format, §197 renamed types and
/// §198 Producto/Merch format and §199 name/type/price/
/// NSFW + For Me / Gift contact, §202 purchase history
/// + Services Shop List and §203 task Activities.
void main() {
  late AppDatabase db;
  late StudioRepository repo;
  late PlaylistRepository playlists;
  late TestEnvironment env;
  late AppStorage storage;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
  });

  tearDownAll(() async {
    await env.dispose();
  });

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = StudioRepository(database: db);
    playlists = PlaylistRepository(database: db);
  });
  tearDown(() => db.close());

  test('§188 attendees persist on events, clear on tasks', () async {
    expect(db.schemaVersion, 49);
    final int id = await repo.insertTask(
      StudioTask(
        title: 'Meet',
        kind: StudioTaskKind.event,
        notify: true,
        attendees: const [
          StudioTaskAttendee(contactId: 3, name: 'Juno'),
          StudioTaskAttendee(contactId: 5, name: 'Legoshi'),
        ],
      ),
    );
    final StudioTask saved = (await repo.getTask(id))!;
    expect(saved.attendees.map((a) => a.name), ['Juno', 'Legoshi']);
    expect(saved.notify, isTrue);
    final int plain = await repo.insertTask(
      StudioTask(
        title: 'Plain',
        attendees: const [StudioTaskAttendee(contactId: 3, name: 'Juno')],
      ),
    );
    expect((await repo.getTask(plain))!.attendees, isEmpty);
    expect(StudioTask.fromRow({'title': 'x'}).attendees, isEmpty);
  });

  test('§189 folders are playlists; items file, dedupe, move', () async {
    final int folder = await playlists.createFolder('Fursuit songs');
    final int sub = await playlists.createFolder('Live', parentId: folder);
    expect((await playlists.folders()).single.id, folder);
    expect((await playlists.folders(parentId: folder)).single.id, sub);

    const PlaylistItem song = PlaylistItem(
      title: 'Song',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.gallery,
      artist: 'artist',
      sourceHost: 'furaffinity.net',
      sourcePostId: 42,
      url: 'https://www.furaffinity.net/view/42/',
      filePath: 'https://cdn.example/song.mp3',
    );
    final int itemId = await playlists.addItem(song.copyWith(folderId: folder));
    // Same gallery post in the same folder: no duplicate.
    expect(await playlists.addItem(song.copyWith(folderId: folder)), itemId);
    expect((await playlists.items(folderId: folder)).length, 1);
    expect((await playlists.folders()).single.itemCount, 1);

    await playlists.addItem(
      const PlaylistItem(
        title: 'Clip',
        mediaKind: PlaylistMediaKind.video,
        sourceKind: PlaylistSourceKind.link,
        url: 'https://www.youtube.com/watch?v=abc',
      ),
    );
    expect((await playlists.items()).single.title, 'Clip');

    await playlists.moveItem(itemId, null);
    expect((await playlists.items()).length, 2);
    await playlists.deleteFolder(folder);
    expect(await playlists.allFolders(), isEmpty);
    expect((await playlists.items()).length, 2);

    expect(
      playlistMediaKindFor('https://x.example/a.MP3?dl=1'),
      PlaylistMediaKind.audio,
    );
    expect(playlistMediaKindFor('movie.webm'), PlaylistMediaKind.video);
    expect(playlistMediaKindFor('notes.txt'), isNull);
    // §283: .opus (Snow) and other audio/video formats.
    expect(
      playlistMediaKindFor('4everfreebrony_-_Snow.opus'),
      PlaylistMediaKind.audio,
    );
    expect(playlistMediaKindFor('song.aiff'), PlaylistMediaKind.audio);
    expect(playlistMediaKindFor('clip.3gp'), PlaylistMediaKind.video);
    expect(playlistMediaKindFor('clip.wmv'), PlaylistMediaKind.video);
  });

  test('§190 Creator sections exist as kinds', () {
    expect(
      PublishedWorkKind.values.map((k) => k.label),
      containsAll([
        'Music / Video',
        'Writing',
        'Crafting',
        'Photography',
        'Mixed Media / Others',
      ]),
    );
    expect(
      PublishedWorkKind.fromName('musicVideo'),
      PublishedWorkKind.musicVideo,
    );
    expect(
      PublishedWorkKind.fromName('mixedMediaOthers'),
      PublishedWorkKind.mixedMediaOthers,
    );
  });

  test('§191 wishlist product type persists; service format rules', () async {
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Badge',
        productFormat: ProductFormat.service,
        serviceFormat: ServiceFormat.mixedMedia,
      ),
    );
    await repo.saveService(
      StudioService(
        scope: ServiceScope.wishlist,
        name: 'Print',
        productFormat: ProductFormat.product,
        serviceFormat: ServiceFormat.digital,
      ),
    );
    final List<StudioService> items = await repo.allServices(
      ServiceScope.wishlist,
    );
    final StudioService badge = items.firstWhere((s) => s.name == 'Badge');
    expect(badge.productTypeLabel, 'Service · Mixed Media');
    final StudioService print = items.firstWhere((s) => s.name == 'Print');
    expect(print.productFormat, ProductFormat.product);
    // §198: Producto keeps its digital format.
    expect(print.serviceFormat, ServiceFormat.digital);
    expect(print.productTypeLabel, 'Product · Digital');
    expect(print.productTypeLabelFor(true), 'Producto · Digital');
  });

  test('§197 product types renamed, saved rows survive', () {
    expect(ProductFormat.values.map((f) => f.label), [
      'Product',
      'Merch',
      'Service',
      'Subscription',
    ]);
    // Rows saved before §197 keep reading.
    expect(ProductFormat.fromName('physical'), ProductFormat.product);
    expect(ProductFormat.fromName('digital'), ProductFormat.merch);
    expect(ProductFormat.fromName('product'), ProductFormat.product);
    expect(ProductFormat.fromName('merch'), ProductFormat.merch);
    expect(ProductFormat.fromName('service'), ProductFormat.service);
    expect(ProductFormat.fromName('subscription'), ProductFormat.subscription);
    expect(ProductFormat.fromName('nope'), isNull);
    expect(ProductFormat.fromName(null), isNull);
  });

  test('§198 Producto/Merch format persists; subscription none', () async {
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Keyboard',
        productFormat: ProductFormat.product,
        serviceFormat: ServiceFormat.physical,
      ),
    );
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Artist sticker pack',
        productFormat: ProductFormat.merch,
        serviceFormat: ServiceFormat.mixedMedia,
      ),
    );
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Streaming',
        productFormat: ProductFormat.subscription,
        serviceFormat: ServiceFormat.digital,
        period: ServicePeriod.monthly,
      ),
    );
    final List<StudioService> items = await repo.allServices(
      ServiceScope.wishlist,
    );
    StudioService byName(String name) =>
        items.firstWhere((s) => s.name == name);
    expect(byName('Keyboard').productTypeLabel, 'Product · Physical');
    expect(
      byName('Artist sticker pack').productTypeLabel,
      'Merch · Mixed Media',
    );
    expect(byName('Streaming').serviceFormat, isNull);
    expect(byName('Streaming').productTypeLabel, 'Subscription');
    // Pre-§197 rows: physical/digital was the format itself.
    final StudioService legacyProduct = StudioService.fromRow({
      'name': 'Old print',
      'product_format': 'physical',
      'service_format': '',
    });
    expect(legacyProduct.productFormat, ProductFormat.product);
    expect(legacyProduct.serviceFormat, ServiceFormat.physical);
    expect(legacyProduct.productTypeLabel, 'Product · Physical');
    final StudioService legacyMerch = StudioService.fromRow({
      'name': 'Old download',
      'product_format': 'digital',
      'service_format': '',
    });
    expect(legacyMerch.productFormat, ProductFormat.merch);
    expect(legacyMerch.serviceFormat, ServiceFormat.digital);
    expect(legacyMerch.productTypeLabel, 'Merch · Digital');
  });

  testWidgets('§198 chooser: Producto/Merch pick a format', (tester) async {
    ProductTypeChoice? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                chosen = await showProductTypeChooser(context);
              },
              child: const Text('Choose type'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose type'));
    await tester.pumpAndSettle();
    // Producto is general; Merch is artist/franchise only.
    expect(find.text('General, any product'), findsOneWidget);
    expect(find.text('Only artist or franchise merchandise'), findsOneWidget);
    await tester.tap(find.text('Product'));
    await tester.pumpAndSettle();
    expect(find.text('Format'), findsOneWidget);
    await tester.tap(find.text('Mixed Media'));
    await tester.pumpAndSettle();
    expect(chosen?.format, ProductFormat.product);
    expect(chosen?.serviceFormat, ServiceFormat.mixedMedia);
    expect(chosen?.serviceType, isNull);

    await tester.tap(find.text('Choose type'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Merch'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Digital'));
    await tester.pumpAndSettle();
    expect(chosen?.format, ProductFormat.merch);
    expect(chosen?.serviceFormat, ServiceFormat.digital);
  });

  test('§192 payment type: full or by period with count', () async {
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Full',
        period: ServicePeriod.none,
      ),
    );
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Biweekly plan',
        period: ServicePeriod.biweekly,
        installmentsTotal: 6,
      ),
    );
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Custom plan',
        period: ServicePeriod.other,
        customPeriod: 'every 3 months',
        installmentsTotal: 4,
      ),
    );
    final List<StudioService> items = await repo.allServices(
      ServiceScope.wishlist,
    );
    final StudioService full = items.firstWhere((s) => s.name == 'Full');
    expect(full.isFullPayment, isTrue);
    expect(full.periodLabel, 'Full payment');
    final StudioService biweekly = items.firstWhere(
      (s) => s.name == 'Biweekly plan',
    );
    expect(biweekly.period, ServicePeriod.biweekly);
    expect(biweekly.installmentsTotal, 6);
    expect(biweekly.isSubscription, isTrue);
    final StudioService custom = items.firstWhere(
      (s) => s.name == 'Custom plan',
    );
    expect(custom.periodLabel, 'every 3 months');
    expect(custom.installmentsTotal, 4);
  });

  test('§193 subscription: no number of periods', () async {
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Streaming',
        productFormat: ProductFormat.subscription,
        period: ServicePeriod.monthly,
        installmentsTotal: 12,
      ),
    );
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Yearly sub',
        productFormat: ProductFormat.subscription,
        period: ServicePeriod.yearly,
      ),
    );
    final List<StudioService> items = await repo.allServices(
      ServiceScope.wishlist,
    );
    final StudioService streaming = items.firstWhere(
      (s) => s.name == 'Streaming',
    );
    expect(streaming.productFormat, ProductFormat.subscription);
    expect(streaming.productTypeLabel, 'Subscription');
    expect(streaming.period, ServicePeriod.monthly);
    expect(streaming.installmentsTotal, 0);
    expect(streaming.isSubscription, isTrue);
    final StudioService yearly = items.firstWhere(
      (s) => s.name == 'Yearly sub',
    );
    expect(yearly.installmentsTotal, 0);
    expect(yearly.isSubscription, isTrue);
    expect(ProductFormat.fromName('subscription'), ProductFormat.subscription);
  });

  testWidgets('§193 currency dropdown + subscription chooser', (tester) async {
    final TextEditingController currency = TextEditingController(text: 'MXN');
    addTearDown(currency.dispose);
    ProductTypeChoice? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CurrencyField(controller: currency),
              Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    chosen = await showProductTypeChooser(context);
                  },
                  child: const Text('Choose type'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    // Common currencies are a dropdown, not manual entry.
    expect(find.textContaining('MXN — Mexican peso'), findsOneWidget);
    expect(find.text('Currency code (manual)'), findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    for (final String code in ['USD', 'EUR', 'GBP', 'CNY', 'JPY']) {
      expect(find.textContaining('$code —'), findsWidgets);
    }
    await tester.tap(find.textContaining('USD —').last);
    await tester.pumpAndSettle();
    expect(currency.text, 'USD');
    // Other is the only manual entry.
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other').last);
    await tester.pumpAndSettle();
    expect(find.text('Currency code (manual)'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextField, 'Currency code (manual)'),
      'BRL',
    );
    expect(currency.text, 'BRL');

    await tester.tap(find.text('Choose type'));
    await tester.pumpAndSettle();
    expect(find.text('Subscription'), findsOneWidget);
    await tester.tap(find.text('Subscription'));
    await tester.pumpAndSettle();
    expect(chosen?.format, ProductFormat.subscription);
    expect(chosen?.serviceFormat, isNull);
    expect(chosen?.serviceType, isNull);
  });

  test('§196 service type lists by format, Other last', () {
    final List<ServiceType> physical = ServiceType.forFormat(
      ServiceFormat.physical,
    );
    expect(
      physical.map((t) => t.label),
      containsAll([
        'Traditional commission',
        'Custom fursuit',
        'Custom plushie',
        'Food',
        'Music',
      ]),
    );
    expect(physical, isNot(contains(ServiceType.customVrModel)));
    expect(physical.last, ServiceType.other);

    final List<ServiceType> digital = ServiceType.forFormat(
      ServiceFormat.digital,
    );
    expect(
      digital.map((t) => t.label),
      containsAll([
        'Commission',
        'Music',
        'Custom VR model',
        'Custom avatar',
        'Application',
        'Video game',
        'Video',
        'Custom mod',
        'Custom writing',
        'Fanfic',
      ]),
    );
    expect(digital, isNot(contains(ServiceType.customFursuit)));
    expect(digital.last, ServiceType.other);

    final List<ServiceType> mixed = ServiceType.forFormat(
      ServiceFormat.mixedMedia,
    );
    expect(
      mixed,
      containsAll([
        ...physical.where((t) => t != ServiceType.other),
        ...digital,
      ]),
    );
    expect(mixed.last, ServiceType.other);
    expect(
      ServiceType.physicalMusic.labelFor(ServiceFormat.mixedMedia),
      'Music (physical)',
    );
    expect(
      ServiceType.digitalMusic.labelFor(ServiceFormat.mixedMedia),
      'Music (digital)',
    );
  });

  test('§196 service type persists; format/other rules', () async {
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Suit',
        productFormat: ProductFormat.service,
        serviceFormat: ServiceFormat.physical,
        serviceType: ServiceType.customFursuit,
        customServiceType: 'ignored',
      ),
    );
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Avatar',
        productFormat: ProductFormat.service,
        serviceFormat: ServiceFormat.digital,
        serviceType: ServiceType.customAvatar,
      ),
    );
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Odd job',
        productFormat: ProductFormat.service,
        serviceFormat: ServiceFormat.mixedMedia,
        serviceType: ServiceType.other,
        customServiceType: 'Live drawing + print',
      ),
    );
    // A digital type on a physical service does not survive,
    // and a non-service keeps no type at all.
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Mismatch',
        productFormat: ProductFormat.service,
        serviceFormat: ServiceFormat.physical,
        serviceType: ServiceType.customVrModel,
      ),
    );
    await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Print',
        productFormat: ProductFormat.product,
        serviceFormat: ServiceFormat.physical,
        serviceType: ServiceType.customPlushie,
      ),
    );
    final List<StudioService> items = await repo.allServices(
      ServiceScope.wishlist,
    );
    StudioService byName(String name) =>
        items.firstWhere((s) => s.name == name);
    expect(byName('Suit').serviceType, ServiceType.customFursuit);
    expect(byName('Suit').customServiceType, isEmpty);
    expect(
      byName('Suit').productTypeLabel,
      'Servicio · Physical · Custom fursuit',
    );
    expect(byName('Avatar').serviceType, ServiceType.customAvatar);
    expect(
      byName('Avatar').productTypeLabel,
      'Servicio · Digital · Custom avatar',
    );
    expect(byName('Odd job').serviceType, ServiceType.other);
    expect(byName('Odd job').serviceTypeLabel, 'Live drawing + print');
    expect(byName('Mismatch').serviceType, isNull);
    expect(byName('Print').serviceType, isNull);
    // §198: a Producto keeps its format, just no service type.
    expect(byName('Print').serviceFormat, ServiceFormat.physical);
    expect(byName('Print').productTypeLabel, 'Product · Physical');
  });

  testWidgets('§196 chooser: service format, type, Other text', (tester) async {
    ProductTypeChoice? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                chosen = await showProductTypeChooser(context);
              },
              child: const Text('Choose type'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Choose type'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Servicio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Physical'));
    await tester.pumpAndSettle();
    expect(find.text('Service type'), findsOneWidget);
    expect(find.text('Custom fursuit'), findsOneWidget);
    expect(find.text('Custom VR model'), findsNothing);
    await tester.scrollUntilVisible(find.text('Other'), 120);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other'));
    await tester.pumpAndSettle();
    expect(find.text('Other service type'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Balloon animals');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(chosen?.format, ProductFormat.service);
    expect(chosen?.serviceFormat, ServiceFormat.physical);
    expect(chosen?.serviceType, ServiceType.other);
    expect(chosen?.customServiceType, 'Balloon animals');
  });

  test('§194 product link parser: JSON-LD + OpenGraph', () {
    final ImportedProduct product = parseImportedProductHtml(
      '''
<html><head>
<title>Fallback title</title>
<meta property="og:title" content="OG Badge">
<meta property="og:site_name" content="Furry Shop">
<meta property="og:image" content="/img/badge.png">
<meta property="og:description" content="A shiny badge.">
<script type="application/ld+json">
{"@context":"https://schema.org","@type":"Product",
 "name":"Shiny Badge","brand":{"@type":"Brand","name":"Badge Co"},
 "offers":{"@type":"Offer","price":"1,299.00","priceCurrency":"mxn"}}
</script>
</head><body></body></html>''',
      Uri.parse('https://shop.example/products/badge'),
    );
    expect(product.name, 'Shiny Badge');
    expect(product.provider, 'Furry Shop');
    expect(product.price, 1299);
    expect(product.currency, 'MXN');
    expect(product.imageUrl, 'https://shop.example/img/badge.png');
    expect(product.notes, 'A shiny badge.');
    expect(product.link, 'https://shop.example/products/badge');
    expect(product.isEmpty, isFalse);

    // Meta-only shop (product:price:*), decimal comma.
    final ImportedProduct metaOnly = parseImportedProductHtml('''
<html><head>
<meta property="og:title" content="Print">
<meta property="product:price:amount" content="499,50">
<meta property="product:price:currency" content="EUR">
</head><body></body></html>''', Uri.parse('https://www.example.eu/print'));
    expect(metaOnly.name, 'Print');
    expect(metaOnly.provider, 'example.eu');
    expect(metaOnly.price, 499.5);
    expect(metaOnly.currency, 'EUR');

    // A page declaring nothing is honestly empty.
    final ImportedProduct empty = parseImportedProductHtml(
      '<html><body>hi</body></html>',
      Uri.parse('https://example.com/'),
    );
    expect(empty.isEmpty, isTrue);

    expect(parseProductPrice(r'$ 1,299.00'), 1299);
    expect(parseProductPrice('1.299,00'), 1299);
    expect(parseProductPrice('¥1,980'), 1980);
    expect(parseProductPrice('free'), isNull);
    expect(
      normalizeProductLink('shop.example/p/1').toString(),
      'https://shop.example/p/1',
    );
    expect(
      () => normalizeProductLink('ftp://shop.example/p'),
      throwsA(isA<ProductImportException>()),
    );
  });

  testWidgets('§194 import from link above "or", manual below', (tester) async {
    ImportedProduct? imported;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                ImportProductLinkSection(
                  fetcher: (link) async => const ImportedProduct(
                    name: 'Shiny Badge',
                    provider: 'Furry Shop',
                    price: 1299,
                    currency: 'MXN',
                    link: 'https://shop.example/products/badge',
                  ),
                  onImported: (product) => imported = product,
                ),
                const TextField(decoration: InputDecoration(labelText: 'Name')),
              ],
            ),
          ),
        ),
      ),
    );
    // Import first, then "or", then the manual form.
    final double importY = tester
        .getTopLeft(find.text('Import product from link'))
        .dy;
    final double orY = tester.getTopLeft(find.text('or')).dy;
    final double manualY = tester.getTopLeft(find.text('Name')).dy;
    expect(importY, lessThan(orY));
    expect(orY, lessThan(manualY));

    await tester.enterText(
      find.widgetWithText(TextField, 'Product link'),
      'shop.example/products/badge',
    );
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(imported?.name, 'Shiny Badge');
    expect(imported?.price, 1299);
    expect(find.textContaining('Imported — check the form'), findsOneWidget);

    // A blocked shop says so and the manual form stays.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(
              children: [
                ImportProductLinkSection(
                  fetcher: (link) async => throw const ProductImportException(
                    'The shop blocked this request (bot check, HTTP 403). '
                    'Fill the form below by hand.',
                  ),
                  onImported: (_) {},
                ),
                const TextField(decoration: InputDecoration(labelText: 'Name')),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Product link'),
      'https://shop.example/products/badge',
    );
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(find.textContaining('blocked this request'), findsOneWidget);
    expect(find.text('Name'), findsOneWidget);
  });

  test('§195 images by file/link/post; service examples', () async {
    await repo.saveService(
      StudioService(
        scope: ServiceScope.wishlist,
        name: 'Badge commission',
        productFormat: ProductFormat.service,
        serviceFormat: ServiceFormat.digital,
        images: [
          NoteImage.file('badge.png'),
          NoteImage.url('https://cdn.example/badge.jpg'),
          NoteImage.post('https://booth.pm/en/items/123'),
          NoteImage.post('https://ych.art/auction/abc'),
        ],
        examples: [
          NoteImage.file('example.png'),
          NoteImage.post('https://vgen.co/artist/service/xyz'),
          NoteImage(kind: 'link', value: 'https://example.com/portfolio'),
        ],
      ),
    );
    // Non-service: examples are not kept.
    await repo.saveService(
      StudioService(
        scope: ServiceScope.wishlist,
        name: 'Print',
        productFormat: ProductFormat.product,
        imageUrl: 'https://cdn.example/print.jpg',
        examples: [NoteImage.url('https://cdn.example/nope.jpg')],
      ),
    );
    final List<StudioService> items = await repo.allServices(
      ServiceScope.wishlist,
    );
    final StudioService badge = items.firstWhere(
      (s) => s.name == 'Badge commission',
    );
    expect(badge.effectiveImages.map((i) => i.kind), [
      'file',
      'url',
      'post',
      'post',
    ]);
    // Legacy single-image column mirrors the first direct URL.
    expect(badge.imageUrl, 'https://cdn.example/badge.jpg');
    expect(badge.effectiveExamples.map((i) => i.kind), [
      'file',
      'post',
      'link',
    ]);
    final StudioService print = items.firstWhere((s) => s.name == 'Print');
    expect(print.effectiveImages.single.kind, 'url');
    expect(print.effectiveExamples, isEmpty);
    // Legacy row: only image_url reads as one URL image.
    expect(
      StudioService.fromRow({
        'name': 'Old',
        'image_url': 'https://cdn.example/old.jpg',
      }).effectiveImages.single.value,
      'https://cdn.example/old.jpg',
    );
    // Commissions / Shop post links parse as publications,
    // so CoverImage resolves them to the post image.
    for (final String link in [
      'https://booth.pm/en/items/123',
      'https://ych.art/auction/abc',
      'https://ych.commishes.com/auction/show/abc/',
      'https://vgen.co/artist/service/xyz',
      'https://commiss.io/listings/abc',
      'https://furforge.com/listing/1/abc',
    ]) {
      expect(parseCharacterPublicationLink(link), isNotNull, reason: link);
    }
    expect(
      parseCharacterPublicationLink('https://ych.art/auction/abc')?.kind,
      'customhost',
    );
  });

  testWidgets('§195 images/examples fields add and remove', (tester) async {
    List<NoteImage> images = [NoteImage.url('https://cdn.example/a.jpg')];
    List<NoteImage> examples = const [
      NoteImage(kind: 'link', value: 'https://example.com/portfolio'),
    ];
    await tester.pumpWidget(
      env.app(
        Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  ServiceImagesField(
                    label: 'Images',
                    images: images,
                    onChanged: (v) => setState(() => images = v),
                  ),
                  ServiceImagesField(
                    label: 'Examples',
                    examples: true,
                    images: examples,
                    onChanged: (v) => setState(() => examples = v),
                  ),
                ],
              ),
            ),
          ),
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Images'), findsOneWidget);
    expect(find.text('Add image'), findsOneWidget);
    expect(find.text('Examples'), findsOneWidget);
    expect(find.text('Add example'), findsOneWidget);
    expect(find.text('example.com'), findsOneWidget);

    // Add example -> Link dialog -> tile appears.
    await tester.tap(find.text('Add example'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('Image (file or link)'), findsOneWidget);
    expect(find.text('Post link'), findsOneWidget);
    await tester.tap(find.text('Link'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.enterText(
      find.widgetWithText(TextField, 'Link *'),
      'https://shop.example/work',
    );
    await tester.tap(find.text('Add'));
    await tester.pump(const Duration(milliseconds: 350));
    expect(examples.length, 2);
    expect(examples.last.kind, 'link');

    // Remove the image tile.
    await tester.tap(find.byTooltip('Remove').first);
    await tester.pump(const Duration(milliseconds: 350));
    expect(images, isEmpty);
    expect(find.textContaining('No images yet'), findsOneWidget);
  });

  testWidgets('§188/§189 editor attendees/Notify me + Playlist page', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      env.app(
        StudioTaskEditorPage(
          task: StudioTask(title: 'Meet', kind: StudioTaskKind.event),
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Attendees'), findsOneWidget);
    expect(find.text('Add attendee'), findsOneWidget);
    expect(find.text('Notify me'), findsOneWidget);
    expect(find.textContaining('System notification'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );

    await tester.pumpWidget(
      env.app(
        const PlaylistPage(),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Playlist'), findsWidgets);
    expect(find.textContaining('No playlists yet'), findsOneWidget);
    expect(find.byTooltip('New playlist folder'), findsOneWidget);
    expect(find.byTooltip('Add audio/video file'), findsOneWidget);
    expect(find.byTooltip('Import from link'), findsOneWidget);
  });

  test('§199 For Me/Gift + NSFW persist; subscription clears gift', () async {
    final int gift = await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Plushie',
        price: 499,
        nsfw: true,
        productFormat: ProductFormat.merch,
        serviceFormat: ServiceFormat.physical,
        isGift: true,
        giftContactId: 7,
        giftContactName: 'Juno',
      ),
    );
    final StudioService saved = (await repo.allServices(
      ServiceScope.wishlist,
    )).singleWhere((s) => s.id == gift);
    expect(saved.name, 'Plushie');
    expect(saved.price, 499);
    expect(saved.nsfw, isTrue);
    expect(saved.effectiveIsGift, isTrue);
    expect(saved.giftContactId, 7);
    expect(saved.giftLabel, 'Gift for Juno');

    final int mine = await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Book',
        productFormat: ProductFormat.product,
        serviceFormat: ServiceFormat.digital,
      ),
    );
    final StudioService forMe = (await repo.allServices(
      ServiceScope.wishlist,
    )).singleWhere((s) => s.id == mine);
    expect(forMe.giftLabel, 'For Me');
    expect(forMe.nsfw, isFalse);

    final int sub = await repo.saveService(
      const StudioService(
        scope: ServiceScope.wishlist,
        name: 'Sub',
        productFormat: ProductFormat.subscription,
        period: ServicePeriod.monthly,
        isGift: true,
        giftContactId: 7,
        giftContactName: 'Juno',
      ),
    );
    final StudioService cleared = (await repo.allServices(
      ServiceScope.wishlist,
    )).singleWhere((s) => s.id == sub);
    expect(cleared.effectiveIsGift, isFalse);
    expect(cleared.giftContactId, isNull);
    expect(cleared.giftLabel, isEmpty);
  });

  test(
    '§202 history: bought records, ranking/note keep, scopes apart',
    () async {
      final int wish = await repo.saveService(
        const StudioService(
          scope: ServiceScope.wishlist,
          name: 'Figure',
          provider: 'Shop',
          price: 800,
          productFormat: ProductFormat.merch,
          serviceFormat: ServiceFormat.physical,
          bought: true,
        ),
      );
      List<PurchaseHistoryEntry> history = await repo.allPurchaseHistory(
        'wishlist',
      );
      expect(history.single.name, 'Figure');
      expect(history.single.sourceId, wish);
      expect(history.single.rating, 0);
      await repo.savePurchaseHistory(
        history.single.copyWith(rating: 5, note: 'Great quality'),
      );
      // Re-saving the bought element refreshes, keeps ranking.
      final StudioService saved = (await repo.allServices(
        ServiceScope.wishlist,
      )).singleWhere((e) => e.id == wish);
      await repo.saveService(saved);
      history = await repo.allPurchaseHistory('wishlist');
      expect(history.length, 1);
      expect(history.single.rating, 5);
      expect(history.single.note, 'Great quality');

      // Services Shop List: bought+paid records in services.
      final int service = await repo.saveService(
        const StudioService(name: 'Commission', provider: 'Artist', price: 300),
      );
      final int list = await repo.saveShopList(
        const ShopList(name: 'Services cart', scope: 'services'),
      );
      final StudioService svc = (await repo.allServices(
        ServiceScope.service,
      )).singleWhere((e) => e.id == service);
      final int entry = await repo.addServiceToShopList(
        listId: list,
        item: svc,
      );
      expect(await repo.addServiceToShopList(listId: list, item: svc), entry);
      ShopList shopList = (await repo.allShopLists(scope: 'services')).single;
      expect(shopList.isFinished, isFalse);
      await repo.saveShopListItem(
        shopList.items.single.copyWith(bought: true, paid: true),
      );
      shopList = (await repo.allShopLists(scope: 'services')).single;
      expect(shopList.isFinished, isTrue);
      final List<PurchaseHistoryEntry> svcHistory = await repo
          .allPurchaseHistory('services');
      expect(svcHistory.single.name, 'Commission');
      expect(await repo.allPurchaseHistory('materials'), isEmpty);

      // Materials scope records from a Creator list item.
      final int matList = await repo.saveShopList(
        const ShopList(name: 'Materials cart'),
      );
      await repo.saveShopListItem(
        ShopListItem(
          listId: matList,
          materialId: 9,
          name: 'Foam',
          price: 120,
          bought: true,
          paid: true,
        ),
      );
      expect((await repo.allPurchaseHistory('materials')).single.name, 'Foam');
    },
  );

  test('§203 activities block finishing until all checked', () async {
    final int id = await repo.insertTask(
      StudioTask(
        title: 'Fursuit head',
        done: true,
        activities: const [
          StudioTaskActivity(title: 'Foam base', done: true),
          StudioTaskActivity(title: 'Fur'),
        ],
      ),
    );
    StudioTask saved = (await repo.getTask(id))!;
    expect(saved.activities.length, 2);
    expect(saved.activitiesDone, 1);
    expect(saved.canFinish, isFalse);
    expect(saved.done, isFalse);
    await expectLater(repo.setTaskDone(saved, true), throwsStateError);
    await repo.updateTask(
      saved.copyWith(
        activities: const [
          StudioTaskActivity(title: 'Foam base', done: true),
          StudioTaskActivity(title: 'Fur', done: true),
        ],
      ),
    );
    saved = (await repo.getTask(id))!;
    expect(saved.canFinish, isTrue);
    await repo.setTaskDone(saved, true);
    expect((await repo.getTask(id))!.done, isTrue);
    // Events keep no activities.
    final int event = await repo.insertTask(
      StudioTask(
        title: 'Meet',
        kind: StudioTaskKind.event,
        activities: const [StudioTaskActivity(title: 'X')],
      ),
    );
    expect((await repo.getTask(event))!.activities, isEmpty);
  });

  testWidgets('§202/§203 history page stars + editor activities', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      env.app(
        StudioTaskEditorPage(
          task: StudioTask(
            id: 1,
            title: 'Task',
            activities: const [
              StudioTaskActivity(title: 'One', done: true),
              StudioTaskActivity(title: 'Two'),
            ],
          ),
        ),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Activities'), findsOneWidget);
    expect(find.text('Add activity'), findsOneWidget);
    expect(find.textContaining('Activities 1/2 checked'), findsOneWidget);
    expect(find.text('Finished'), findsOneWidget);
    final CheckboxListTile finished = tester.widget<CheckboxListTile>(
      find.ancestor(
        of: find.text('Finished'),
        matching: find.byType(CheckboxListTile),
      ),
    );
    expect(finished.onChanged, isNull);

    await tester.pumpWidget(
      env.app(
        const PurchaseHistoryPage(scope: 'wishlist'),
        providers: [Provider<AppStorage>.value(value: storage)],
      ),
    );
    await env.settle(tester, animating: true);
    expect(find.text('Purchase history'), findsWidgets);
  });
}
