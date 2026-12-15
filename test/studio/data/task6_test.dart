import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late AppDatabase db;
  late Task6Repository repo;
  late UsefulPagesRepository pages;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = Task6Repository(database: db);
    pages = UsefulPagesRepository(database: db);
  });
  tearDown(() => db.close());

  test('§175 schema v39: useful tags + own category persist, search', () async {
    expect(db.schemaVersion, 54); // §372 Useful structure
    final int id = await pages.insert(
      UsefulPage(
        title: 'WikiFur',
        url: 'https://en.wikifur.com',
        category: UsefulPageCategory.furry,
        tags: const ['wiki', 'reference'],
        customCategory: 'Research',
      ),
    );
    var page = (await pages.all()).single;
    expect(page.id, id);
    expect(page.tags, ['wiki', 'reference']);
    expect(page.effectiveCategory, 'Research');
    expect(page.matches('wiki research'), isTrue);
    expect(page.matches('brony'), isFalse);
    await pages.update(page.copyWith(tags: const ['lore'], customCategory: ''));
    page = (await pages.all()).single;
    expect(page.tags, ['lore']);
    expect(page.effectiveCategory, 'Furry');
  });

  test('§175 useful import: JSON + text lines, dedupe by URL', () async {
    await pages.insert(
      UsefulPage(title: 'Old', url: 'https://example.com/old'),
    );
    final parsed = parseUsefulPagesImport('''
[
  {"title": "Krita", "url": "krita.org", "category": "Drawing",
   "tags": ["app", "free"], "description": "Painting"},
  {"title": "Dup", "url": "https://example.com/old"},
  {"title": "No URL"}
]
''');
    expect(parsed.pages.length, 2);
    expect(parsed.skipped, 1);
    expect(parsed.pages.first.url, 'https://krita.org');
    expect(parsed.pages.first.customCategory, 'Drawing');
    var result = await repo.importUsefulPages(parsed.pages);
    expect(result.added, 1);
    expect(result.updated, 1); // §372: known URL updates in place

    final text = parseUsefulPagesImport('''
WikiFur | https://en.wikifur.com | Furry | wiki, reference | The furry wiki
[Derpibooru](https://derpibooru.org)
https://e621.net
not a link at all
''');
    expect(text.pages.length, 3);
    expect(text.skipped, 1);
    expect(text.pages[0].category, UsefulPageCategory.furry);
    expect(text.pages[0].tags, ['wiki', 'reference']);
    expect(text.pages[1].title, 'Derpibooru');
    expect(text.pages[2].title, 'e621.net');
    result = await repo.importUsefulPages(text.pages);
    expect(result.added, 3);
    // Re-importing the same list adds nothing.
    result = await repo.importUsefulPages(text.pages);
    expect(result.added, 0);
    expect(result.updated, 3);
    expect((await pages.all()).length, 5);
  });

  test('§175 resources: kinds/fields, search, import dedupe', () async {
    final int id = await repo.saveResource(
      const StudioResource(
        kind: ResourceKind.app,
        title: 'Krita',
        url: 'https://krita.org',
        category: 'Drawing',
        tags: ['painting'],
        platform: 'Android',
        version: '5.2',
        author: 'KDE',
        license: 'GPL',
        price: 'Free',
      ),
    );
    await repo.saveResource(
      const StudioResource(kind: ResourceKind.mod, title: 'Local mod'),
    );
    var all = await repo.allResources();
    expect(all.length, 2);
    final StudioResource krita = all.firstWhere((r) => r.id == id);
    expect(krita.kind, ResourceKind.app);
    expect(krita.platform, 'Android');
    expect(krita.matches('painting kde'), isTrue);
    expect(krita.matches('game'), isFalse);

    final parsed = parseResourcesImport(
      '{"resources": [{"name": "Some Game", "type": "game", '
      '"url": "example.com/game", "tags": "rpg, furry"}, '
      '{"title": "Krita", "url": "https://krita.org"}]}',
    );
    expect(parsed.resources.length, 2);
    expect(parsed.resources.first.kind, ResourceKind.game);
    expect(parsed.resources.first.tags, ['rpg', 'furry']);
    final result = await repo.importResources(parsed.resources);
    expect(result.added, 1);
    expect(result.updated, 1);

    await repo.saveResource(krita.copyWith(version: '5.3'));
    all = await repo.allResources();
    expect(all.firstWhere((r) => r.id == id).version, '5.3');
    await repo.deleteResource(id);
    expect((await repo.allResources()).length, 2);
  });

  test('§175 attachments: per-owner rows, relink, remove row only', () async {
    final int a = await repo.addAttachment(
      const StudioAttachment(
        ownerKind: AttachmentOwner.character,
        ownerId: '7',
        name: 'ref.pdf',
        path: '/tmp/ref.pdf',
        originalPath: '/tmp/ref.pdf',
      ),
    );
    await repo.addAttachment(
      const StudioAttachment(
        ownerKind: AttachmentOwner.story,
        ownerId: '7',
        name: 'notes.txt',
        path: '/tmp/notes.txt',
      ),
    );
    expect(
      (await repo.attachmentsFor(AttachmentOwner.character, '7')).single.id,
      a,
    );
    expect((await repo.attachmentsFor(AttachmentOwner.journal, '7')), isEmpty);
    final StudioAttachment row = (await repo.attachmentsFor(
      AttachmentOwner.character,
      '7',
    )).single;
    await repo.relinkAttachment(
      row,
      name: 'ref2.pdf',
      path: '/elsewhere/ref2.pdf',
      originalPath: '/elsewhere/ref2.pdf',
      mode: AttachmentMode.linked,
      sizeBytes: 42,
    );
    final StudioAttachment relinked = (await repo.attachmentsFor(
      AttachmentOwner.character,
      '7',
    )).single;
    expect(relinked.path, '/elsewhere/ref2.pdf');
    expect(relinked.sizeBytes, 42);
    await repo.removeAttachment(a);
    expect(await repo.attachmentsFor(AttachmentOwner.character, '7'), isEmpty);
  });

  test('§175 attach rules: copy unique, never delete the original', () async {
    expect(AttachmentFiles.modeFor(isAndroid: true), AttachmentMode.copied);
    expect(AttachmentFiles.modeFor(isAndroid: false), AttachmentMode.linked);
    final Directory tmp = await Directory.systemTemp.createTemp('task6');
    addTearDown(() => tmp.delete(recursive: true));
    final Directory dir = Directory(p.join(tmp.path, 'studio_attachments'));
    final File original = File(p.join(tmp.path, 'doc.txt'));
    await original.writeAsString('hello');

    final File copy1 = await AttachmentFiles.copyInto(dir, original, 'doc.txt');
    final File copy2 = await AttachmentFiles.copyInto(dir, original, 'doc.txt');
    expect(p.basename(copy1.path), 'doc.txt');
    expect(p.basename(copy2.path), 'doc (2).txt');
    expect(await copy1.readAsString(), 'hello');

    StudioAttachment att(String path, AttachmentMode mode) => StudioAttachment(
      ownerKind: AttachmentOwner.resource,
      ownerId: '1',
      name: 'doc.txt',
      path: path,
      originalPath: original.path,
      mode: mode,
    );
    // Linked original: never deleted.
    expect(
      await AttachmentFiles.deleteOwnCopy(
        att(original.path, AttachmentMode.linked),
        dir,
      ),
      isFalse,
    );
    expect(await original.exists(), isTrue);
    // Copied row pointing outside the folder: never deleted.
    expect(
      await AttachmentFiles.deleteOwnCopy(
        att(original.path, AttachmentMode.copied),
        dir,
      ),
      isFalse,
    );
    expect(await original.exists(), isTrue);
    // The app's own copy: deleted, original survives.
    expect(
      await AttachmentFiles.deleteOwnCopy(
        att(copy1.path, AttachmentMode.copied),
        dir,
      ),
      isTrue,
    );
    expect(await copy1.exists(), isFalse);
    expect(await original.exists(), isTrue);
  });
}
