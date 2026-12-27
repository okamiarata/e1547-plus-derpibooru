import 'dart:io';

import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Whether [kind] shows the requester field (free-text name or a
/// contact picker): only commission, art trade, fan art and YCH.
/// Artworks have no requester.
bool manualKindShowsRequester(PublishedWorkKind kind) => switch (kind) {
  PublishedWorkKind.commission ||
  PublishedWorkKind.artTrade ||
  PublishedWorkKind.fanArt ||
  PublishedWorkKind.ych => true,
  _ => false,
};

/// Whether [kind] shows the depicted-characters section: fan art
/// and YCH only.
bool manualKindShowsDepictedCharacters(PublishedWorkKind kind) =>
    switch (kind) {
      PublishedWorkKind.fanArt || PublishedWorkKind.ych => true,
      _ => false,
    };

/// The depicted-character kind a manual work of [kind] records
/// (fan art works depict fan-art characters, YCH works YCH ones).
DepictedCharacterKind depictedKindForWork(PublishedWorkKind kind) =>
    kind == PublishedWorkKind.ych
    ? DepictedCharacterKind.ych
    : DepictedCharacterKind.fanart;

/// Splits a tags field into tags: commas and whitespace
/// separate, empties are dropped, duplicates are kept once in
/// order.
List<String> parseManualTags(String raw) {
  final List<String> tags = [];
  for (final String part in raw.split(RegExp(r'[,\s]+'))) {
    final String tag = part.trim();
    if (tag.isNotEmpty && !tags.contains(tag)) tags.add(tag);
  }
  return tags;
}

String formatManualUploadDate(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// Where a new manual work comes from, as collected by the add
/// dialog before the editor opens: the dialog stores the file (or
/// resolves the post) and hands the editor a source — the editor
/// itself never picks files or resolves the primary post, it only
/// collects the metadata and saves.
///
/// - [ManualWorkPendingSource.localFile]: a file already stored
///   in the manual folder ([localFile]); [titleSuggestion] is the
///   file name without its extension.
/// - [ManualWorkPendingSource.post]: a post URL, already resolved
///   ([titleSuggestion] is the resolved title or the `Post #<id>
///   on <host>` fallback, [thumbnailUrl] the resolved thumbnail).
/// - [ManualWorkPendingSource.imageUrl]: a direct image URL
///   (not a post link): the editor opens for it so its info can
///   be added (the general rule: any image added by URL opens
///   the editor), and the entry stores the URL as its image.
class ManualWorkPendingSource {
  const ManualWorkPendingSource.localFile({
    required this.localFile,
    required this.titleSuggestion,
    this.kind = PublishedWorkKind.artwork,
    this.medium,
    this.nsfw = false,
    this.contentType = 'image',
  }) : host = '',
       postId = null,
       url = '',
       thumbnailUrl = null;

  const ManualWorkPendingSource.post({
    required this.host,
    required this.postId,
    required this.url,
    required this.titleSuggestion,
    this.thumbnailUrl,
    this.kind = PublishedWorkKind.artwork,
    this.medium,
    this.nsfw = false,
    this.contentType = 'image',
  }) : localFile = null;

  /// Not const: the host is derived from the URL.
  ManualWorkPendingSource.imageUrl({
    required this.url,
    this.kind = PublishedWorkKind.artwork,
    this.medium,
    this.nsfw = false,
    this.contentType = 'image',
  }) : host = Uri.parse(url).host,
       postId = null,
       localFile = null,
       titleSuggestion = '',
       thumbnailUrl = contentType == 'image' ? url : null;

  /// The kind / medium / NSFW the add dialog already collected;
  /// the editor starts from them (its own dropdowns can still
  /// change them before saving).
  final PublishedWorkKind kind;

  final StudioMedium? medium;

  final bool nsfw;

  /// Content type (§143): image/video/music/writing.
  final String contentType;

  final String? localFile;

  final String host;

  final int? postId;

  final String url;

  final String? thumbnailUrl;

  final String titleSuggestion;

  bool get isLocalFile => localFile != null;
}

/// The full manual-works metadata editor (round 25): a page, not
/// a dialog. Required title, tags and description (with visible
/// errors when empty); optional upload date (defaults to today),
/// medium and NSFW; the requester field only for commission / art
/// trade / fan art / YCH; the depicted-characters section only
/// for fan art / YCH; the manual publication links section (each
/// link resolves through the shared [resolvePublicationLink] —
/// never a second resolver — and only a resolved link is stored,
/// with its thumbnail; anything else shows an error).
///
/// New entries come from a [ManualWorkPendingSource] (the add
/// dialog's pick); editing an existing entry passes [existing]
/// instead. Either way the same page saves through
/// [StudioRepository] and links the depicted characters with
/// [StudioRepository.setDepictedCharactersForManual].
///
/// The page also opens for images added by direct URL (see
/// [ManualWorkPendingSource.imageUrl]): any direct image URL
/// added in the manual flow lands here so its info can be added.
/// Any manually uploaded file stays editable afterwards too: the
/// tile's edit button and the viewer's edit button open this
/// same page with [existing].
/// One Add to comic destination (a comic root or a chapter),
/// offered by the manual editor without importing the comics
/// page: the caller supplies the options and applies the pick.
class ManualComicLinkOption {
  const ManualComicLinkOption({
    required this.comicId,
    this.chapterId,
    required this.label,
    this.selected = false,
  });
  final String comicId;
  final String? chapterId;
  final String label;
  final bool selected;
  String get key => '$comicId|${chapterId ?? ''}';
}

class ManualWorkEditorPage extends StatefulWidget {
  const ManualWorkEditorPage({
    super.key,
    required this.repository,
    this.existing,
    this.source,
    this.initialKind,
    this.linkResolver,
    this.comicLinkOptions,
    this.onComicLinkSaved,
  }) : assert(
         existing != null || source != null,
         'ManualWorkEditorPage needs an existing entry or a source.',
       );

  final StudioRepository repository;

  /// The entry being edited, or null for a new entry.
  final ManualPublishedWork? existing;

  /// Where a new entry comes from; null when editing [existing].
  final ManualWorkPendingSource? source;

  /// The kind a new entry starts with (the page that opened the
  /// add dialog); the editor's kind dropdown can change it.
  final PublishedWorkKind? initialKind;

  /// The cached link resolver, injected by tests; the shared
  /// [resolvePublicationLink] is used when none is given.
  final PublicationLinkResolver? linkResolver;

  /// Add to comic destinations for this work (null = no comic
  /// section). The selected option, if any, is the current link.
  final Future<List<ManualComicLinkOption>> Function(int? manualWorkId)?
  comicLinkOptions;

  /// Applies the Add to comic pick after the work saves: a null
  /// option removes the link. Never duplicates the page.
  final Future<void> Function(int manualWorkId, ManualComicLinkOption? pick)?
  onComicLinkSaved;

  @override
  State<ManualWorkEditorPage> createState() => _ManualWorkEditorPageState();
}

class _ManualWorkEditorPageState extends State<ManualWorkEditorPage>
    with WidgetsBindingObserver, EditorDraftMixin<ManualWorkEditorPage> {
  Map<String, TextEditingController> get _draftControllers => {
    'title': _titleController,
    'tags': _tagsController,
    'description': _descriptionController,
    'requester': _requesterController,
  };

  @override
  String get draftKey => widget.existing?.id != null
      ? 'editor_draft_1083_manual_edit_${widget.existing!.id}'
      : 'editor_draft_1083_manual_new';

  @override
  bool get draftIsNew => widget.existing == null;

  @override
  Map<String, dynamic> draftStateJson() => {
    'controllers': draftControllersJson(_draftControllers),
    'kind': _kind.name,
    'medium': _medium?.name,
    'nsfw': _nsfw,
    'contentType': _contentType,
    'cover': _cover?.toJson(),
    'uploadDate': _uploadDate.toIso8601String(),
    'requesterContactId': _requesterContactId,
    'links': [
      for (final _ResolvedManualLink l in _links)
        {'url': l.url, 'thumbnailUrl': l.thumbnailUrl},
    ],
    'imageRemoved': _imageRemoved,
    'comicPickKey': _comicPickKey,
    'folderPickId': _folderPickId,
  };

  @override
  void applyDraftStateJson(Map<String, dynamic> json) {
    applyDraftControllers(_draftControllers, json);
    setState(() {
      _kind = PublishedWorkKind.fromName(json['kind'] as String?) ?? _kind;
      _medium = draftEnumOrNull(StudioMedium.values, json['medium']);
      _nsfw = json['nsfw'] as bool? ?? false;
      _contentType = json['contentType'] as String? ?? 'image';
      final Object? cover = json['cover'];
      _cover = cover is Map
          ? NoteImage.fromJson(cover.map((k, v) => MapEntry('$k', v)))
          : null;
      _uploadDate =
          DateTime.tryParse(json['uploadDate'] as String? ?? '') ?? _uploadDate;
      _requesterContactId = json['requesterContactId'] as int?;
      _links = [
        for (final Object? l in (json['links'] as List? ?? const []))
          if (l is Map)
            _ResolvedManualLink(
              url: l['url'] as String? ?? '',
              thumbnailUrl: l['thumbnailUrl'] as String?,
            ),
      ];
      _imageRemoved = json['imageRemoved'] as bool? ?? false;
      _comicPickKey = json['comicPickKey'] as String?;
      _folderPickId = json['folderPickId'] as String?;
    });
  }

  @override
  bool draftStateIsEmpty(Map<String, dynamic> json) =>
      draftControllersEmpty(json) &&
      ((json['links'] as List?) ?? const []).isEmpty;

  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  late final TextEditingController _titleController = TextEditingController(
    text: widget.existing?.title ?? widget.source?.titleSuggestion ?? '',
  );
  late final TextEditingController _tagsController = TextEditingController(
    text: (widget.existing?.tags ?? const []).join(', '),
  );
  late final TextEditingController _descriptionController =
      TextEditingController(text: widget.existing?.description ?? '');
  late final TextEditingController _requesterController = TextEditingController(
    text: widget.existing?.requesterName ?? '',
  );
  late final TextEditingController _linkController = TextEditingController();

  late PublishedWorkKind _kind =
      widget.existing?.kind ??
      widget.source?.kind ??
      widget.initialKind ??
      PublishedWorkKind.artwork;
  late StudioMedium? _medium = widget.existing?.medium ?? widget.source?.medium;
  late bool _nsfw = widget.existing?.nsfw ?? widget.source?.nsfw ?? false;
  late String _contentType =
      widget.existing?.contentType ?? widget.source?.contentType ?? 'image';
  late NoteImage? _cover = widget.existing?.cover;
  late DateTime _uploadDate = widget.existing?.uploadDate ?? DateTime.now();

  /// The picked requester contact, if one was chosen (the
  /// alternative to the free-text name in [_requesterController]).
  /// Editing the name field after picking clears it — the typed
  /// name wins then.
  late int? _requesterContactId = widget.existing?.requesterContactId;
  String? _requesterContactName;

  /// The depicted characters linked to this work, in order.
  List<DepictedCharacter> _depicted = [];

  /// The manual publication links, each already resolved (the
  /// entry holds the link plus the resolved post's cover, so the
  /// editor and the viewer never re-fetch to draw the row).
  late List<_ResolvedManualLink> _links = [
    for (final String url in widget.existing?.publicationLinks ?? const [])
      _ResolvedManualLink(url: url),
  ];

  String? _linkError;

  bool _saving = false;

  String? _formError;

  /// The attached local file's name, if the editor opened for
  /// one (a new entry from the add dialog's pick, or an existing
  /// entry being edited).
  late final String? _localFileName =
      widget.existing?.localFile ?? widget.source?.localFile;

  /// The attached local file, resolved once: the preview reads
  /// it from a cached future so a rebuild (typing in a field)
  /// does not re-run the lookup and flash the placeholder.
  late final Future<File?>? _localFileFuture = _localFileName == null
      ? null
      : widget.repository.localManualFile(_localFileName);

  /// The preview's delete button removed the attached file from
  /// this form: the entry saves without it, and the stored file
  /// is deleted once the save succeeds.
  bool _imageRemoved = false;

  List<ManualComicLinkOption> _comicOptions = const [];
  String? _comicPickKey;
  bool _comicOptionsLoaded = false;

  /// §147: folders of this work's own section (Artworks for an
  /// artwork, …), offered next to Add to comic — Edit work only
  /// offered comics, never the folders of its section.
  List<SectionFolder> _folders = const [];
  String? _folderPickId;
  bool _foldersLoaded = false;

  List<SectionFolder> get _sectionFolders => [
    for (final SectionFolder folder in _folders)
      if (folder.section == publishedFolderSection(_kind)) folder,
  ];

  /// The stored FurAffinity session cookies, for the resolutions
  /// that need them (see [furAffinitySessionCookie]); null when
  /// there is no FA session or the load fails.
  Future<String?> _faCookie() async {
    try {
      return await furAffinitySessionCookie(context);
    } on Object {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    initDraftAutosave();
    listenDraftControllers(_draftControllers.values.toList());
    final ManualPublishedWork? existing = widget.existing;
    if (existing?.id != null) {
      widget.repository.depictedCharactersForManual(existing!.id!).then((
        characters,
      ) {
        if (!mounted) return;
        setState(() => _depicted = characters);
      });
    }
    SectionFoldersStore.all().then((folders) {
      if (!mounted) return;
      setState(() {
        _folders = folders;
        _foldersLoaded = true;
        if (existing?.id != null) {
          _folderPickId = folders
              .where(
                (folder) =>
                    folder.section == publishedFolderSection(_kind) &&
                    folder.itemIds.contains('${existing!.id}'),
              )
              .firstOrNull
              ?.id;
        }
      });
    });
    widget.comicLinkOptions?.call(existing?.id).then((options) {
      if (!mounted) return;
      setState(() {
        _comicOptions = options;
        _comicOptionsLoaded = true;
        _comicPickKey = options.where((o) => o.selected).firstOrNull?.key;
      });
    });
    if (_requesterContactId != null) {
      ContactRepository(
        database: context.read<AppStorage>().sqlite,
      ).get(_requesterContactId!).then((contact) {
        if (!mounted) return;
        setState(() {
          _requesterContactName = contact?.name;
          if (_requesterController.text.isEmpty && contact != null) {
            _requesterController.text = contact.name;
          }
        });
      });
    }
  }

  @override
  void dispose() {
    disposeDraftAutosave();
    _titleController.dispose();
    _tagsController.dispose();
    _descriptionController.dispose();
    _requesterController.dispose();
    _linkController.dispose();
    super.dispose();
  }

  /// The requester to store: the picked contact wins when the
  /// name field still names them, otherwise the typed name.
  ({String? name, int? contactId}) get _requester {
    final String name = _requesterController.text.trim();
    if (_requesterContactId != null &&
        _requesterContactName != null &&
        name == _requesterContactName) {
      return (name: null, contactId: _requesterContactId);
    }
    return (name: name.isEmpty ? null : name, contactId: null);
  }

  Future<void> _pickRequesterContact() async {
    final Contact? contact = await showDialog<Contact>(
      context: context,
      builder: (context) => _ContactPickerDialog(
        repository: ContactRepository(
          database: context.read<AppStorage>().sqlite,
        ),
      ),
    );
    if (contact == null || !mounted) return;
    setState(() {
      _requesterContactId = contact.id;
      _requesterContactName = contact.name;
      _requesterController.text = contact.name;
    });
  }

  int _folderDepth(SectionFolder folder) {
    int depth = 0;
    String? parent = folder.parentId;
    final Set<String> seen = {};
    while (parent != null && seen.add(parent)) {
      depth++;
      parent = _folders.where((f) => f.id == parent).firstOrNull?.parentId;
    }
    return depth;
  }

  Future<void> _pickUploadDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _uploadDate,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _uploadDate = picked);
    }
  }

  Future<void> _addFromSaved() async {
    final DepictedCharacter? picked = await showDialog<DepictedCharacter>(
      context: context,
      builder: (context) => _SavedDepictedPickerDialog(
        repository: widget.repository,
        kind: depictedKindForWork(_kind),
        excludeIds: _depicted
            .map((character) => character.id)
            .whereType<int>()
            .toSet(),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _depicted = [..._depicted, picked];
    });
  }

  Future<void> _createDepicted() async {
    final DepictedCharacter? created = await showDialog<DepictedCharacter>(
      context: context,
      builder: (context) => _CreateDepictedDialog(
        repository: widget.repository,
        kind: depictedKindForWork(_kind),
        showOwnerPicker: _kind == PublishedWorkKind.ych,
        linkResolver: widget.linkResolver,
      ),
    );
    if (created == null || !mounted) return;
    setState(() {
      _depicted = [..._depicted, created];
    });
  }

  Future<void> _addLink() async {
    final String url = _linkController.text.trim();
    if (url.isEmpty || _saving) return;
    if (_links.any((link) => link.url == url)) {
      setState(() => _linkError = 'That link is already added.');
      return;
    }
    setState(() {
      _saving = true;
      _linkError = null;
    });
    try {
      final String? cookie = isFurAffinityHost(Uri.parse(url).host)
          ? await _faCookie()
          : null;
      final PublicationLinkResolution result =
          await (widget.linkResolver?.resolve(url, furAffinityCookie: cookie) ??
              resolvePublicationLink(url, furAffinityCookie: cookie));
      if (!mounted) return;
      switch (result) {
        case PublicationLinkResolved(:final post):
          setState(() {
            _links = [
              ..._links,
              _ResolvedManualLink(
                url: url,
                thumbnailUrl: publicationPostCoverUrl(post),
              ),
            ];
            _linkController.clear();
          });
        case PublicationLinkFailed(:final message):
          setState(() => _linkError = message);
        case PublicationLinkUnsupported():
          setState(
            () => _linkError =
                'That is not a post link on a supported source '
                '(Derpibooru, e621, FurAffinity, Twitter).',
          );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final List<String> tags = parseManualTags(_tagsController.text);
    final String title = _titleController.text.trim();
    final String description = _descriptionController.text.trim();
    final ({String? name, int? contactId}) requester = _requester;
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final ManualPublishedWork? existing = widget.existing;
      final int id;
      if (existing != null) {
        await widget.repository.updateManualPublished(
          existing.copyWith(
            kind: _kind,
            nsfw: _nsfw,
            medium: _medium,
            clearMedium: _medium == null,
            title: title,
            tags: tags,
            description: description,
            uploadDate: _uploadDate,
            requesterName: requester.name,
            clearRequesterName: requester.name == null,
            requesterContactId: requester.contactId,
            clearRequesterContactId: requester.contactId == null,
            publicationLinks: _links.map((link) => link.url).toList(),
            contentType: _contentType,
            cover: _cover,
            clearCover: _cover == null,
            clearLocalFile: _imageRemoved,
          ),
        );
        id = existing.id!;
      } else {
        final ManualWorkPendingSource source = widget.source!;
        id = await widget.repository.insertManualPublished(
          ManualPublishedWork(
            host: source.host,
            postId: source.postId,
            kind: _kind,
            nsfw: _nsfw,
            medium: _medium,
            title: title,
            url: source.url,
            thumbnailUrl: source.thumbnailUrl,
            localFile: _imageRemoved ? null : source.localFile,
            tags: tags,
            description: description,
            uploadDate: _uploadDate,
            requesterName: requester.name,
            requesterContactId: requester.contactId,
            publicationLinks: _links.map((link) => link.url).toList(),
            contentType: _contentType,
            cover: _cover,
          ),
        );
      }
      await widget.repository.setDepictedCharactersForManual(
        id,
        _depicted.map((character) => character.id).whereType<int>().toList(),
      );
      // A removed attached file is deleted once the save
      // succeeded — a failed save never loses the file.
      if (_imageRemoved && _localFileName != null) {
        await widget.repository.deleteLocalManualFile(_localFileName);
      }
      // §147: the Folder selector in the form is the folder
      // choice (root = the section itself), for new and edited
      // works alike; recategorizing drops the old section's
      // filing instead of leaving the work in both.
      final String folderSection = publishedFolderSection(_kind);
      await SectionFoldersStore.removePublishedItem(
        '$id',
        exceptSection: folderSection,
      );
      await SectionFoldersStore.assignItem(
        section: folderSection,
        itemId: '$id',
        folderId: _sectionFolders.any((f) => f.id == _folderPickId)
            ? _folderPickId
            : null,
        moveExisting: true,
      );
      if (widget.onComicLinkSaved != null && _comicOptionsLoaded) {
        await widget.onComicLinkSaved!(
          id,
          _comicOptions.where((o) => o.key == _comicPickKey).firstOrNull,
        );
      }
      await finishDraft();
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _formError = 'Could not save this work ($e).';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isNew = widget.existing == null;
    final bool showRequester = manualKindShowsRequester(_kind);
    final bool showDepicted = manualKindShowsDepictedCharacters(_kind);
    final ManualPublishedWork? existing = widget.existing;
    final ManualWorkPendingSource? source = widget.source;
    final Widget preview;
    final String? localFileName = _imageRemoved ? null : _localFileName;
    if (localFileName != null) {
      // The attached file previews as an image in a grid — even
      // a single image — with its name below and a delete
      // button, never as a list row. The file lookup runs from a
      // cached future so typing in a field does not flash the
      // placeholder.
      preview = GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        // The tile is the image plus the file name below it, so
        // it is taller than wide.
        childAspectRatio: 0.85,
        children: [
          FutureBuilder<File?>(
            future: _localFileFuture,
            builder: (context, snapshot) {
              final File? file = snapshot.data;
              final Widget image;
              if (file == null) {
                image = snapshot.connectionState == ConnectionState.waiting
                    ? const Center(child: CircularProgressIndicator())
                    : ColoredBox(
                        color: Theme.of(
                          context,
                        ).colorScheme.surfaceContainerHighest,
                        child: const Center(
                          child: Icon(Icons.broken_image, size: 48),
                        ),
                      );
              } else {
                image = _contentType == 'image'
                    ? Image.file(
                        file,
                        fit: BoxFit.cover,
                        errorBuilder: (context, _, _) =>
                            const Icon(Icons.broken_image, size: 48),
                      )
                    : Icon(switch (_contentType) {
                        'music' => Icons.music_note,
                        'video' => Icons.video_library,
                        'writing' => Icons.menu_book,
                        _ => Icons.image,
                      }, size: 64);
              }
              return _AttachedFileTile(
                fileName: localFileName,
                image: image,
                onDelete: _saving
                    ? null
                    : () => setState(() => _imageRemoved = true),
              );
            },
          ),
        ],
      );
    } else {
      final String? imageUrl =
          existing?.thumbnailUrl ?? source?.thumbnailUrl ?? source?.url;
      preview = imageUrl == null || imageUrl.isEmpty
          ? const _EditorPreviewPlaceholder(icon: Icons.image)
          : Image.network(
              imageUrl,
              headers: mediaHttpHeaders(imageUrl),
              height: 220,
              fit: BoxFit.contain,
              errorBuilder: (context, _, _) =>
                  const _EditorPreviewPlaceholder(icon: Icons.broken_image),
            );
    }
    return Scaffold(
      appBar: DefaultAppBar(
        title: Text(isNew ? 'Add work' : 'Edit work'),
        showIdentitySwitcher: false,
        actions: [
          IconButton(
            icon: const Icon(Icons.check),
            tooltip: context.tr('Save'),
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      drawer: routerDrawerFor(context),
      body: EditorPreviewLayout(
        preview: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            preview,
            const SizedBox(height: 16),
            Text(
              _titleController.text.trim().isEmpty
                  ? context.tr('Work')
                  : _titleController.text.trim(),
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (_descriptionController.text.trim().isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(_descriptionController.text.trim()),
            ],
            if (_tagsController.text.trim().isNotEmpty) ...[
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final String tag in _tagsController.text.split(','))
                    if (tag.trim().isNotEmpty) Chip(label: Text(tag.trim())),
                ],
              ),
            ],
          ],
        ),
        form: LimitedWidthLayout.builder(
          // A SingleChildScrollView, not a ListView: the form's
          // fields must all be built, even below the fold — a
          // lazy ListView never builds the off-screen fields, so
          // their validators never run and their errors never
          // show (and the bottom save button is not findable).
          builder: (context) => Form(
            key: _formKey,
            child: SingleChildScrollView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (draftSavedAt != null) ...[
                    draftBanner(context, saving: _saving),
                    const SizedBox(height: 16),
                  ],
                  Center(child: preview),
                  SizedBox(height: 16),
                  CreatorCategoryDropdown(
                    value: _kind,
                    outlined: true,
                    onChanged: (value) => setState(() {
                      _kind = value;
                      if (!_sectionFolders.any((f) => f.id == _folderPickId)) {
                        _folderPickId = null;
                      }
                    }),
                  ),
                  SizedBox(height: 16),
                  // §143: every Creator section accepts image,
                  // video, music and writing, with a hover cover
                  // configurable or detected from the source.
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(
                        value: 'image',
                        label: Text(context.tr('Image')),
                      ),
                      ButtonSegment(value: 'video', label: Text('Video')),
                      ButtonSegment(
                        value: 'music',
                        label: Text(context.tr('Music')),
                      ),
                      ButtonSegment(
                        value: 'writing',
                        label: Text(context.tr('Writing')),
                      ),
                    ],
                    selected: {_contentType},
                    onSelectionChanged: (selection) =>
                        setState(() => _contentType = selection.single),
                  ),
                  const SizedBox(height: 16),
                  CoverImageField(
                    cover: _cover,
                    enabled: !_saving,
                    onChanged: (cover) => setState(() => _cover = cover),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _saving
                        ? null
                        : () {
                            final String url =
                                widget.existing?.url ??
                                widget.source?.url ??
                                '';
                            if (parseCharacterPublicationLink(url) != null) {
                              setState(() => _cover = NoteImage.post(url));
                            } else if (youtubeThumbnailUrl(url) != null) {
                              setState(
                                () => _cover = NoteImage.url(
                                  youtubeThumbnailUrl(url)!,
                                ),
                              );
                            } else if ((widget.existing?.thumbnailUrl ??
                                    widget.source?.thumbnailUrl) !=
                                null) {
                              setState(
                                () => _cover = NoteImage.url(
                                  widget.existing?.thumbnailUrl ??
                                      widget.source!.thumbnailUrl!,
                                ),
                              );
                            }
                          },
                    icon: const Icon(Icons.auto_awesome),
                    label: Text(context.tr('Detect cover from source')),
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<StudioMedium?>(
                    initialValue: _medium,
                    decoration: const InputDecoration(
                      labelText: 'Medio',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<StudioMedium?>(
                        child: Text('Sin definir'),
                      ),
                      for (final StudioMedium medium in StudioMedium.values)
                        DropdownMenuItem(
                          value: medium,
                          child: Text(medium.label),
                        ),
                    ],
                    onChanged: (value) => setState(() => _medium = value),
                  ),
                  CheckboxListTile(
                    title: const Text('NSFW'),
                    subtitle: Text(
                      context.tr('Hide this work when NSFW works are hidden'),
                    ),
                    value: _nsfw,
                    onChanged: (value) =>
                        setState(() => _nsfw = value ?? false),
                    controlAffinity: ListTileControlAffinity.leading,
                    contentPadding: EdgeInsets.zero,
                  ),
                  DropdownButtonFormField<String?>(
                    key: ValueKey<String>(
                      'folder-${publishedFolderSection(_kind)}-$_foldersLoaded',
                    ),
                    initialValue:
                        _sectionFolders.any((f) => f.id == _folderPickId)
                        ? _folderPickId
                        : null,
                    decoration: InputDecoration(
                      labelText: 'Folder (${_kind.label})',
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        child: Text(context.tr('Not in a folder')),
                      ),
                      for (final SectionFolder folder in _sectionFolders)
                        DropdownMenuItem<String?>(
                          value: folder.id,
                          child: Text(
                            '${'  ' * _folderDepth(folder)}${folder.title}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) => setState(() => _folderPickId = value),
                  ),
                  const SizedBox(height: 16),
                  if (widget.comicLinkOptions != null) ...[
                    DropdownButtonFormField<String?>(
                      key: ValueKey<bool>(_comicOptionsLoaded),
                      initialValue: _comicPickKey,
                      decoration: const InputDecoration(
                        labelText: 'Add to comic',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        DropdownMenuItem<String?>(
                          child: Text(context.tr('Not in a comic')),
                        ),
                        for (final ManualComicLinkOption option
                            in _comicOptions)
                          DropdownMenuItem<String?>(
                            value: option.key,
                            child: Text(
                              option.label,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) =>
                          setState(() => _comicPickKey = value),
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _titleController,
                    decoration: const InputDecoration(
                      labelText: 'Title *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Title is required.'
                        : null,
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _tagsController,
                    decoration: const InputDecoration(
                      labelText: 'Tags *',
                      hintText: 'tag1, tag2, tag3',
                      border: OutlineInputBorder(),
                    ),
                    // Refresh the chip preview below as tags are typed.
                    onChanged: (_) => setState(() {}),
                    validator: (value) => parseManualTags(value ?? '').isEmpty
                        ? 'Add at least one tag.'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  if (parseManualTags(_tagsController.text).isNotEmpty)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final String tag in parseManualTags(
                          _tagsController.text,
                        ))
                          Chip(
                            label: Text(tag),
                            onDeleted: () {
                              final List<String> tags = parseManualTags(
                                _tagsController.text,
                              )..remove(tag);
                              setState(
                                () => _tagsController.text = tags.join(', '),
                              );
                            },
                          ),
                      ],
                    ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _descriptionController,
                    decoration: const InputDecoration(
                      labelText: 'Description *',
                      border: OutlineInputBorder(),
                    ),
                    maxLines: 4,
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Description is required.'
                        : null,
                  ),
                  const SizedBox(height: 8),
                  ListTile(
                    title: Text(context.tr('Upload date')),
                    subtitle: Text(formatManualUploadDate(_uploadDate)),
                    trailing: const Icon(Icons.calendar_today),
                    contentPadding: EdgeInsets.zero,
                    onTap: _pickUploadDate,
                  ),
                  if (showRequester) ...[
                    const SizedBox(height: 8),
                    Text(
                      context.tr('Requested by'),
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _requesterController,
                            decoration: InputDecoration(
                              labelText: 'Requester name',
                              hintText: context.tr(
                                'Type a name, or pick a contact',
                              ),
                              border: OutlineInputBorder(),
                            ),
                            onChanged: (_) {
                              if (_requesterContactId != null &&
                                  _requesterController.text.trim() !=
                                      _requesterContactName) {
                                setState(() {
                                  _requesterContactId = null;
                                  _requesterContactName = null;
                                });
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _pickRequesterContact,
                          icon: const Icon(Icons.person),
                          label: Text(context.tr('Pick a contact')),
                        ),
                      ],
                    ),
                  ],
                  if (showDepicted) ...[
                    const SizedBox(height: 24),
                    Text(
                      context.tr('Depicted characters'),
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    if (_depicted.isEmpty)
                      Text(
                        context.tr(
                          'No characters yet — add one from your saved characters, or create a new one.',
                        ),
                      ),
                    for (final DepictedCharacter character in _depicted)
                      ListTile(
                        leading: DepictedCharacterAvatar(
                          repository: widget.repository,
                          character: character,
                          radius: 20,
                        ),
                        title: Text(character.name),
                        subtitle: Text(
                          character.franchise.isEmpty
                              ? character.kind.label
                              : '${character.franchise} • ${character.kind.label}',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.remove_circle_outline),
                          tooltip: 'Remove ${character.name}',
                          onPressed: () => setState(
                            () => _depicted = _depicted
                                .where((item) => item != character)
                                .toList(),
                          ),
                        ),
                        contentPadding: EdgeInsets.zero,
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _addFromSaved,
                          icon: const Icon(Icons.search),
                          label: Text(context.tr('Add from saved')),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: _createDepicted,
                          icon: const Icon(Icons.add),
                          label: Text(context.tr('Create new')),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    context.tr('Publication links'),
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  for (final _ResolvedManualLink link in _links)
                    ListTile(
                      leading: link.thumbnailUrl == null
                          ? const Icon(Icons.link)
                          : Image.network(
                              link.thumbnailUrl!,
                              headers: mediaHttpHeaders(link.thumbnailUrl!),
                              width: 48,
                              height: 48,
                              fit: BoxFit.cover,
                              errorBuilder: (context, _, _) =>
                                  const Icon(Icons.link),
                            ),
                      title: Text(
                        link.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.remove_circle_outline),
                        tooltip: context.tr('Remove link'),
                        onPressed: () => setState(
                          () => _links = _links
                              .where((item) => item != link)
                              .toList(),
                        ),
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _linkController,
                          decoration: InputDecoration(
                            labelText: 'Post URL',
                            hintText: 'https://derpibooru.org/images/…',
                            errorText: _linkError,
                            border: const OutlineInputBorder(),
                          ),
                          keyboardType: TextInputType.url,
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: _saving ? null : _addLink,
                        icon: const Icon(Icons.add_link),
                        label: Text(context.tr('Add link')),
                      ),
                    ],
                  ),
                  if (_saving) ...[
                    const SizedBox(height: 16),
                    const LinearProgressIndicator(),
                  ],
                  if (_formError != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      _formError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.check),
                    label: Text(isNew ? 'Add work' : 'Save changes'),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One manual publication link the editor already resolved: the
/// link plus the resolved post's cover, so the row draws a
/// thumbnail without re-fetching. Links with no thumbnail (a
/// post with no image, or a link stored before v22) still render
/// — only the thumbnail is optional, never the resolution: a
/// link that failed to resolve is never added to this list.
class _ResolvedManualLink {
  const _ResolvedManualLink({required this.url, this.thumbnailUrl});

  final String url;

  final String? thumbnailUrl;
}

class _EditorPreviewPlaceholder extends StatelessWidget {
  const _EditorPreviewPlaceholder({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 220,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(child: Icon(icon, size: 48)),
    );
  }
}

/// One depicted character's image as a circle: a local file from
/// the manual folder (see [StudioRepository.localManualFile] —
/// depicted images picked from a file are stored there, like the
/// manual works' own files) or a remote image URL.
class DepictedCharacterAvatar extends StatelessWidget {
  const DepictedCharacterAvatar({
    super.key,
    required this.repository,
    required this.character,
    this.radius = 24,
  });

  final StudioRepository repository;

  final DepictedCharacter character;

  final double radius;

  /// The image over the fallback, clipped to the same
  /// circle: while it loads the initial shows through, and a
  /// load failure leaves the initial visible. An Image widget
  /// with an errorBuilder is used on purpose — a
  /// CircleAvatar backgroundImage reports its load error to
  /// FlutterError even with onBackgroundImageError (the
  /// DecorationImage listener reports), so a dead avatar URL
  /// fails the test run; the errorBuilder suppresses the
  /// report and the fallback simply stays.
  Widget _circularImage(Widget image, Widget fallback) {
    final double diameter = radius * 2;
    return SizedBox(
      width: diameter,
      height: diameter,
      child: Stack(
        fit: StackFit.expand,
        children: [
          fallback,
          ClipOval(child: image),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final CharacterImage image = character.image;
    final Widget fallback = CircleAvatar(
      radius: radius,
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      foregroundColor: Theme.of(context).colorScheme.onPrimaryContainer,
      child: Text(
        character.name.isEmpty ? '?' : character.name[0].toUpperCase(),
      ),
    );
    if (image.isLocal) {
      return FutureBuilder<File?>(
        future: repository.localManualFile(image.path),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) return fallback;
          return _circularImage(
            Image.file(
              file,
              width: radius * 2,
              height: radius * 2,
              fit: BoxFit.cover,
              errorBuilder: (context, _, _) => const SizedBox.shrink(),
            ),
            fallback,
          );
        },
      );
    }
    if (image.path.isEmpty) return fallback;
    return _circularImage(
      Image.network(
        image.path,
        headers: mediaHttpHeaders(image.path),
        width: radius * 2,
        height: radius * 2,
        fit: BoxFit.cover,
        errorBuilder: (context, _, _) => const SizedBox.shrink(),
      ),
      fallback,
    );
  }
}

/// Picks one contact as a requester (or as a depicted
/// character's owner): a searchable list of all contacts. A
/// small local copy of the work editor's contact picker (that
/// one is private to works.dart) — same behaviour, same empty
/// state copy.
class _ContactPickerDialog extends StatefulWidget {
  const _ContactPickerDialog({required this.repository});

  final ContactRepository repository;

  @override
  State<_ContactPickerDialog> createState() => _ContactPickerDialogState();
}

class _ContactPickerDialogState extends State<_ContactPickerDialog> {
  late final Future<List<Contact>> _contactsFuture = widget.repository.all();

  String _query = '';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Pick a contact')),
      content: SizedBox(
        width: double.maxFinite,
        height: 420,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Search contacts',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<Contact>>(
                future: _contactsFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(context.tr('Could not load the contacts.')),
                    );
                  }
                  final String query = _query.trim().toLowerCase();
                  final List<Contact> contacts = (snapshot.data ?? const [])
                      .where(
                        (contact) =>
                            query.isEmpty ||
                            contact.name.toLowerCase().contains(query),
                      )
                      .toList();
                  if (contacts.isEmpty) {
                    return Center(
                      child: Text(
                        context.tr(
                          'No contacts match — add one from the Contact List, or close this and type any name.',
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    itemCount: contacts.length,
                    itemBuilder: (context, index) {
                      final Contact contact = contacts[index];
                      return ListTile(
                        leading: ContactAvatar(
                          contact: contact,
                          repository: widget.repository,
                        ),
                        title: Text(contact.name),
                        subtitle: Text(
                          '${contact.categoryLabel}'
                          '${contact.methodsSummary.isEmpty ? '' : ' • ${contact.methodsSummary}'}',
                        ),
                        onTap: () => Navigator.of(context).pop(contact),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    );
  }
}

/// Adds a depicted character from the saved ones: searches
/// [StudioRepository.allDepictedCharacters] (name or franchise,
/// limited to this work's kind) and returns the picked one.
class _SavedDepictedPickerDialog extends StatefulWidget {
  const _SavedDepictedPickerDialog({
    required this.repository,
    required this.kind,
    required this.excludeIds,
  });

  final StudioRepository repository;

  final DepictedCharacterKind kind;

  final Set<int> excludeIds;

  @override
  State<_SavedDepictedPickerDialog> createState() =>
      _SavedDepictedPickerDialogState();
}

class _SavedDepictedPickerDialogState
    extends State<_SavedDepictedPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Add from saved')),
      content: SizedBox(
        width: double.maxFinite,
        height: 420,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Search characters',
                prefixIcon: Icon(Icons.search),
                border: OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: FutureBuilder<List<DepictedCharacter>>(
                future: widget.repository.allDepictedCharacters(
                  query: _query,
                  kind: widget.kind,
                ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text(context.tr('Could not load the characters.')),
                    );
                  }
                  final List<DepictedCharacter> characters =
                      (snapshot.data ?? const [])
                          .where(
                            (character) =>
                                character.id == null ||
                                !widget.excludeIds.contains(character.id),
                          )
                          .toList();
                  if (characters.isEmpty) {
                    return Center(
                      child: Text(
                        context.tr(
                          'No saved characters match — create a new one instead.',
                        ),
                      ),
                    );
                  }
                  return ListView.builder(
                    itemCount: characters.length,
                    itemBuilder: (context, index) {
                      final DepictedCharacter character = characters[index];
                      return ListTile(
                        leading: DepictedCharacterAvatar(
                          repository: widget.repository,
                          character: character,
                          radius: 20,
                        ),
                        title: Text(character.name),
                        subtitle: Text(
                          character.franchise.isEmpty
                              ? character.kind.label
                              : '${character.franchise} • ${character.kind.label}',
                        ),
                        onTap: () => Navigator.of(context).pop(character),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
      ],
    );
  }
}

/// Creates a depicted character inline: name (required),
/// franchise (free text), image (REQUIRED — by file, or by URL /
/// post link resolved through the shared
/// [templateImageUrlForPaste] helper; a non-image, non-post URL
/// shows a visible error), and — for YCH only — the owner
/// contact. The character is saved at once (so it is reusable
/// even if the work editor is cancelled) and returned to the
/// editor, which links it to the work on save.
class _CreateDepictedDialog extends StatefulWidget {
  const _CreateDepictedDialog({
    required this.repository,
    required this.kind,
    required this.showOwnerPicker,
    this.linkResolver,
  });

  final StudioRepository repository;

  final DepictedCharacterKind kind;

  final bool showOwnerPicker;

  final PublicationLinkResolver? linkResolver;

  @override
  State<_CreateDepictedDialog> createState() => _CreateDepictedDialogState();
}

class _CreateDepictedDialogState extends State<_CreateDepictedDialog> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _franchiseController = TextEditingController();
  final TextEditingController _imageUrlController = TextEditingController();

  CharacterImage? _image;

  int? _ownerContactId;

  String? _ownerContactName;

  String? _error;

  bool _busy = false;

  /// The stored FurAffinity session cookies, for the resolutions
  /// that need them (see [furAffinitySessionCookie]); null when
  /// there is no FA session or the load fails.
  Future<String?> _faCookie() async {
    try {
      return await furAffinitySessionCookie(context);
    } on Object {
      return null;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _franchiseController.dispose();
    _imageUrlController.dispose();
    super.dispose();
  }

  Future<void> _pickImageFile() async {
    // A picker failure (no app to handle the pick, a denied
    // permission, a plugin error) shows an error instead of
    // silently leaving the dialog open — the reference editor
    // already does this, and the store below only catches its
    // own failures.
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick a character image',
        type: FileType.custom,
        allowedExtensions: studioImagePickerExtensions,
        // Same bytes fallback as the manual add: Android content
        // URIs can come back with no path, only bytes.
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Could not pick a file: $e');
      return;
    }
    final List<PlatformFile> picked = result?.files ?? [];
    if (picked.isEmpty || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final PlatformFile file = picked.first;
      final String stored;
      if (file.path != null) {
        stored = await widget.repository.storeLocalManualFile(
          File(file.path!),
          file.name,
        );
      } else if (file.bytes != null) {
        stored = await widget.repository.storeLocalManualFileBytes(
          file.bytes!,
          file.name,
        );
      } else {
        throw Exception('the picked file has no readable data');
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _image = CharacterImage.local(stored);
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not save that image ($e). Try another file.';
      });
    }
  }

  /// The picked character image as one grid tile: the image
  /// itself, the file name below, and a delete button that
  /// clears the pick — never a list row.
  Widget _characterImageTile() {
    final CharacterImage image = _image!;
    final Widget media;
    if (image.isLocal) {
      media = FutureBuilder<File?>(
        future: widget.repository.localManualFile(image.path),
        builder: (context, snapshot) {
          final File? file = snapshot.data;
          if (file == null) {
            return snapshot.connectionState == ConnectionState.waiting
                ? const Center(child: CircularProgressIndicator())
                : ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Center(
                      child: Icon(Icons.broken_image, size: 48),
                    ),
                  );
          }
          return Image.file(file, fit: BoxFit.cover);
        },
      );
    } else {
      media = Image.network(
        image.path,
        headers: mediaHttpHeaders(image.path),
        fit: BoxFit.cover,
        errorBuilder: (context, _, _) => ColoredBox(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          child: const Center(child: Icon(Icons.broken_image, size: 48)),
        ),
      );
    }
    return _AttachedFileTile(
      fileName: _characterImageFileName(image),
      image: media,
      deleteTooltip: 'Remove image',
      onDelete: _busy ? null : () => setState(() => _image = null),
    );
  }

  Future<void> _addImageUrl() async {
    final String url = _imageUrlController.text.trim();
    if (url.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final String stored = await templateImageUrlForPaste(
        url,
        furAffinityCookie: await _faCookie(),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _image = CharacterImage.url(stored);
        _imageUrlController.clear();
      });
    } on TemplateImageUrlException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e.message;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Could not add that image ($e).';
      });
    }
  }

  Future<void> _pickOwner() async {
    final Contact? contact = await showDialog<Contact>(
      context: context,
      builder: (context) => _ContactPickerDialog(
        repository: ContactRepository(
          database: context.read<AppStorage>().sqlite,
        ),
      ),
    );
    if (contact == null || !mounted) return;
    setState(() {
      _ownerContactId = contact.id;
      _ownerContactName = contact.name;
    });
  }

  Future<void> _save() async {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the character a name.');
      return;
    }
    final CharacterImage? image = _image;
    if (image == null) {
      setState(() => _error = 'Add an image for the character.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final int id = await widget.repository.insertDepictedCharacter(
      DepictedCharacter(
        name: name,
        franchise: _franchiseController.text.trim(),
        image: image,
        ownerContactId: _ownerContactId,
        kind: widget.kind,
      ),
    );
    if (!mounted) return;
    Navigator.of(context).pop(
      DepictedCharacter(
        id: id,
        name: name,
        franchise: _franchiseController.text.trim(),
        image: image,
        ownerContactId: _ownerContactId,
        kind: widget.kind,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('New character')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Name *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _franchiseController,
              decoration: InputDecoration(
                labelText: 'Franchise',
                hintText: context.tr('e.g. My Little Pony'),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('Image *'),
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            if (_image != null)
              // No GridView here: AlertDialog measures its content
              // intrinsically, and a shrink-wrapping viewport
              // cannot answer intrinsic dimensions — it throws
              // ("RenderShrinkWrappingViewport does not support
              // returning intrinsic dimensions") and leaves the
              // tree corrupted, which then trips Focus-scope
              // assertions in this and later tests. The tile gets
              // a fixed height instead — same tile, same look.
              SizedBox(height: 200, child: _characterImageTile()),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _imageUrlController,
                    decoration: const InputDecoration(
                      labelText: 'Image or post URL',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: TextInputType.url,
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _busy ? null : _addImageUrl,
                  child: Text(context.tr('Add')),
                ),
              ],
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickImageFile,
              icon: const Icon(Icons.file_open),
              label: Text(context.tr('Pick a file')),
            ),
            if (widget.showOwnerPicker) ...[
              const SizedBox(height: 16),
              Text(
                context.tr('Owner'),
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _pickOwner,
                icon: const Icon(Icons.person),
                label: Text(
                  _ownerContactName == null
                      ? 'Pick the owner contact'
                      : 'Owner: $_ownerContactName',
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_busy) ...[
              const SizedBox(height: 16),
              const LinearProgressIndicator(),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(context.tr('Cancel')),
        ),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(context.tr('Save')),
        ),
      ],
    );
  }
}

/// The file name shown under a depicted character's image: the
/// stored file name for a local pick, the URL's last segment for
/// a remote image.
String _characterImageFileName(CharacterImage image) {
  if (image.isLocal) return image.path;
  final String last = Uri.tryParse(image.path)?.pathSegments.lastOrNull ?? '';
  return last.isEmpty ? image.path : last;
}

/// One attached file in an editor, drawn as a grid tile: the
/// image (or icon) fills the tile, the file name sits below it,
/// and a delete button in the corner removes the file from the
/// form. The reference editor uses the same shape for its
/// attached files.
class _AttachedFileTile extends StatelessWidget {
  const _AttachedFileTile({
    required this.fileName,
    required this.image,
    required this.onDelete,
    this.deleteTooltip = 'Remove file',
  });

  final String fileName;

  final Widget image;

  final VoidCallback? onDelete;

  final String deleteTooltip;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              image,
              Positioned(
                top: 4,
                right: 4,
                child: Material(
                  color: Theme.of(context).colorScheme.surface.withAlpha(200),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: onDelete,
                    child: Tooltip(
                      message: deleteTooltip,
                      child: Padding(
                        padding: const EdgeInsets.all(6),
                        child: Icon(
                          Icons.delete,
                          size: 20,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Text(
          fileName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
