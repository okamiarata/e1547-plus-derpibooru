import 'dart:convert';

import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/journal_block.dart';
import 'package:e1547/studio/data/note.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §1083: autosaved editor draft for a journal/note (Okami,
/// 2026-12-26: writing, leaving to another section without
/// saving, and losing everything). The draft is the raw
/// editor state — title/body/subtitle/tags exactly as typed,
/// blocks, links, images, hero, category, NSFW — kept apart
/// from the saved note: it never appears in the list or in
/// Feeds until the user really saves. One draft per editor
/// identity: an existing entry by id, a new one by type (and
/// linked work), so reopening the same editor restores it.
class NoteDraftState {
  const NoteDraftState({
    required this.title,
    required this.body,
    required this.subtitle,
    required this.tagsText,
    required this.workId,
    required this.type,
    required this.category,
    required this.heroImage,
    required this.heroMode,
    required this.blocks,
    required this.links,
    required this.images,
    required this.nsfw,
  });

  factory NoteDraftState.fromJson(Map<String, dynamic> json) {
    List<T> list<T>(Object? raw, T Function(Map<String, dynamic>) parse) {
      if (raw is! List) return [];
      return raw
          .whereType<Map>()
          .map((item) => parse(item.map((k, v) => MapEntry('$k', v))))
          .toList();
    }

    return NoteDraftState(
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      subtitle: json['subtitle'] as String? ?? '',
      tagsText: json['tags_text'] as String? ?? '',
      workId: json['work_id'] as int?,
      type: StudioNoteType.fromName(json['type'] as String?),
      category: FeedCategory.fromName(json['category'] as String?),
      heroImage: json['hero_image'] as String?,
      heroMode: NoteHeroMode.fromName(json['hero_mode'] as String?),
      blocks: journalBlocksFromJson(json['blocks'] as String?),
      links: list(json['links'], NoteLink.fromJson),
      images: list(json['images'], NoteImage.fromJson),
      nsfw: json['nsfw'] as bool? ?? false,
    );
  }

  final String title;
  final String body;
  final String subtitle;
  final String tagsText;
  final int? workId;
  final StudioNoteType type;
  final FeedCategory category;
  final String? heroImage;
  final NoteHeroMode? heroMode;
  final List<JournalBlock> blocks;
  final List<NoteLink> links;
  final List<NoteImage> images;
  final bool nsfw;

  /// Nothing written yet — an empty new draft is cleared,
  /// never stored or restored as a phantom entry.
  bool get isEmptyContent =>
      title.trim().isEmpty &&
      body.trim().isEmpty &&
      subtitle.trim().isEmpty &&
      tagsText.trim().isEmpty &&
      blocks.every((block) => block.text.trim().isEmpty) &&
      links.isEmpty &&
      images.isEmpty;

  Map<String, dynamic> toJson() => {
    'title': title,
    'body': body,
    'subtitle': subtitle,
    'tags_text': tagsText,
    'work_id': workId,
    'type': type.name,
    'category': category.name,
    'hero_image': heroImage,
    'hero_mode': heroMode?.name,
    'blocks': journalBlocksToJson(blocks),
    'links': links.map((link) => link.toJson()).toList(),
    'images': images.map((image) => image.toJson()).toList(),
    'nsfw': nsfw,
  };

  /// Stable identity of the content, to tell a real change
  /// from the state the editor opened with.
  String get fingerprint => jsonEncode(toJson());
}

/// A stored draft plus when it was autosaved.
class NoteDraft {
  const NoteDraft({required this.state, required this.savedAt});

  final NoteDraftState state;
  final DateTime savedAt;
}

/// §1083: the draft identity of one editor — an existing
/// entry by id, a new entry by type and linked work.
String noteDraftKey({int? noteId, required StudioNoteType type, int? workId}) =>
    noteId != null
    ? 'note_draft_1083_edit_$noteId'
    : 'note_draft_1083_new_${type.name}_${workId ?? ''}';

/// §1083: draft persistence in SharedPreferences (same store
/// as the other local marks; a draft is device-local working
/// state, not a saved entry). A corrupt value reads as no
/// draft, never blocks the editor.
class NoteDraftStore {
  static Future<NoteDraft?> load(String key) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final Map<String, dynamic> json = decoded.map(
        (k, v) => MapEntry('$k', v),
      );
      final Object? state = json['state'];
      if (state is! Map) return null;
      return NoteDraft(
        state: NoteDraftState.fromJson(state.map((k, v) => MapEntry('$k', v))),
        savedAt:
            DateTime.tryParse(json['saved_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
    } on FormatException {
      return null;
    }
  }

  static Future<void> save(String key, NoteDraftState state) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode({
        'saved_at': DateTime.now().toIso8601String(),
        'state': state.toJson(),
      }),
    );
  }

  static Future<void> clear(String key) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}

/// §1083: a stored editor draft (any editor's raw JSON state)
/// plus when it was autosaved.
class EditorDraft {
  const EditorDraft({required this.state, required this.savedAt});

  final Map<String, dynamic> state;
  final DateTime savedAt;
}

/// §1083: generic draft persistence shared by the journal,
/// lore, story/chapter and character editors (see
/// EditorDraftMixin). Same SharedPreferences store and shape
/// as [NoteDraftStore]; a corrupt value reads as no draft.
class EditorDraftStore {
  static Future<EditorDraft?> load(String key) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final Map<String, dynamic> json = decoded.map(
        (k, v) => MapEntry('$k', v),
      );
      final Object? state = json['state'];
      if (state is! Map) return null;
      return EditorDraft(
        state: state.map((k, v) => MapEntry('$k', v)),
        savedAt:
            DateTime.tryParse(json['saved_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
    } on FormatException {
      return null;
    }
  }

  static Future<void> save(String key, Map<String, dynamic> state) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      key,
      jsonEncode({
        'saved_at': DateTime.now().toIso8601String(),
        'state': state,
      }),
    );
  }

  static Future<void> clear(String key) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }
}
