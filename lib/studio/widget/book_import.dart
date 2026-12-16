import 'dart:io';
import 'dart:typed_data';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;

/// EPUB/PDF import UI for Stories and Characters (Okami,
/// 2026-12-07). EPUB imports its content; PDF is only
/// attached and opens in the in-app PDF viewer (§298). Picker errors
/// are always visible (never a silent no-op), and the picker
/// uses a custom extension filter with a bytes fallback —
/// never FileType.image on Okami's phone.

class PickedBook {
  const PickedBook({
    required this.name,
    required this.bytes,
    required this.isPdf,
  });

  final String name;
  final Uint8List bytes;
  final bool isPdf;
}

void _showBookError(BuildContext context, Object error) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(
    context,
  ).showSnackBar(SnackBar(content: Text(error.toString())));
}

/// Picks one EPUB/PDF file. Null when cancelled; errors are
/// shown to the user.
Future<PickedBook?> pickBookFile(BuildContext context) async {
  final FilePickerResult? result;
  try {
    result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import EPUB or PDF',
      type: FileType.custom,
      allowedExtensions: const ['epub', 'pdf'],
      withData: true,
    );
  } on Object catch (error) {
    if (context.mounted) {
      _showBookError(context, 'Could not pick a file: $error');
    }
    return null;
  }
  final PlatformFile? picked = result?.files.firstOrNull;
  if (picked == null) return null;
  Uint8List? bytes = picked.bytes;
  if (bytes == null && picked.path != null) {
    try {
      bytes = await File(picked.path!).readAsBytes();
    } on Object catch (error) {
      if (context.mounted) {
        _showBookError(context, 'Could not read that file: $error');
      }
      return null;
    }
  }
  if (bytes == null || bytes.isEmpty) {
    if (context.mounted) {
      _showBookError(
        context,
        'That file could not be read. Try another file or another app.',
      );
    }
    return null;
  }
  final String ext = p.extension(picked.name).toLowerCase();
  if (ext != '.epub' && ext != '.pdf') {
    if (context.mounted) {
      _showBookError(context, 'Only EPUB and PDF files can be imported here.');
    }
    return null;
  }
  return PickedBook(name: picked.name, bytes: bytes, isPdf: ext == '.pdf');
}

String _titleFromFileName(String name) {
  final String base = p.basenameWithoutExtension(name).trim();
  return base.isEmpty ? 'Untitled' : base.replaceAll('_', ' ');
}

/// Imports a picked EPUB/PDF into Stories and returns the
/// story id (null when cancelled/failed, error already shown).
Future<int?> importBookToStories(BuildContext context) async {
  final PickedBook? picked = await pickBookFile(context);
  if (picked == null || !context.mounted) return null;
  final CharacterRepository repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  try {
    final EpubBook? book = picked.isPdf
        ? null
        : parseEpub(
            picked.bytes,
            fallbackTitle: _titleFromFileName(picked.name),
          );
    final bool? nsfw = await askNsfwImport(
      context,
      suggested: nsfwSuggested(tags: book?.tags ?? const []),
      title: context.tr('Import book'),
    );
    if (nsfw == null || !context.mounted) return null;
    final String stored = await storeBookFile(picked.bytes, picked.name);
    if (picked.isPdf) {
      final FanficImportResult result = await importFanfic(
        repository,
        pdfFanficStory(
          title: _titleFromFileName(picked.name),
          storedName: stored,
        ).copyWith(nsfw: nsfw),
      );
      return result.storyId;
    }
    final FanficImportResult result = await importFanfic(
      repository,
      epubFanficStory(book!, storedName: stored).copyWith(nsfw: nsfw),
    );
    if (book.coverBytes != null && context.mounted) {
      final StudioRepository studio = StudioRepository(
        database: context.read<AppStorage>().sqlite,
      );
      final String coverName = await studio.storeLocalNotesFileBytes(
        book.coverBytes!,
        book.coverName ?? 'cover.jpg',
      );
      final CharacterStory? story = await repository.getStory(result.storyId);
      if (story != null) {
        await repository.updateStory(
          story.copyWith(cover: NoteImage.file(coverName)),
        );
      }
    }
    return result.storyId;
  } on Object catch (error) {
    if (context.mounted) _showBookError(context, error);
    return null;
  }
}

