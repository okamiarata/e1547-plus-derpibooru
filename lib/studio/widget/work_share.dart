import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// §495: Share/Export for Works/Projects/Requests and for
/// manual Creator elements — the surfaces that had no share
/// of their own (a resolved/source post already shares
/// through `post_share`, §491, so nothing here duplicates
/// that menu). Every format travels through
/// [Share.chooseDocument] with the complete element: title,
/// description, kind/status, tags, images, the local file
/// as-is when there is exactly one, and every published
/// link (sanitized, never a session/token).

/// The complete document of one work or Creator element,
/// ready for [Share.chooseDocument]. Pure data so tests can
/// assert completeness without a platform share sheet.
class WorkDocument {
  const WorkDocument({
    required this.title,
    required this.subtitle,
    required this.body,
    required this.tags,
    required this.imageUrls,
    this.url,
    this.filePath,
  });

  final String title;
  final String? subtitle;
  final String body;
  final List<String> tags;

  /// Remote image URLs and local image file paths, deduped.
  final List<String> imageUrls;

  /// The primary original/published link, if any.
  final String? url;

  /// The element's own local file (manual element), or the
  /// work's single local reference file. Null when there is
  /// none — or several, which no single "file as-is" could
  /// honestly carry; those are listed/embedded instead.
  final String? filePath;
}

String _date(DateTime? date) {
  if (date == null || date.millisecondsSinceEpoch == 0) return '';
  final DateTime local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}

bool _isImagePath(String path) {
  final String clean = (Uri.tryParse(path)?.path ?? path).toLowerCase();
  return const [
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
    '.bmp',
    '.avif',
  ].any(clean.endsWith);
}

String _cleanUrl(String url) =>
    url.trim().startsWith('http') ? Share.sanitizeUrl(url.trim()) : url.trim();

List<String> _dedup(Iterable<String> values) {
  final List<String> result = [];
  for (final String value in values) {
    final String clean = value.trim();
    if (clean.isNotEmpty && !result.contains(clean)) result.add(clean);
  }
  return result;
}

String _materialLine(WorkMaterial material) =>
    '- ${material.label} — '
    '${formatCurrencyAmount(material.price, material.currency.code)}'
    '${material.includePrice ? ' (included in the price)' : ' (not charged)'}';

String _referenceLines(
  StudioReference reference,
  Map<int, String> referenceFiles,
) {
  final String title = reference.title.trim().isEmpty
      ? reference.kind.label
      : reference.title.trim();
  final String medium = reference.medium == null
      ? ''
      : ' · ${reference.medium!.label}';
  return [
    '- $title (${reference.kind.label}$medium)',
    if (reference.kind != StudioReferenceKind.file &&
        reference.path.trim().isNotEmpty)
      '  ${_cleanUrl(reference.path)}',
    if (reference.id != null && referenceFiles[reference.id] != null)
      '  File: ${referenceFiles[reference.id]}',
    if (reference.note.trim().isNotEmpty) '  ${reference.note.trim()}',
  ].join('\n');
}

String _publishedLine(StudioWorkLink link) {
  final String title = link.title.trim().isEmpty
      ? link.kind.label
      : link.title.trim();
  final String host = link.host.isEmpty ? '' : ' · ${link.host}';
  return '- $title (${link.kind.label}$host): ${_cleanUrl(link.url)}';
}

String _publishedLines(List<StudioWorkLink> links, List<String> published) => [
  for (final StudioWorkLink link in links)
    if (link.url.trim().isNotEmpty) _publishedLine(link),
  for (final String url in published)
    if (!links.any((link) => _cleanUrl(link.url) == url)) '- $url',
].join('\n');

String _noteSection(StudioNote note) => [
  '### ${note.title.trim().isEmpty ? 'Untitled' : note.title.trim()}',
  if (note.subtitle != null && note.subtitle!.trim().isNotEmpty)
    '> ${note.subtitle!.trim()}',
  if (note.exportBody.trim().isNotEmpty) note.exportBody.trim(),
  if (note.tags.isNotEmpty) note.tags.map((tag) => '#$tag').join(' '),
].join('\n\n');

String _characterLine(DepictedCharacter character) {
  final String franchise = character.franchise.trim().isEmpty
      ? ''
      : ' (${character.franchise.trim()})';
  return '- ${character.name}$franchise · ${character.kind.label}';
}

