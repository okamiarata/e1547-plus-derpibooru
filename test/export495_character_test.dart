import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

StudioCharacter _character() => StudioCharacter(
  id: 7,
  name: 'Okami Arata',
  species: 'wolf/coyote/dragon',
  description: 'Un lobo de grandes y nuevas creaciones.',
  stories: 'Historias del personaje.',
  lore: 'Lore completo.',
  wishes: 'Deseos.',
  values: 'Valores.',
  skills: 'Ilustración.',
  genderIdentity: 'non-binary',
  sexuality: 'demisexual',
  pronouns: 'they/them',
  franchise: 'Original',
  nicknames: const ['Lobito'],
  images: [
    CharacterImage.local('main.png'),
    CharacterImage.url('https://example.com/gallery.png'),
  ],
  referenceSheet: CharacterImage.local('sheet.png'),
  tags: const ['okami_arata', 'wolf'],
  tagSource: 'derpibooru.org',
  tagLink: 'https://derpibooru.org/images/1?token=secret',
  appearance: 'Gris claro.',
  personality: 'Empático.',
  creditsLinks: 'https://example.com/credits',
  infoBlocks: [JournalBlock.text('Dato extra del bloque.')],
  isRoleplay: true,
  roleplaySystem: 'D&D 5e',
  roleplaySkills: const [
    RoleplaySkill(name: 'Dibujo', description: 'Dibuja', dice: 'd20'),
  ],
  isNsfw: true,
  nsfwAllowed: 'abrazos',
  linkedItems: const [
    CharacterLinkedItem(
      kind: 'post',
      ref: 'https://example.com/post/2',
      title: 'Post ligado',
    ),
  ],
  bookAttachments: const [
    CharacterBookAttachment(kind: 'epub', file: 'libro.epub', title: 'Libro'),
  ],
);