/// Imports a picked EPUB/PDF into Characters: creates a
/// character of [type] carrying the book as an attachment.
/// EPUB content also fills description/lore/tags and the
/// cover becomes the character image; PDF stays attachment
/// only. Returns the new character id.
Future<int?> importBookToCharacters(
  BuildContext context, {
  CharacterType type = CharacterType.oc,
}) async {
  final PickedBook? picked = await pickBookFile(context);
  if (picked == null || !context.mounted) return null;
  final CharacterRepository repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  try {
    final EpubBook? parsed = picked.isPdf
        ? null
        : parseEpub(
            picked.bytes,
            fallbackTitle: _titleFromFileName(picked.name),
          );
    final bool? nsfw = await askNsfwImport(
      context,
      suggested: nsfwSuggested(tags: parsed?.tags ?? const []),
      title: context.tr('Import book'),
    );
    if (nsfw == null || !context.mounted) return null;
    final String stored = await storeBookFile(picked.bytes, picked.name);
    if (picked.isPdf) {
      final String title = _titleFromFileName(picked.name);
      final int id = await repository.insert(
        StudioCharacter(
          name: title,
          type: type,
          isNsfw: nsfw,
          description: 'PDF attached — opens in the in-app PDF viewer.',
          tags: const [pdfSource],
          bookAttachments: [
            CharacterBookAttachment(
              kind: pdfSource,
              file: stored,
              title: title,
            ),
          ],
        ),
      );
      if (context.mounted) {
        await _recordBookDownload(
          context,
          category: DownloadCategory.characters,
          title: title,
          kind: pdfSource,
          stored: stored,
          localId: id,
          nsfw: nsfw,
        );
      }
      return id;
    }
    final EpubBook book = parsed!;
    final List<CharacterImage> images = [];
    if (book.coverBytes != null) {
      final String coverName = await repository.storeLocalImageBytes(
        book.coverBytes!,
        book.coverName ?? 'cover.jpg',
      );
      images.add(CharacterImage.local(coverName));
    }
    final String lore = [
      for (final FanficChapterMeta chapter in book.chapters)
        [
          chapter.title,
          for (final JournalBlock block in chapter.blocks)
            if (block.text.trim().isNotEmpty) block.text.trim(),
        ].join('\n\n'),
    ].join('\n\n---\n\n');
    final int id = await repository.insert(
      StudioCharacter(
        name: book.title,
        type: type,
        isNsfw: nsfw,
        description: book.synopsis,
        lore: lore,
        images: images,
        tags: book.tags.isEmpty ? const [epubSource] : book.tags,
        bookAttachments: [
          CharacterBookAttachment(
            kind: epubSource,
            file: stored,
            title: book.title,
          ),
        ],
      ),
    );
    if (context.mounted) {
      await _recordBookDownload(
        context,
        category: DownloadCategory.characters,
        title: book.title,
        kind: epubSource,
        stored: stored,
        localId: id,
        nsfw: nsfw,
        author: book.author,
        tags: book.tags,
      );
    }
    return id;
  } on Object catch (error) {
    if (context.mounted) _showBookError(context, error);
    return null;
  }
}

/// Task 10: an EPUB/PDF imported into Characters/Lore fills
/// Downloads too (Stories books go through `importFanfic`).
/// The book file stays shared with the character/lore entry,
/// so deleting the download never deletes that file.
Future<void> _recordBookDownload(
  BuildContext context, {
  required DownloadCategory category,
  required String title,
  required String kind,
  required String stored,
  required int localId,
  required bool nsfw,
  String author = '',
  List<String> tags = const [],
  String? markKey,
}) async {
  final int downloadId =
      await StudioRepository(
        database: context.read<AppStorage>().sqlite,
      ).recordDownload(
        StudioDownload(
          category: category,
          title: title,
          source: kind,
          filePath: stored,
          metadata: {
            'local_id': localId,
            'dedupe_key': category == DownloadCategory.characters
                ? 'character:$localId'
                : 'mark:$markKey',
            if (markKey != null) 'mark_key': markKey,
            if (author.isNotEmpty) 'author': author,
            if (tags.isNotEmpty) 'tags': tags,
          },
          nsfw: nsfw,
        ),
      );
  if (context.mounted) {
    showDownloadRecordedSnackBar(
      context,
      message: 'Imported $title',
      category: category,
      downloadId: downloadId,
    );
  }
}

/// Attaches a picked EPUB/PDF to an existing character.
/// EPUB content is appended to lore; PDF attachment only.
Future<bool> attachBookToCharacter(
  BuildContext context,
  StudioCharacter character,
) async {
  final PickedBook? picked = await pickBookFile(context);
  if (picked == null || !context.mounted) return false;
  final CharacterRepository repository = CharacterRepository(
    database: context.read<AppStorage>().sqlite,
  );
  try {
    final bool? nsfw = await askNsfwImport(
      context,
      suggested: character.isNsfw,
      title: context.tr('Attach book'),
    );
    if (nsfw == null || !context.mounted) return false;
    final String stored = await storeBookFile(picked.bytes, picked.name);
    String lore = character.lore;
    String title = _titleFromFileName(picked.name);
    List<String> tags = character.tags;
    if (!picked.isPdf) {
      final EpubBook book = parseEpub(picked.bytes, fallbackTitle: title);
      title = book.title;
      final String text = [
        for (final FanficChapterMeta chapter in book.chapters)
          [
            chapter.title,
            for (final JournalBlock block in chapter.blocks)
              if (block.text.trim().isNotEmpty) block.text.trim(),
          ].join('\n\n'),
      ].join('\n\n---\n\n');
      lore = lore.trim().isEmpty ? text : '$lore\n\n---\n\n$text';
      tags = {...tags, ...book.tags}.toList();
    }
    await repository.update(
      character.copyWith(
        lore: lore,
        tags: tags,
        isNsfw: nsfw,
        bookAttachments: [
          ...character.bookAttachments,
          CharacterBookAttachment(
            kind: picked.isPdf ? pdfSource : epubSource,
            file: stored,
            title: title,
          ),
        ],
      ),
    );
    return true;
  } on Object catch (error) {
    if (context.mounted) _showBookError(context, error);
    return false;
  }
}