/// §495: the complete document of one [StudioWork] (request,
/// trade, personal work or project) with its linked
/// references, published-work links and notes.
///
/// [referenceFiles] maps a reference id to its resolved local
/// file path (the caller resolves them through the
/// repository; this builder stays pure/testable).
WorkDocument workDocument(
  StudioWork work, {
  List<StudioReference> references = const [],
  List<StudioWorkLink> links = const [],
  List<StudioNote> notes = const [],
  Map<int, String> referenceFiles = const {},
  String? characterName,

  /// §531: pre-resolved complete notes section
  /// ([notesExportSection]); when given it replaces the
  /// plain sync note text and the raw note images (already
  /// inline, resolved, in the section).
  String? notesSection,
}) {
  final List<String> published = _dedup([
    for (final StudioWorkLink link in links) _cleanUrl(link.url),
    for (final String url in work.publishedUrls) _cleanUrl(url),
  ]);
  final List<String> localFiles = _dedup([
    for (final StudioReference reference in references)
      if (reference.id != null && referenceFiles[reference.id] != null)
        referenceFiles[reference.id]!,
  ]);
  final List<String> images = _dedup([
    for (final StudioReference reference in references) ...[
      if (reference.kind == StudioReferenceKind.url &&
          _isImagePath(reference.path))
        _cleanUrl(reference.path),
      if (reference.id != null &&
          referenceFiles[reference.id] != null &&
          _isImagePath(referenceFiles[reference.id]!))
        referenceFiles[reference.id]!,
    ],
    if (notesSection == null)
      for (final StudioNote note in notes) ...note.exportImages,
  ]);
  final String character = [
    if (characterName != null && characterName.trim().isNotEmpty)
      characterName.trim(),
    if (work.sourceCharacter != null)
      '${work.sourceCharacter!.tag} (${work.sourceCharacter!.host.label})',
  ].join(' · ');
  final List<String> details = [
    '- Kind: ${work.kind.label}',
    '- Status: ${work.status.label}',
    '- Urgency: ${work.urgency.label}',
    if (work.requester.trim().isNotEmpty)
      '- Requested by: ${work.requester.trim()}',
    if (work.requestType.trim().isNotEmpty)
      '- Type: ${work.requestType.trim()}',
    if (work.medium != null) '- Medium: ${work.medium!.label}',
    if (work.technique.trim().isNotEmpty)
      '- Technique: ${work.technique.trim()}',
    if (work.displaySoftware.isNotEmpty) '- Software: ${work.displaySoftware}',
    if (character.isNotEmpty) '- Character: $character',
    if (work.platform.isNotEmpty)
      '- Platform: ${commissionPlatformLabel(work.platform)}',
    if (work.externalUrl.trim().isNotEmpty)
      '- Platform link: ${_cleanUrl(work.externalUrl)}',
    if (_date(work.dueDate).isNotEmpty) '- Due: ${_date(work.dueDate)}',
    if (work.price != null)
      '- Price: ${formatCurrencyAmount(work.price!, work.currency?.code)}',
    if (work.budget != null)
      '- Budget: ${formatCurrencyAmount(work.budget!, work.currency?.code)}',
    if (_date(work.createdAt).isNotEmpty) '- Created: ${_date(work.createdAt)}',
    if (_date(work.updatedAt).isNotEmpty) '- Updated: ${_date(work.updatedAt)}',
  ];
  final String body = [
    if (work.description.trim().isNotEmpty) work.description.trim(),
    '## Details\n${details.join('\n')}',
    if (work.materials.isNotEmpty)
      '## Materials\n${work.materials.map(_materialLine).join('\n')}',
    if (references.isNotEmpty)
      '## References\n${references.map((r) => _referenceLines(r, referenceFiles)).join('\n')}',
    if (published.isNotEmpty)
      '## Published at\n${_publishedLines(links, published)}',
    if (notesSection != null && notesSection.trim().isNotEmpty)
      notesSection.trim()
    else if (notes.isNotEmpty)
      '## Notes\n${notes.map(_noteSection).join('\n\n')}',
  ].join('\n\n');
  return WorkDocument(
    title: work.title.trim().isEmpty ? 'Untitled work' : work.title.trim(),
    subtitle: [
      work.kind.label,
      work.status.label,
      if (work.requester.trim().isNotEmpty) 'for ${work.requester.trim()}',
    ].join(' · '),
    body: body,
    tags: _dedup(work.tags),
    imageUrls: images,
    url:
        published.firstOrNull ??
        (work.externalUrl.trim().isEmpty ? null : _cleanUrl(work.externalUrl)),
    filePath: localFiles.length == 1 ? localFiles.single : null,
  );
}