void main() {
  test('§495 character document carries the complete profile', () {
    final CharacterDocument document = characterDocument(
      _character(),
      relationships: const ['Juno — friend'],
      stories: const ['Story: Una historia — Sinopsis'],
      localImagePaths: const {'main.png': '/data/characters/main.png'},
    );
    expect(document.title, 'Okami Arata');
    expect(document.subtitle, contains('wolf/coyote/dragon'));
    for (final String expected in [
      'Un lobo de grandes y nuevas creaciones.',
      'Historias del personaje.',
      'Lore completo.',
      'non-binary',
      'demisexual',
      'they/them',
      'Lobito',
      'Gris claro.',
      'Empático.',
      'Dato extra del bloque.',
      'D&D 5e',
      'Dibujo (d20)',
      'Juno — friend',
      'Una historia',
      'Post ligado',
      'Libro',
      'abrazos',
      'https://example.com/credits',
    ]) {
      expect(document.body, contains(expected), reason: expected);
    }
    expect(document.tags, ['okami_arata', 'wolf']);
    // Local main image resolved, gallery + reference sheet kept.
    expect(document.imageUrls, contains('/data/characters/main.png'));
    expect(document.imageUrls, contains('https://example.com/gallery.png'));
    expect(document.imageUrls, contains('sheet.png'));
    expect(document.url, contains('derpibooru.org/images/1'));
  });

  test('§495 character document hides NSFW when the switch is off', () {
    final CharacterDocument document = characterDocument(
      _character(),
      includeNsfw: false,
    );
    expect(document.body, isNot(contains('abrazos')));
    expect(document.body, contains('Lore completo.'));
  });

  test('§495 character markdown + epub keep content, drop secrets', () {
    final CharacterDocument document = characterDocument(_character());
    final String md = Share.markdown(
      title: document.title,
      subtitle: document.subtitle,
      body: document.body,
      tags: document.tags,
      imageUrls: document.imageUrls,
      url: document.url,
    );
    expect(md, contains('# Okami Arata'));
    expect(md, contains('Lore completo.'));
    expect(md, contains('#okami_arata'));
    expect(md, isNot(contains('secret')));

    final List<int> epub = Share.epubBytes(
      title: document.title,
      subtitle: document.subtitle,
      body: document.body,
      tags: document.tags,
      imageUrls: document.imageUrls,
      url: document.url,
    );
    final Archive archive = ZipDecoder().decodeBytes(epub);
    final String chapter = utf8.decode(
      archive.findFile('OEBPS/chapter.xhtml')!.content as List<int>,
    );
    expect(chapter, contains('Okami Arata'));
    expect(chapter, contains('Lore completo.'));
    expect(chapter, isNot(contains('secret')));
  });

  test('§495 contact document carries methods, pages, tags, avatar', () {
    final Contact contact = Contact(
      id: 3,
      name: 'Artista Ejemplo',
      category: ContactCategory.artist,
      methods: const [
        ContactMethodEntry(
          type: ContactMethod.social,
          network: 'Telegram',
          value: '@ejemplo',
        ),
        ContactMethodEntry(
          type: ContactMethod.email,
          value: 'hola@example.com',
        ),
      ],
      image: CharacterImage.local('avatar.png'),
      artistPages: const [
        'https://www.furaffinity.net/user/ejemplo?token=secret',
      ],
      artistTag: 'ejemplo',
      artistTagSource: 'derpibooru',
      characterTags: const [
        ContactCharacterTag(tag: 'ejemplo_oc', source: 'e621'),
      ],
    );
    final ContactDocument document = contactDocument(
      contact,
      avatarPath: '/data/contacts/avatar.png',
      characters: const ['OC Ejemplo — OC'],
      artistRequests: const ['Pending — Un dibujo'],
      notes: const ['### Nota sobre el contacto\n\nDescripción guardada.'],
    );
    expect(document.title, 'Artista Ejemplo');
    expect(document.subtitle, 'Artist');
    for (final String expected in [
      'Telegram • @ejemplo',
      'https://t.me/ejemplo',
      'hola@example.com',
      'https://www.furaffinity.net/user/ejemplo',
      '@ejemplo (derpibooru)',
      'ejemplo_oc (e621)',
      'OC Ejemplo',
      'Pending — Un dibujo',
      'Descripción guardada.',
    ]) {
      expect(document.body, contains(expected), reason: expected);
    }
    expect(document.imageUrls, ['/data/contacts/avatar.png']);
    expect(document.tags, containsAll(['ejemplo', 'ejemplo_oc']));
    expect(document.url, 'https://www.furaffinity.net/user/ejemplo');
    expect(document.body, isNot(contains('secret')));
  });

  test('§495 reference documents: image, local file and post link', () {
    final ReferenceDocument image = referenceDocument(
      StudioReference(
        id: 1,
        title: 'Pose de referencia',
        kind: StudioReferenceKind.url,
        path: 'https://example.com/pose.png',
        note: 'Pose dinámica para practicar.',
        categoryType: StudioReferenceCategory.tag,
        categoryValue: 'pose',
        medium: StudioMedium.digital,
      ),
    );
    expect(image.body, contains('Pose dinámica'));
    expect(image.body, contains('#pose'));
    expect(image.imageUrls, ['https://example.com/pose.png']);
    expect(image.tags, ['pose']);
    expect(image.filePath, isNull);

    final ReferenceDocument local = referenceDocument(
      StudioReference(
        id: 2,
        title: 'Archivo local',
        kind: StudioReferenceKind.file,
        path: 'ref.png',
        workId: 9,
      ),
      workTitle: 'Comisión ejemplo',
      localFilePath: '/data/studio_references/ref.png',
      thumbnailFilePath: '/data/studio_references/thumb.png',
    );
    expect(local.body, contains('Comisión ejemplo'));
    expect(local.body, contains('Local file: ref.png'));
    expect(local.imageUrls, contains('/data/studio_references/ref.png'));
    expect(local.imageUrls, contains('/data/studio_references/thumb.png'));
    expect(local.filePath, '/data/studio_references/ref.png');
    expect(local.url, isNull);

    // A post link is the original link, never a gallery image.
    final ReferenceDocument link = referenceDocument(
      StudioReference(
        id: 3,
        title: 'Post guardado',
        path: 'https://derpibooru.org/images/42',
        note: 'Me gusta la paleta.',
      ),
    );
    expect(link.url, 'https://derpibooru.org/images/42');
    expect(link.imageUrls, isEmpty);
    expect(link.body, contains('Me gusta la paleta.'));
  });

  test('§495 references collection carries every reference complete', () {
    final ReferenceDocument collection = referencesCollectionDocument([
      referenceDocument(
        StudioReference(
          id: 1,
          title: 'Pose',
          kind: StudioReferenceKind.url,
          path: 'https://example.com/pose.png',
          note: 'Nota de la pose.',
          categoryType: StudioReferenceCategory.tag,
          categoryValue: 'pose',
        ),
      ),
      referenceDocument(
        StudioReference(
          id: 2,
          title: 'Archivo',
          kind: StudioReferenceKind.file,
          path: 'ref.png',
        ),
        localFilePath: '/data/studio_references/ref.png',
      ),
      referenceDocument(
        StudioReference(
          id: 3,
          title: 'Post',
          path: 'https://derpibooru.org/images/42',
        ),
      ),
    ]);
    expect(collection.title, 'References');
    expect(collection.subtitle, '3 references');
    for (final String expected in [
      '## Pose',
      'Nota de la pose.',
      '![Pose](https://example.com/pose.png)',
      '## Archivo',
      'File: /data/studio_references/ref.png',
      '## Post',
      'Original: https://derpibooru.org/images/42',
    ]) {
      expect(collection.body, contains(expected), reason: expected);
    }
    expect(
      collection.imageUrls,
      containsAll([
        'https://example.com/pose.png',
        '/data/studio_references/ref.png',
      ]),
    );
    expect(collection.tags, ['pose']);
  });

  test('§511 character export toda la información vinculada', () {
    final CharacterDocument document = characterDocument(
      StudioCharacter(name: 'Solo Nombre'),
      owners: const ['Okami — Owner'],
      notes: const ['### Nota\n\nDato de la nota.'],
      works: const ['Request: Dibujo — pending'],
      requests: const ['pending — Quiero un dibujo'],
      references: const ['Ref — Link — https://example.com/ref'],
      extraImages: const ['https://example.com/extra.png'],
    );
    // Never empty even for a bare character.
    expect(document.body, contains('Name: Solo Nombre'));
    expect(document.body, contains('Owner / contacts'));
    expect(document.body, contains('Dato de la nota.'));
    expect(document.body, contains('Works / commissions'));
    expect(document.body, contains('Artist requests'));
    expect(document.body, contains('References'));
    expect(document.imageUrls, contains('https://example.com/extra.png'));
  });
}
