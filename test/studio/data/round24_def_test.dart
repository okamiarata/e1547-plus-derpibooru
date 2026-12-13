import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal [QueryExecutorUser] so a bare executor can be opened
/// for the v15 → v16 upgrade test below.
class _MigrationTestUserV15 extends QueryExecutorUser {
  @override
  int get schemaVersion => 15;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

/// Round 24 D/E/F — Custom Templates v2, Materials and YCH:
/// currencies, digital software, user-created commission types,
/// template images and the mosaic cover, materials on templates
/// and requests with the include-price checkbox, the materials
/// library and its categories, mixed-currency quote totals, the
/// YCH kind and the Uncategorized filter, and the schema v15 →
/// v16 migration on a real in-memory database.
void main() {
  group('StudioCurrency', () {
    test('has the twelve currencies with distinct codes', () {
      expect(StudioCurrency.values.length, 13);
      expect(StudioCurrency.values.map((currency) => currency.code), [
        'MXN',
        'USD',
        'COP',
        'EUR',
        'GBP',
        'BRL',
        'ARS',
        'CLP',
        'PEN',
        'JPY',
        'CAD',
        'AUD',
        'CNY',
      ]);
      expect(
        StudioCurrency.values.map((currency) => currency.code).toSet().length,
        12,
      );
    });

    test(r'shows symbol + code, so the shared \$ is unambiguous', () {
      expect(StudioCurrency.mxn.displayLabel, r'$ MXN');
      expect(StudioCurrency.usd.displayLabel, r'$ USD');
      expect(StudioCurrency.eur.displayLabel, '€ EUR');
      expect(StudioCurrency.gbp.displayLabel, '£ GBP');
      expect(StudioCurrency.brl.displayLabel, r'R$ BRL');
      expect(StudioCurrency.pen.displayLabel, 'S/ PEN');
      expect(StudioCurrency.jpy.displayLabel, '¥ JPY');
    });

    test('fromCode falls back to USD, format shows symbol + code', () {
      expect(StudioCurrency.fromCode('MXN'), StudioCurrency.mxn);
      expect(StudioCurrency.fromCode('EUR'), StudioCurrency.eur);
      expect(StudioCurrency.fromCode('nope'), StudioCurrency.usd);
      expect(StudioCurrency.fromCode(null), StudioCurrency.usd);
      expect(formatCurrencyAmount(45, 'MXN'), r'$ 45.00 MXN');
      expect(formatCurrencyAmount(45, 'EUR'), '€ 45.00 EUR');
      expect(formatCurrencyAmount(45, null), r'$ 45.00 USD');
    });
  });

  group('StudioSoftware', () {
    test('lists the digital software Okami named, plus Other', () {
      expect(StudioSoftware.values.map((software) => software.name), [
        'clipStudioPaint',
        'photoshop',
        'krita',
        'procreate',
        'procraft',
        'goPaint',
        'affinity',
        'gimp',
        'blender',
        'figma',
        'medibang',
        'ibisPaint',
        'other',
      ]);
      expect(StudioSoftware.clipStudioPaint.label, 'Clip Studio Paint');
      expect(StudioSoftware.goPaint.label, 'GoPaint');
      expect(StudioSoftware.procraft.label, 'Procraft');
      expect(StudioSoftware.fromName('krita'), StudioSoftware.krita);
      expect(StudioSoftware.fromName('nope'), isNull);
      expect(StudioSoftware.fromName(null), isNull);
    });

    test('the label is the custom name for Other', () {
      expect(digitalSoftwareLabel(StudioSoftware.krita, ''), 'Krita');
      expect(digitalSoftwareLabel(StudioSoftware.other, 'MyPaint'), 'MyPaint');
      expect(digitalSoftwareLabel(StudioSoftware.other, ''), 'Other');
      expect(digitalSoftwareLabel(null, ''), '');
    });
  });

  group('StudioTemplateType other', () {
    test('has the 14 built-in types plus Other', () {
      expect(StudioTemplateType.values.length, 15);
      expect(StudioTemplateType.other.label, 'Other (custom)');
      expect(StudioTemplateType.fromName('other'), StudioTemplateType.other);
    });

    test('displayType is the custom name for Other', () {
      final StudioTemplate template = StudioTemplate(
        name: 'Animated YCH',
        type: StudioTemplateType.other,
        customType: 'Animated YCH',
      );
      expect(template.displayType, 'Animated YCH');
      expect(
        StudioTemplate(
          name: 'Fullbody',
          type: StudioTemplateType.fullbody,
        ).displayType,
        'Fullbody',
      );
      expect(
        StudioTemplate(
          name: 'Other, unnamed',
          type: StudioTemplateType.other,
        ).displayType,
        'Other (custom)',
      );
    });
  });

  group('StudioTemplate round 24 fields', () {
    test('round-trips currency, software, images and materials', () {
      final StudioTemplate template = StudioTemplate(
        name: 'Fullbody digital',
        type: StudioTemplateType.fullbody,
        cost: 45,
        currency: StudioCurrency.mxn,
        software: StudioSoftware.clipStudioPaint,
        images: const [
          CharacterImage(kind: 'url', path: 'https://example.com/cover.png'),
        ],
        materials: const [
          WorkMaterial(label: 'Paper', price: 30, includePrice: true),
        ],
      );
      final StudioTemplate restored = StudioTemplate.fromRow(template.toJson());
      expect(restored.cost, 45);
      expect(restored.currency, StudioCurrency.mxn);
      expect(restored.software, StudioSoftware.clipStudioPaint);
      expect(restored.displaySoftware, 'Clip Studio Paint');
      expect(restored.mainImage?.path, 'https://example.com/cover.png');
      expect(restored.materials.length, 1);
      expect(restored.materials.single.label, 'Paper');
      expect(restored.materials.single.includePrice, isTrue);
    });

    test('a legacy row without the new columns reads as USD, no software', () {
      final StudioTemplate template = StudioTemplate.fromRow({
        'name': 'Old',
        'type': 'fullbody',
        'cost': 20,
        'medium': 'digital',
      });
      expect(template.currency, StudioCurrency.usd);
      expect(template.software, isNull);
      expect(template.customType, '');
      expect(template.images, isEmpty);
      expect(template.materials, isEmpty);
    });

    test('new templates default to MXN', () {
      expect(StudioTemplate(name: 'New').currency, StudioCurrency.mxn);
    });
  });

  group('StudioWork round 24 fields', () {
    test('round-trips currency, software, type and materials', () {
      final StudioWork work = StudioWork(
        title: 'Request',
        requestType: 'Animated YCH',
        price: 60,
        currency: StudioCurrency.cop,
        medium: StudioMedium.digital,
        software: StudioSoftware.procreate,
        materials: const [
          WorkMaterial(label: 'Canvas', price: 100, includePrice: false),
        ],
      );
      final StudioWork restored = StudioWork.fromRow(work.toJson());
      expect(restored.requestType, 'Animated YCH');
      expect(restored.currency, StudioCurrency.cop);
      expect(restored.software, StudioSoftware.procreate);
      expect(restored.displaySoftware, 'Procreate');
      expect(restored.materials.single.includePrice, isFalse);
      expect(restored.materialsTotalsByCurrency, isEmpty);
    });

    test('a legacy row without the new columns reads as unset', () {
      final StudioWork work = StudioWork.fromRow({'title': 'Legacy'});
      expect(work.currency, isNull);
      expect(work.software, isNull);
      expect(work.requestType, '');
      expect(work.materials, isEmpty);
    });

    test('included materials total per currency', () {
      final StudioWork work = StudioWork(
        title: 'Traditional',
        medium: StudioMedium.traditional,
        materials: const [
          WorkMaterial(label: 'Paper', price: 30),
          WorkMaterial(label: 'Paint', price: 50),
          WorkMaterial(label: 'Brush', price: 10, currency: StudioCurrency.usd),
          WorkMaterial(label: 'Gift', price: 99, includePrice: false),
        ],
      );
      expect(work.materialsTotalsByCurrency, {'MXN': 80, 'USD': 10});
    });
  });

  group('WorkMaterial', () {
    test('snapshots a library material, included by default', () {
      final StudioMaterial material = StudioMaterial(
        id: 7,
        name: 'Watercolor paper',
        price: 120,
        currency: StudioCurrency.mxn,
      );
      final WorkMaterial picked = WorkMaterial.fromMaterial(material);
      expect(picked.materialId, 7);
      expect(picked.label, 'Watercolor paper');
      expect(picked.price, 120);
      expect(picked.currency, StudioCurrency.mxn);
      expect(picked.includePrice, isTrue);
      final WorkMaterial restored = WorkMaterial.fromJson(picked.toJson());
      expect(restored.includePrice, isTrue);
      expect(WorkMaterial.fromJson({'label': 'Legacy'}).includePrice, isTrue);
    });
  });

  group('StudioMaterial', () {
    test('round-trips its fields and reads its main image', () {
      final StudioMaterial material = StudioMaterial(
        name: 'Canvas',
        category: 'Surfaces',
        tags: ['cotton', 'primed'],
        price: 250,
        currency: StudioCurrency.usd,
        provider: 'Amazon',
        link: 'https://example.com/canvas',
        contact: 'Shop chat',
        stock: 3,
        images: const [
          CharacterImage(kind: 'url', path: 'https://example.com/c.png'),
        ],
      );
      final StudioMaterial restored = StudioMaterial.fromRow(material.toJson());
      expect(restored.name, 'Canvas');
      expect(restored.category, 'Surfaces');
      expect(restored.tags, ['cotton', 'primed']);
      expect(restored.price, 250);
      expect(restored.currency, StudioCurrency.usd);
      expect(restored.provider, 'Amazon');
      expect(restored.link, 'https://example.com/canvas');
      expect(restored.contact, 'Shop chat');
      expect(restored.stock, 3);
      expect(restored.isOutOfStock, isFalse);
      expect(restored.mainImage?.path, 'https://example.com/c.png');
      expect(
        StudioMaterial.fromRow({'name': 'Legacy'}).currency,
        StudioCurrency.mxn,
      );
      expect(StudioMaterial(name: 'Empty').isOutOfStock, isTrue);
    });

    test('matches name, tags, category and provider', () {
      final StudioMaterial material = StudioMaterial(
        name: 'Watercolor paper',
        category: 'Paper',
        provider: 'AliExpress',
        tags: ['cold-press'],
      );
      expect(materialMatchesQuery(material, 'watercolor'), isTrue);
      expect(materialMatchesQuery(material, 'paper cold-press'), isTrue);
      expect(materialMatchesQuery(material, 'aliexpress'), isTrue);
      expect(materialMatchesQuery(material, 'canvas'), isFalse);
      expect(materialMatchesQuery(material, ''), isTrue);
    });
  });

  group('StudioQuote mixed currencies', () {
    StudioQuote quote() => StudioQuote(
      currency: 'MXN',
      baseLabel: 'Fullbody',
      baseAmount: 100,
      services: const [QuoteLine(label: 'Extra char', amount: 50)],
      materials: const [
        QuoteLine(label: 'Paper', amount: 30),
        QuoteLine(label: 'Imported paint', amount: 10, currency: 'USD'),
        QuoteLine(label: 'Gift', amount: 99, includeInTotal: false),
      ],
      shipping: 20,
    );

    test('subtotal and total cover only the quote currency', () {
      final StudioQuote q = quote();
      expect(q.subtotal, 180);
      expect(q.total, 200);
      expect(q.hasMixedCurrencies, isTrue);
      expect(q.totalsByCurrency, {'MXN': 200, 'USD': 10});
    });

    test('single-currency quotes behave as before', () {
      final StudioQuote q = StudioQuote(
        currency: 'USD',
        baseAmount: 40,
        services: const [QuoteLine(label: 'BG', amount: 10)],
        materials: const [QuoteLine(label: 'Paper', amount: 5)],
        rushType: 'percent',
        rushValue: 10,
        shipping: 2,
      );
      expect(q.hasMixedCurrencies, isFalse);
      expect(q.subtotal, 55);
      expect(q.rushAmount, 5.5);
      expect(q.total, 62.5);
      expect(q.totalsByCurrency, {'USD': 62.5});
    });

    test('quote lines round-trip their currency and include flag', () {
      const QuoteLine line = QuoteLine(
        label: 'Paint',
        amount: 10,
        currency: 'USD',
        includeInTotal: false,
      );
      final QuoteLine restored = QuoteLine.fromJson(line.toJson());
      expect(restored.currency, 'USD');
      expect(restored.includeInTotal, isFalse);
      expect(restored.currencyIn('MXN'), 'USD');
      expect(
        const QuoteLine(label: 'Paper', amount: 5).currencyIn('MXN'),
        'MXN',
      );
      expect(
        QuoteLine.fromJson({'label': 'Legacy', 'amount': 5}).includeInTotal,
        isTrue,
      );
    });
  });

  group('PublishedWorkKind ych and Uncategorized', () {
    test('ych is a fifth kind, after fanArt', () {
      expect(PublishedWorkKind.values, [
        PublishedWorkKind.commission,
        PublishedWorkKind.artwork,
        PublishedWorkKind.artTrade,
        PublishedWorkKind.fanArt,
        PublishedWorkKind.ych,
      ]);
      expect(PublishedWorkKind.ych.label, 'YCH');
      expect(PublishedWorkKind.fromName('ych'), PublishedWorkKind.ych);
      expect(publishedWorkKindIcon(PublishedWorkKind.ych), isNotNull);
    });

    test('the filter list is All, kinds, YCH, Uncategorized', () {
      expect(PublishedWorkFilter.values.map((filter) => filter.label), [
        'All',
        'Commissions',
        'Artworks',
        'Art Trades',
        'Fan Arts',
        'YCH',
        'Uncategorized',
      ]);
      expect(
        PublishedWorkFilter.fromKind(PublishedWorkKind.ych),
        PublishedWorkFilter.ych,
      );
      expect(
        PublishedWorkFilter.ych.matchesPost(PublishedWorkKind.ych),
        isTrue,
      );
      expect(
        PublishedWorkFilter.ych.matchesPost(PublishedWorkKind.fanArt),
        isFalse,
      );
      expect(PublishedWorkFilter.uncategorized.matchesPost(null), isTrue);
      expect(
        PublishedWorkFilter.uncategorized.matchesPost(PublishedWorkKind.ych),
        isFalse,
      );
      expect(
        PublishedWorkFilter.uncategorized.matchesManual(PublishedWorkKind.ych),
        isFalse,
      );
    });
  });

  group('StudioRepository round 24', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('round24def');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (MethodCall call) async {
              if (call.method == 'getApplicationSupportDirectory') {
                return supportDir.path;
              }
              return null;
            },
          );
    });

    setUp(() {
      sqlite = AppDatabase(NativeDatabase.memory());
      repository = StudioRepository(database: sqlite);
    });

    tearDown(() async {
      await sqlite.close();
    });

    tearDownAll(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            null,
          );
      await supportDir.delete(recursive: true);
    });

    test('custom types dedupe case-insensitively and delete', () async {
      final int first = await repository.insertCustomType('Animated YCH');
      final int second = await repository.insertCustomType('animated ych');
      expect(first, second);
      expect(await repository.allCustomTypes(), ['Animated YCH']);
      await repository.insertCustomType('Badge XL');
      expect(await repository.allCustomTypes(), ['Animated YCH', 'Badge XL']);
      await repository.deleteCustomType('animated ych');
      expect(await repository.allCustomTypes(), ['Badge XL']);
    });

    test('templates keep currency, software, images and materials', () async {
      final int id = await repository.insertTemplate(
        StudioTemplate(
          name: 'Fullbody',
          type: StudioTemplateType.other,
          customType: 'Animated YCH',
          cost: 60,
          currency: StudioCurrency.eur,
          software: StudioSoftware.krita,
          images: const [
            CharacterImage(kind: 'url', path: 'https://example.com/cover.png'),
          ],
          materials: const [
            WorkMaterial(label: 'Paper', price: 30, includePrice: true),
          ],
        ),
      );
      final StudioTemplate? stored = await repository.getTemplate(id);
      expect(stored?.displayType, 'Animated YCH');
      expect(stored?.currency, StudioCurrency.eur);
      expect(stored?.software, StudioSoftware.krita);
      expect(stored?.mainImage?.path, 'https://example.com/cover.png');
      expect(stored?.materials.single.label, 'Paper');
      await repository.updateTemplate(
        stored!.copyWith(currency: StudioCurrency.mxn),
      );
      expect((await repository.getTemplate(id))?.currency, StudioCurrency.mxn);
    });

    test('works keep currency, software, type and materials', () async {
      final int id = await repository.insertWork(
        StudioWork(
          title: 'Request',
          requestType: 'YCH',
          price: 45,
          currency: StudioCurrency.usd,
          software: StudioSoftware.clipStudioPaint,
          materials: const [WorkMaterial(label: 'Canvas', price: 100)],
        ),
      );
      final StudioWork? stored = await repository.getWork(id);
      expect(stored?.requestType, 'YCH');
      expect(stored?.currency, StudioCurrency.usd);
      expect(stored?.software, StudioSoftware.clipStudioPaint);
      expect(stored?.materials.single.label, 'Canvas');
    });

    test('materials round-trip with CRUD, filters and stock', () async {
      final int paperId = await repository.insertMaterial(
        StudioMaterial(
          name: 'Watercolor paper',
          category: 'Paper',
          tags: ['cold-press'],
          price: 120,
          currency: StudioCurrency.mxn,
          provider: 'Amazon',
          stock: 5,
        ),
      );
      await repository.insertMaterial(
        StudioMaterial(
          name: 'Acrylic paint',
          category: 'Paint',
          price: 8,
          currency: StudioCurrency.usd,
          provider: 'AliExpress',
          stock: 0,
        ),
      );
      expect((await repository.allMaterials()).length, 2);
      expect((await repository.allMaterials(category: 'Paper')).length, 1);
      expect(
        (await repository.allMaterials(provider: 'AliExpress')).single.name,
        'Acrylic paint',
      );
      final StudioMaterial? paper = await repository.getMaterial(paperId);
      expect(paper?.isOutOfStock, isFalse);
      await repository.setMaterialStock(paper!, 0);
      expect((await repository.getMaterial(paperId))?.isOutOfStock, isTrue);
      await repository.updateMaterial(
        paper.copyWith(price: 130, provider: 'Mercado Libre'),
      );
      final StudioMaterial? updated = await repository.getMaterial(paperId);
      expect(updated?.price, 130);
      expect(updated?.provider, 'Mercado Libre');
      await repository.deleteMaterial(paperId);
      expect((await repository.allMaterials()).length, 1);
      expect(await repository.getMaterial(paperId), isNull);
    });

    test('material categories create, rename and delete', () async {
      await repository.insertMaterialCategory('Paper');
      await repository.insertMaterialCategory('paper');
      expect(await repository.allMaterialCategories(), ['Paper']);
      final int id = await repository.insertMaterial(
        StudioMaterial(name: 'Sheet', category: 'Paper'),
      );
      await repository.renameMaterialCategory('Paper', 'Papers');
      expect(await repository.allMaterialCategories(), ['Papers']);
      expect((await repository.getMaterial(id))?.category, 'Papers');
      await repository.deleteMaterialCategory('Papers');
      expect(await repository.allMaterialCategories(), isEmpty);
      // Deleting the category leaves the material's string alone.
      expect((await repository.getMaterial(id))?.category, 'Papers');
    });

    test('material activity is logged', () async {
      await repository.insertMaterial(StudioMaterial(name: 'Ink'));
      final List<StudioActivity> activity = await repository.allActivity();
      expect(
        activity.any(
          (entry) => entry.section == 'material' && entry.target == 'Ink',
        ),
        isTrue,
      );
    });
  });

  group('schema v16 migration', () {
    test('a fresh in-memory database has the v16 tables and columns', () async {
      final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
      addTearDown(sqlite.close);
      expect(sqlite.schemaVersion, 33);
      for (final String table in [
        'studio_materials_table',
        'studio_material_categories_table',
        'studio_custom_types_table',
      ]) {
        final List<QueryRow> rows = await sqlite
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' AND name = ?",
              variables: [Variable.withString(table)],
            )
            .get();
        expect(rows, isNotEmpty, reason: table);
      }
      for (final (String, String) entry in [
        ('studio_templates_table', 'currency'),
        ('studio_templates_table', 'images'),
        ('studio_templates_table', 'materials'),
        ('studio_templates_table', 'software'),
        ('studio_works_table', 'currency'),
        ('studio_works_table', 'request_type'),
        ('studio_works_table', 'materials'),
        ('studio_works_table', 'software'),
      ]) {
        final List<QueryRow> columns = await sqlite
            .customSelect('PRAGMA table_info(${entry.$1})')
            .get();
        expect(
          columns.map((row) => row.read<String>('name')),
          contains(entry.$2),
          reason: '${entry.$1}.${entry.$2}',
        );
      }
    });

    test(
      'the v16 SQL upgrades a v15-shaped database, old rows keep their cost',
      () async {
        final QueryExecutor executor = NativeDatabase.memory();
        addTearDown(executor.close);
        await executor.ensureOpen(_MigrationTestUserV15());
        await executor.runCustom(studioTablesSql);
        await executor.runCustom(studioTablesV12Sql);
        await executor.runCustom(studioTablesV13Sql);
        await executor.runCustom(studioTablesV14Sql);
        await executor.runCustom(studioTablesV15Sql);
        await executor.runCustom(
          'INSERT INTO studio_templates_table '
          '(name, type, cost, medium, created_at, updated_at) '
          "VALUES ('Old template', 'fullbody', 45, 'digital', "
          "'2026-12-03T00:00:00.000', '2026-12-03T00:00:00.000')",
        );
        await executor.runCustom(
          'INSERT INTO studio_works_table '
          '(title, kind, tags, urgency, technique, status, price, '
          'created_at, updated_at) '
          "VALUES ('Old work', 'request', '[]', 'medium', 'acuarela', "
          "'pending', 30, '2026-12-03T00:00:00.000', "
          "'2026-12-03T00:00:00.000')",
        );
        await executor.runCustom(studioTablesV16Sql);
        final List<Map<String, Object?>> templateColumns = await executor
            .runSelect('PRAGMA table_info(studio_templates_table)', []);
        expect(
          templateColumns.map((row) => row['name']),
          containsAll(['currency', 'software', 'images', 'materials']),
        );
        final List<Map<String, Object?>> materialTables = await executor
            .runSelect(
              "SELECT name FROM sqlite_master WHERE type = 'table' AND "
              "name = 'studio_materials_table'",
              [],
            );
        expect(materialTables, isNotEmpty);
        // The old template still reads, in USD (the pre-v16
        // currency), with its cost intact.
        final List<Map<String, Object?>> templates = await executor.runSelect(
          'SELECT * FROM studio_templates_table',
          [],
        );
        final StudioTemplate old = StudioTemplate.fromRow(templates.single);
        expect(old.cost, 45);
        expect(old.currency, StudioCurrency.usd);
      },
    );
  });
}