/// §495: the complete document of one manual Creator element
/// ([ManualPublishedWork]) — what the post document of its
/// Creator detail cannot carry: kind, content type, medium,
/// NSFW, requester, depicted characters and every published
/// link, plus its own local file as-is.
WorkDocument manualWorkDocument(
  ManualPublishedWork entry, {
  List<DepictedCharacter> characters = const [],
  String? requesterName,
  String? localFilePath,
  String? coverPath,
  String? localText,

  /// §531: complete added-notes section, when the element
  /// has notes in its Creator detail.
  String? notesSection,
}) {
  final List<String> published = _dedup([
    if (entry.url.trim().isNotEmpty) _cleanUrl(entry.url),
    for (final String link in entry.publicationLinks) _cleanUrl(link),
  ]);
  final String requester = (requesterName ?? entry.requesterName ?? '').trim();
  final String source = entry.postId == null
      ? entry.host.trim()
      : '${entry.host.trim()} · post #${entry.postId}';
  final List<String> details = [
    '- Kind: ${entry.kind.label}',
    '- Status: Published',
    '- Content type: ${entry.contentType}',
    if (entry.medium != null) '- Medium: ${entry.medium!.label}',
    '- NSFW: ${entry.nsfw ? 'yes' : 'no'}',
    if (requester.isNotEmpty) '- Requested by: $requester',
    if (_date(entry.uploadDate).isNotEmpty)
      '- Uploaded: ${_date(entry.uploadDate)}',
    if (source.isNotEmpty) '- Source: $source',
    if (localFilePath != null && localFilePath.isNotEmpty)
      '- Local file: $localFilePath',
  ];
  final String body = [
    if (entry.description.trim().isNotEmpty) entry.description.trim(),
    if (localText != null && localText.trim().isNotEmpty) localText.trim(),
    '## Details\n${details.join('\n')}',
    if (characters.isNotEmpty)
      '## Depicted characters\n${characters.map(_characterLine).join('\n')}',
    if (published.isNotEmpty)
      '## Published at\n${published.map((url) => '- $url').join('\n')}',
    if (notesSection != null && notesSection.trim().isNotEmpty)
      notesSection.trim(),
  ].join('\n\n');
  final List<String> images = _dedup([
    if (coverPath != null && coverPath.isNotEmpty) coverPath,
    if (entry.cover?.kind == 'url') _cleanUrl(entry.cover!.value),
    if (entry.thumbnailUrl != null &&
        entry.thumbnailUrl!.isNotEmpty &&
        _isImagePath(entry.thumbnailUrl!))
      _cleanUrl(entry.thumbnailUrl!),
    if (entry.url.isNotEmpty && _isImagePath(entry.url)) _cleanUrl(entry.url),
    if (entry.contentType == 'image' &&
        localFilePath != null &&
        localFilePath.isNotEmpty)
      localFilePath,
  ]);
  return WorkDocument(
    title: entry.title.trim().isEmpty ? 'Untitled' : entry.title.trim(),
    subtitle: [
      entry.kind.label,
      entry.contentType,
      if (entry.medium != null) entry.medium!.label,
      if (entry.nsfw) 'NSFW',
    ].join(' · '),
    body: body,
    tags: _dedup(entry.tags),
    imageUrls: images,
    url: published.firstOrNull,
    filePath: (localFilePath == null || localFilePath.isEmpty)
        ? null
        : localFilePath,
  );
}

Future<void> _choose(
  BuildContext context,
  WorkDocument document, {
  required bool export,
}) => Share.chooseDocument(
  context,
  export: export,
  title: document.title,
  subtitle: document.subtitle,
  body: document.body,
  tags: document.tags,
  imageUrls: document.imageUrls,
  url: document.url,
  filePath: document.filePath,
);

