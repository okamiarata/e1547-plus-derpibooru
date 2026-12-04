import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal [QueryExecutorUser] so a bare executor can be opened
/// for the v12 → v13 upgrade test below.
class _MigrationTestUser extends QueryExecutorUser {
  @override
  int get schemaVersion => 13;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

void main() {
  group('StudioTemplateType', () {
    test('has exactly the 14 types Okami named, plus Other (round 24)', () {
      expect(StudioTemplateType.values.length, 15);
      expect(StudioTemplateType.values.map((type) => type.name), [
        'iconHeadshot',
        'bust',
        'halfBody',
        'fullbody',
        'referenceSheet',
        'chibi',
        'fullIllustration',
        'wallpaper',
        'animatedIcon',
        'ych',
        'emotesStickers',
        'sketch',
        'characterDesign',
        'badge',
        'other',
      ]);
    });

    test('half-body is labelled with Okami\'s word Middlebody', () {
      expect(StudioTemplateType.halfBody.label, 'Half-Body (Middlebody)');
      expect(StudioTemplateType.iconHeadshot.label, 'Icon / Headshot');
      expect(StudioTemplateType.emotesStickers.label, 'Emotes / Stickers pack');
      expect(
        StudioTemplateType.characterDesign.label,
        'Custom Character Design',
      );
      expect(
        StudioTemplateType.fromName('halfBody'),
        StudioTemplateType.halfBody,
      );
      expect(
        StudioTemplateType.fromName('nope'),
        StudioTemplateType.iconHeadshot,
      );
    });

    test('medium round-trips and defaults to digital', () {
      expect(
        StudioTemplateMedium.fromName('traditional'),
        StudioTemplateMedium.traditional,
      );
      expect(
        StudioTemplateMedium.fromName('nope'),
        StudioTemplateMedium.digital,
      );
      expect(StudioTemplateMedium.digital.label, 'Digital');
      expect(StudioTemplateMedium.traditional.label, 'Traditional');
    });
  });

  group('StudioTemplate', () {
    test('round-trips through the database row', () {
      final StudioTemplate template = StudioTemplate(
        name: 'Fullbody digital',
        type: StudioTemplateType.fullbody,
        cost: 45,
      );
      final StudioTemplate restored = StudioTemplate.fromRow(template.toJson());
      expect(restored.name, 'Fullbody digital');
      expect(restored.type, StudioTemplateType.fullbody);
      expect(restored.cost, 45);
      expect(restored.medium, StudioTemplateMedium.digital);
    });

    test('a legacy row without the new columns gets the defaults', () {
      final StudioTemplate template = StudioTemplate.fromRow({'name': 'Old'});
      expect(template.type, StudioTemplateType.iconHeadshot);
      expect(template.cost, 0);
      expect(template.medium, StudioTemplateMedium.digital);
    });
  });

  group('StudioQuote math', () {
    StudioQuote quote({
      double base = 40,
      List<QuoteLine> services = const [],
      List<QuoteLine> materials = const [],
      String rushType = 'flat',
      double rushValue = 0,
      double shipping = 0,
    }) => StudioQuote(
      baseLabel: 'Fullbody',
      baseAmount: base,
      services: services,
      materials: materials,
      rushType: rushType,
      rushValue: rushValue,
      shipping: shipping,
    );

    test('subtotal is base + services + materials', () {
      final StudioQuote q = quote(
        services: const [
          QuoteLine(label: 'Additional character', amount: 20),
          QuoteLine(label: 'Background (detailed)', amount: 15),
        ],
        materials: const [QuoteLine(label: 'Canvas', amount: 8)],
      );
      expect(q.subtotal, 83);
    });

    test('flat rush adds its value; percent rush is a share of subtotal', () {
      expect(quote(rushValue: 10).rushAmount, 10);
      expect(quote(rushValue: 10).total, 50);
      final StudioQuote percent = quote(
        base: 80,
        rushType: 'percent',
        rushValue: 25,
      );
      expect(percent.rushAmount, 20);
      expect(percent.total, 100);
    });

    test('total is subtotal + rush + shipping', () {
      final StudioQuote q = quote(
        services: const [QuoteLine(label: 'NSFW fee', amount: 10)],
        rushType: 'percent',
        rushValue: 10,
        shipping: 5,
      );
      // Subtotal 50, rush 5, shipping 5.
      expect(q.subtotal, 50);
      expect(q.rushAmount, 5);
      expect(q.total, 60);
    });

    test('project estimate vs budget: remaining and over-budget', () {
      final StudioQuote q = quote(base: 60, shipping: 5);
      const double budget = 100;
      expect(budget - q.total, 35);
      const double smallBudget = 50;
      expect(q.total - smallBudget, 15);
      expect(q.isProject, isFalse);
      expect(q.copyWith(kind: 'project').isProject, isTrue);
    });

    test('round-trips through the database row, lines included', () {
      final StudioQuote q = quote(
        services: const [QuoteLine(label: 'Extra views', amount: 12.5)],
        materials: const [QuoteLine(label: 'Paper', amount: 3)],
        rushType: 'percent',
        rushValue: 50,
        shipping: 7,
      ).copyWith(workId: 4, kind: 'project', currency: 'EUR');
      final StudioQuote restored = StudioQuote.fromRow(q.toJson());
      expect(restored.workId, 4);
      expect(restored.kind, 'project');
      expect(restored.currency, 'EUR');
      expect(restored.baseLabel, 'Fullbody');
      expect(restored.services.single.label, 'Extra views');
      expect(restored.services.single.amount, 12.5);
      expect(restored.materials.single.label, 'Paper');
      expect(restored.rushType, 'percent');
      expect(restored.rushValue, 50);
      expect(restored.shipping, 7);
      expect(restored.total, q.total);
    });

    test('a legacy row without lines gets empty lists and USD', () {
      final StudioQuote q = StudioQuote.fromRow({'base_amount': 10});
      expect(q.services, isEmpty);
      expect(q.materials, isEmpty);
      expect(q.currency, 'USD');
      expect(q.rushType, 'flat');
      expect(q.total, 10);
    });

    test('formatAmount labels the amount and never converts', () {
      expect(formatAmount(12.5, 'USD'), 'USD 12.50');
      expect(formatAmount(0, 'EUR'), 'EUR 0.00');
      expect(formatAmount(3, ''), 'USD 3.00');
    });
  });

  group('StudioWork price / budget', () {
    test('price, budget and templateId round-trip; legacy rows are null', () {
      final StudioWork request = StudioWork(
        title: 'R',
        price: 30,
        templateId: 2,
      );
      final StudioWork restored = StudioWork.fromRow(request.toJson());
      expect(restored.price, 30);
      expect(restored.budget, isNull);
      expect(restored.templateId, 2);

      final StudioWork project = StudioWork(
        title: 'P',
        kind: StudioWorkKind.project,
        budget: 120,
      );
      final StudioWork restoredProject = StudioWork.fromRow(project.toJson());
      expect(restoredProject.budget, 120);
      expect(restoredProject.price, isNull);

      final StudioWork legacy = StudioWork.fromRow({'title': 'Old'});
      expect(legacy.price, isNull);
      expect(legacy.budget, isNull);
      expect(legacy.templateId, isNull);
    });
  });

  group('StudioRepository round 22 pricing', () {
    late AppDatabase sqlite;
    late StudioRepository repository;
    late Directory supportDir;

    setUpAll(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      supportDir = await Directory.systemTemp.createTemp('round22pricing');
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

    test('templates: insert, get, update, delete', () async {
      final int id = await repository.insertTemplate(
        StudioTemplate(
          name: 'Bust digital',
          type: StudioTemplateType.bust,
          cost: 25,
        ),
      );
      await repository.insertTemplate(
        StudioTemplate(
          name: 'Chibi traditional',
          type: StudioTemplateType.chibi,
          cost: 15,
          medium: StudioTemplateMedium.traditional,
        ),
      );
      final StudioTemplate? got = await repository.getTemplate(id);
      expect(got?.name, 'Bust digital');
      expect(got?.type, StudioTemplateType.bust);
      expect(got?.cost, 25);
      expect(got?.medium, StudioTemplateMedium.digital);
      expect((await repository.allTemplates()).length, 2);

      // The cost is editable per template.
      await repository.updateTemplate(got!.copyWith(cost: 30));
      expect((await repository.getTemplate(id))?.cost, 30);

      await repository.deleteTemplate(id);
      expect(await repository.getTemplate(id), isNull);
      expect((await repository.allTemplates()).length, 1);
    });

    test('quotes: insert, get, update, delete, filter by work', () async {
      final int workId = await repository.insertWork(
        StudioWork(title: 'W', price: 10),
      );
      final int id = await repository.insertQuote(
        StudioQuote(
          workId: workId,
          baseLabel: 'Fullbody',
          baseAmount: 40,
          services: const [QuoteLine(label: 'NSFW fee', amount: 10)],
          rushType: 'percent',
          rushValue: 10,
          shipping: 5,
        ),
      );
      await repository.insertQuote(
        StudioQuote(baseLabel: 'Standalone', baseAmount: 5),
      );
      final StudioQuote? got = await repository.getQuote(id);
      expect(got?.workId, workId);
      expect(got?.subtotal, 50);
      expect(got?.total, 60);
      expect((await repository.allQuotes(workId: workId)).length, 1);
      expect((await repository.allQuotes()).length, 2);

      await repository.updateQuote(got!.copyWith(shipping: 10));
      expect((await repository.getQuote(id))?.total, 65);

      await repository.deleteQuote(id);
      expect(await repository.getQuote(id), isNull);
      expect((await repository.allQuotes()).length, 1);
    });

    test('works: price, budget and templateId persist', () async {
      final int templateId = await repository.insertTemplate(
        StudioTemplate(name: 'Icon', cost: 12),
      );
      final int requestId = await repository.insertWork(
        StudioWork(title: 'R', price: 12, templateId: templateId),
      );
      final int projectId = await repository.insertWork(
        StudioWork(title: 'P', kind: StudioWorkKind.project, budget: 200),
      );
      final StudioWork? request = await repository.getWork(requestId);
      expect(request?.price, 12);
      expect(request?.budget, isNull);
      expect(request?.templateId, templateId);
      final StudioWork? project = await repository.getWork(projectId);
      expect(project?.budget, 200);
      expect(project?.price, isNull);

      // Editing the work keeps the template link and updates the
      // price (the editor builds the model directly).
      await repository.updateWork(
        StudioWork(
          id: requestId,
          title: 'R',
          price: 15,
          templateId: templateId,
        ),
      );
      final StudioWork? updated = await repository.getWork(requestId);
      expect(updated?.price, 15);
      expect(updated?.templateId, templateId);
    });

    test('deleteWork unlinks quotes but keeps them', () async {
      final int workId = await repository.insertWork(StudioWork(title: 'W'));
      final int quoteId = await repository.insertQuote(
        StudioQuote(workId: workId, baseLabel: 'Bust', baseAmount: 25),
      );
      await repository.deleteWork(workId);
      final StudioQuote? quote = await repository.getQuote(quoteId);
      expect(quote, isNotNull);
      expect(quote!.workId, isNull);
      expect(quote.baseLabel, 'Bust');
    });

    test('pricing writes are logged with the new sections', () async {
      await repository.insertTemplate(StudioTemplate(name: 'Logged template'));
      await repository.insertQuote(StudioQuote(baseLabel: 'Logged quote'));
      final List<StudioActivity> activity = await repository.allActivity();
      expect(
        activity.map((entry) => entry.section),
        containsAll(['template', 'quote']),
      );
    });
  });

  group('schema v13 migration', () {
    test('a fresh in-memory database has the pricing tables', () async {
      final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
      addTearDown(sqlite.close);
      final List<QueryRow> tables = await sqlite
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' AND "
            "name LIKE 'studio_%'",
          )
          .get();
      final Set<String> names = tables
          .map((row) => row.read<String>('name'))
          .toSet();
      expect(
        names,
        containsAll(['studio_templates_table', 'studio_quotes_table']),
      );
      final List<QueryRow> workColumns = await sqlite
          .customSelect('PRAGMA table_info(studio_works_table)')
          .get();
      expect(
        workColumns.map((row) => row.read<String>('name')),
        containsAll(['price', 'budget', 'template_id']),
      );
    });

    test('the v13 SQL upgrades a v12-shaped database', () async {
      // A database built from the v11 + v12 SQL only, then
      // upgraded with the v13 SQL — the same statements
      // onUpgrade runs for `from < 13`.
      final QueryExecutor executor = NativeDatabase.memory();
      addTearDown(executor.close);
      await executor.ensureOpen(_MigrationTestUser());
      await executor.runCustom(studioTablesSql);
      await executor.runCustom(studioTablesV12Sql);
      await executor.runCustom(studioTablesV13Sql);
      final List<Map<String, Object?>> tables = await executor.runSelect(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND "
        "name LIKE 'studio_%'",
        [],
      );
      final Set<String> names = tables
          .map((row) => row['name'].toString())
          .toSet();
      expect(
        names,
        containsAll(['studio_templates_table', 'studio_quotes_table']),
      );
      final List<Map<String, Object?>> workColumns = await executor.runSelect(
        'PRAGMA table_info(studio_works_table)',
        [],
      );
      expect(
        workColumns.map((row) => row['name']),
        containsAll(['price', 'budget', 'template_id']),
      );
      // And the new tables accept rows (the ALTERs did not break
      // the v12 tables either).
      await executor.runCustom(
        'INSERT INTO studio_templates_table '
        '(name, type, cost, medium, created_at, updated_at) '
        "VALUES ('Bust', 'bust', 25, 'digital', "
        "'2026-12-03T00:00:00.000', '2026-12-03T00:00:00.000')",
      );
      await executor.runCustom(
        'INSERT INTO studio_quotes_table '
        '(kind, currency, base_label, base_amount, services, '
        'materials, rush_type, rush_value, shipping, created_at, '
        "updated_at) VALUES ('request', 'USD', 'Bust', 25, '[]', "
        "'[]', 'flat', 0, 0, '2026-12-03T00:00:00.000', "
        "'2026-12-03T00:00:00.000')",
      );
      final List<Map<String, Object?>> rows = await executor.runSelect(
        'SELECT COUNT(*) AS n FROM studio_templates_table',
        [],
      );
      expect(rows.single['n'], 1);
      final List<Map<String, Object?>> quoteRows = await executor.runSelect(
        'SELECT COUNT(*) AS n FROM studio_quotes_table',
        [],
      );
      expect(quoteRows.single['n'], 1);
    });
  });
}