/// Imports EPUB/PDF into Lore: EPUB metadata + one Card per
/// chapter/section; PDF attached entry opened externally.
/// Dedupe by stored-book source URL; NSFW choice persistent
/// as lore:<id> element + feed mark.
Future<int?> importBookToLore(BuildContext context) async {
  final PickedBook? picked = await pickBookFile(context);
  if (picked == null || !context.mounted) return null;
  final StudioRepository repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );
  try {
    final EpubBook? book = picked.isPdf
        ? null
        : parseEpub(
            picked.bytes,
            fallbackTitle: _titleFromFileName(picked.name),
          );
    final bool? nsfw = await askNsfwImport(
      context,
      suggested: nsfwSuggested(tags: book?.tags ?? const []),
      title: context.tr('Import book to Lore'),
    );
    if (nsfw == null || !context.mounted) return null;
    final String stored = await storeBookFile(picked.bytes, picked.name);
    final String sourceUrl = '${picked.isPdf ? pdfSource : epubSource}:$stored';
    final List<LoreEntry> existing = await repository.allLoreEntries();
    for (final LoreEntry entry in existing) {
      if (entry.sourceUrl == sourceUrl) return entry.id;
    }
    String? coverName;
    if (book?.coverBytes != null) {
      coverName = await repository.storeLocalNotesFileBytes(
        book!.coverBytes!,
        book.coverName ?? 'cover.jpg',
      );
    }
    final String title = book?.title ?? _titleFromFileName(picked.name);
    final int parentId = await repository.insertLoreEntry(
      LoreEntry(
        title: title,
        source: LoreSource.imported,
        sourceUrl: sourceUrl,
        blocks: [
          if (coverName != null)
            JournalBlock.image(kind: 'file', value: coverName),
          if ((book?.author ?? '').isNotEmpty)
            JournalBlock.text('by ${book!.author}'),
          JournalBlock.text(
            picked.isPdf
                ? 'PDF attached — opens in the in-app PDF viewer.'
                : cleanImportedDescription(book?.synopsis ?? ''),
          ),
          if ((book?.tags ?? const []).isNotEmpty)
            JournalBlock.text(book!.tags.join(', ')),
        ],
      ),
    );
    Future<void> mark(int id) async {
      await ContentMarks.instance.setElementNsfw('lore:$id', nsfw);
      await repository.setFeedMarkFields('lore:$id', nsfw: nsfw, title: title);
    }

    await mark(parentId);
    if (book != null) {
      for (int i = 0; i < book.chapters.length; i++) {
        final FanficChapterMeta chapter = book.chapters[i];
        final String chapterUrl = '$sourceUrl#chapter-$i';
        if (existing.any((entry) => entry.sourceUrl == chapterUrl)) {
          continue;
        }
        final int chapterId = await repository.insertLoreEntry(
          LoreEntry(
            title: '${book.title} — ${chapter.title}',
            source: LoreSource.imported,
            sourceUrl: chapterUrl,
            blocks: [
              if (coverName != null)
                JournalBlock.image(kind: 'file', value: coverName),
              ...chapter.blocks.map(
                (block) => block.type == JournalBlockType.text
                    ? JournalBlock.text(cleanImportedDescription(block.text))
                    : block,
              ),
            ],
          ),
        );
        await mark(chapterId);
      }
    }
    if (context.mounted) {
      await _recordBookDownload(
        context,
        category: DownloadCategory.wikis,
        title: title,
        kind: picked.isPdf ? pdfSource : epubSource,
        stored: stored,
        localId: parentId,
        nsfw: nsfw,
        author: book?.author ?? '',
        tags: book?.tags ?? const [],
        markKey: 'lore:$parentId',
      );
    }
    return parentId;
  } on Object catch (error) {
    if (context.mounted) _showBookError(context, error);
    return null;
  }
}

/// Opens a stored book file: PDF in the basic in-app viewer
/// (§298); the EPUB original file in the external viewer.
Future<void> openStoredBook(BuildContext context, String storedName) async {
  final File file = await storedBookFile(storedName);
  if (!await file.exists()) {
    if (context.mounted) {
      _showBookError(context, 'That attached file is missing on this device.');
    }
    return;
  }
  final String ext = p.extension(storedName).toLowerCase();
  if (ext == '.pdf') {
    if (context.mounted) {
      await openPdfViewer(
        context,
        file: file,
        title: p.basenameWithoutExtension(storedName),
      );
    }
    return;
  }
  final OpenResult result = await OpenFilex.open(
    file.path,
    type: ext == '.epub' ? 'application/epub+zip' : null,
  );
  if (result.type != ResultType.done && context.mounted) {
    _showBookError(context, 'Could not open file: ${result.message}');
  }
}