/// §495: Share/Export one work with everything linked to it
/// (references + their local files, published links, notes,
/// gallery character) loaded fresh from [repository].
Future<void> shareOrExportWork(
  BuildContext context,
  StudioWork work, {
  required StudioRepository repository,
  required bool export,
}) async {
  final int? id = work.id;
  List<StudioReference> references = const [];
  List<StudioWorkLink> links = const [];
  List<StudioNote> notes = const [];
  final Map<int, String> referenceFiles = {};
  String? characterName;
  if (id != null) {
    references = await repository.allReferences(workId: id);
    links = await repository.allWorkLinks(id);
    notes = await repository.allNotes(workId: id);
    for (final StudioReference reference in references) {
      if (reference.id == null) continue;
      final String? fileName = reference.isManualFile
          ? reference.path
          : reference.thumbnailPath;
      if (fileName == null || fileName.isEmpty) continue;
      final File? file = await repository.localReferenceFile(fileName);
      if (file != null) referenceFiles[reference.id!] = file.path;
    }
  }
  if (work.characterId != null) {
    try {
      final StudioCharacter? character = await CharacterRepository(
        database: repository.database,
      ).get(work.characterId!);
      characterName = character?.name;
    } on Object {
      characterName = null;
    }
  }
  // §531: linked notes complete (resolved blocks/images),
  // not only their plain text.
  final String? notesSection = notes.isEmpty
      ? null
      : await notesExportSection(context, notes);
  if (!context.mounted) return;
  await _choose(
    context,
    workDocument(
      work,
      references: references,
      links: links,
      notes: notes,
      referenceFiles: referenceFiles,
      characterName: characterName,
      notesSection: notesSection,
    ),
    export: export,
  );
}

/// §495: Share/Export one manual Creator element complete:
/// its local file as-is, cover, depicted characters and the
/// requester (contact name resolved when only the id is
/// stored), plus a writing file's text when it is plain text.
Future<void> shareOrExportManualWork(
  BuildContext context,
  ManualPublishedWork entry, {
  required StudioRepository repository,
  required bool export,
  String? requesterName,
}) async {
  String? localFilePath;
  String? localText;
  if (entry.localFile != null && entry.localFile!.isNotEmpty) {
    final File? file = await repository.localManualFile(entry.localFile!);
    localFilePath = file?.path;
    if (file != null &&
        entry.contentType == 'writing' &&
        (file.path.toLowerCase().endsWith('.txt') ||
            file.path.toLowerCase().endsWith('.md'))) {
      try {
        localText = await file.readAsString();
      } on Object {
        localText = null;
      }
    }
  }
  String? coverPath;
  if (entry.cover != null && entry.cover!.kind != 'url') {
    final File? cover = await repository.localBlockImageFile(
      entry.cover!.value,
    );
    coverPath = cover?.path;
  }
  List<DepictedCharacter> characters = const [];
  if (entry.id != null) {
    try {
      characters = await repository.depictedCharactersForManual(entry.id!);
    } on Object {
      characters = const [];
    }
  }
  String? requester = requesterName ?? entry.requesterName;
  if ((requester == null || requester.trim().isEmpty) &&
      entry.requesterContactId != null) {
    try {
      final Contact? contact = await ContactRepository(
        database: repository.database,
      ).get(entry.requesterContactId!);
      requester = contact?.name;
    } on Object {
      requester = null;
    }
  }
  // §531: notes added in the Creator detail travel
  // complete with the exported post/element.
  final String? notesSection = await creatorNotesExportSection(
    context,
    repository: repository,
    itemKey: creatorManualItemKey(entry),
    manualId: entry.id,
  );
  if (!context.mounted) return;
  await _choose(
    context,
    manualWorkDocument(
      entry,
      characters: characters,
      requesterName: requester,
      localFilePath: localFilePath,
      coverPath: coverPath,
      localText: localText,
      notesSection: notesSection,
    ),
    export: export,
  );
}

/// §495: the Share/Export menu of one work tile (Requests,
/// Projects, Unfinished, Finished lists). The detail page
/// carries the same two actions as app-bar buttons.
class WorkShareMenuButton extends StatelessWidget {
  const WorkShareMenuButton({
    super.key,
    required this.work,
    required this.repository,
  });

  final StudioWork work;
  final StudioRepository repository;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.share_outlined),
      tooltip: '${context.tr('Share')} / ${context.tr('Export')}',
      onSelected: (choice) => shareOrExportWork(
        context,
        work,
        repository: repository,
        export: choice == 'export',
      ),
      itemBuilder: (context) => [
        Share.popupMenuItem(context: context),
        Share.exportPopupMenuItem(context: context),
      ],
    );
  }
}
