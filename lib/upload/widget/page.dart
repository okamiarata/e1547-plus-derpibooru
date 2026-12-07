import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/upload/upload.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

enum _TargetStatus { pending, uploading, done, failed, cancelled }

class _TargetUpload {
  _TargetUpload({required this.status});

  _TargetStatus status;
  double? progress;
  Uri? resultUrl;
  Uri? duplicateUrl;
  String? error;
  CancelToken? cancelToken;
}

/// Uploads one image to Philomena sites (Derpibooru, Tantabus,
/// Furbooru), Danbooru sites (e621, e926, blep.art), FurAffinity
/// and Bluesky, by hand. Every account appears under "Upload to":
/// one that cannot upload (Pixiv, DeviantArt, a guest Bluesky, a
/// Furbooru without API key, …) shows disabled with the reason
/// instead of silently missing (see [uploadTargetGuard]).
///
/// Manual uploads only, one file at a time: pick a file, fill in the
/// tags, description and sources, choose which of your accounts to
/// post to, review, then tap Upload. Philomena asks that automated
/// tools never use the upload endpoint, so there is no auto-posting
/// here. The form can be saved as a draft (Save draft) or scheduled
/// (Schedule): a scheduled draft only stores a time — nothing runs
/// in the background — and the page surfaces due drafts when it
/// opens so the user sends them by hand.
///
/// When opened with [work] (the Finished page's Submit picker),
/// the title, tags and description are pre-filled from that
/// finished work; the file is still picked by hand, and after a
/// successful upload the work is marked published with the post
/// URL for each target that succeeded.
class UploadPage extends StatefulWidget {
  const UploadPage({super.key, this.work});

  /// Finished work this upload is for, or null for a free upload.
  final StudioWork? work;

  @override
  State<UploadPage> createState() => _UploadPageState();
}

class _UploadPageState extends State<UploadPage> {
  PlatformFile? _file;
  String _rating = philomenaUploadRatings.first;
  bool _anonymous = false;
  bool _uploading = false;

  // FurAffinity-only fields (shown when an FA target is selected):
  // FA has a title (max 60 chars) and a metadata form the other
  // sites do not.
  String _faCategory = '1';
  String _faTheme = '1';
  String _faSpecies = '1';
  String _faGender = '0';
  bool _faScrap = false;
  bool _faLockComments = false;
  final Set<String> _faFolderIds = {};
  List<FurAffinityFolder> _faFolders = [];
  bool _faFoldersLoading = false;
  int? _faFoldersIdentityId;

  final TextEditingController _tagsController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _sourcesController = TextEditingController();
  final TextEditingController _titleController = TextEditingController();

  final Set<int> _selectedTargets = {};
  final Map<int, _TargetUpload> _targets = {};
  List<String> _formErrors = [];
  bool _cancellingAll = false;

  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  /// Finished work this upload is for: the page's work parameter,
  /// or the work a loaded draft links to.
  StudioWork? _linkedWork;

  /// Id of the draft currently loaded into the form, or null when
  /// the form is a fresh upload — saving updates it instead of
  /// creating a duplicate.
  int? _loadedDraftId;

  /// Stored file name of the loaded draft in `studio_drafts/`, or
  /// null when the loaded draft has no file.
  String? _loadedDraftFileName;

  /// Schedule of the loaded draft, or null for a plain draft.
  DateTime? _scheduledAt;

  /// True when a loaded draft's file is gone — the metadata still
  /// loads, and the user picks a file again.
  bool _draftFileMissing = false;

  late Future<List<UploadDraft>> _draftsFuture = _repository.allDrafts();
  late Future<List<UploadDraft>> _dueFuture = _repository.dueDrafts();

  @override
  void initState() {
    super.initState();
    _linkedWork = widget.work;
    // Submit picker: pre-fill from the finished work. The file is
    // still picked by hand — the work has no file.
    final StudioWork? work = widget.work;
    if (work != null) {
      _titleController.text = work.title;
      _tagsController.text = work.tags.join(' ');
      _descriptionController.text = work.description;
    }
  }

  @override
  void dispose() {
    for (final _TargetUpload target in _targets.values) {
      target.cancelToken?.cancel();
    }
    _tagsController.dispose();
    _descriptionController.dispose();
    _sourcesController.dispose();
    _titleController.dispose();
    super.dispose();
  }

  /// Whether any of [targets] is a FurAffinity account.
  bool _hasFurAffinityTarget(List<Identity> targets) =>
      targets.any((target) => isFurAffinityHost(target.host));

  List<Identity> _eligibleTargets(List<Identity> identities) =>
      identities.where(isEligibleUploadTarget).toList();

  /// Whether any of [targets] is a Bluesky account.
  bool _hasBlueskyTarget(List<Identity> targets) =>
      targets.any((target) => isBlueskyHost(target.host));

  /// An upload client for [target] whose refreshed Bluesky tokens
  /// persist back to the stored account. The current account goes
  /// through `replaceSilently` (a notified replace would rebuild
  /// the whole client mid-upload); any other account is written
  /// straight to storage.
  UploadClient _uploadClientFor(Identity target) {
    final IdentityClient identities = context.read<IdentityClient>();
    return UploadClient.forIdentity(
      target,
      onHeadersChanged: (headers) {
        final Identity updated = target.copyWith(headers: headers);
        if (identities.identity.id == target.id) {
          unawaited(identities.replaceSilently(updated));
        } else {
          unawaited(identities.replace(updated));
        }
      },
    );
  }

  /// Loads the selected FurAffinity account's folders for the
  /// form, once per account. A failed fetch just leaves the folder
  /// list empty (root gallery) — see `fetchFurAffinityFolders`.
  Future<void> _loadFurAffinityFolders(Identity identity) async {
    if (_faFoldersLoading || _faFoldersIdentityId == identity.id) return;
    setState(() {
      _faFoldersLoading = true;
      _faFoldersIdentityId = identity.id;
    });
    final List<FurAffinityFolder> folders = await _uploadClientFor(
      identity,
    ).fetchFurAffinityFolders();
    if (!mounted) return;
    setState(() {
      _faFolders = folders;
      _faFoldersLoading = false;
    });
  }

  Future<void> _pickFile() async {
    // On Android the picker can return a content URI it cannot
    // resolve to a path (PlatformFile.path == null, e.g. picking
    // from Google Photos): withData keeps the bytes so the file
    // still uploads and saves instead of being silently dropped
    // (same fix as the reference picker).
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick an image to upload',
        type: FileType.custom,
        // The union of both families' accepted types; each target
        // validates the file against its own limits before sending.
        allowedExtensions: {
          ...philomenaUploadAllowedExtensions,
          ...danbooruUploadAllowedExtensions,
        }.toList(),
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formErrors = ['Could not pick a file: $e']);
      return;
    }
    final List<PlatformFile> picked = result?.files ?? <PlatformFile>[];
    if (picked.isEmpty) return;
    final PlatformFile file = picked.single;
    if (!mounted) return;
    if (file.path == null && file.bytes == null) {
      setState(
        () => _formErrors = [
          'That file could not be read. Try another file or another app.',
        ],
      );
      return;
    }
    setState(() {
      _file = file;
      _formErrors = [];
      _draftFileMissing = false;
      // FurAffinity needs a title: prefill it from the file name
      // (without the extension) when the field is still empty.
      if (_titleController.text.isEmpty) {
        final String name = file.name.split('.').first;
        _titleController.text = name.length > furAffinityUploadMaxTitleLength
            ? name.substring(0, furAffinityUploadMaxTitleLength)
            : name;
      }
    });
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Back from the Upload page: pop when opened from another page
  /// (Finished / work detail); from the drawer the page is the
  /// only route — nothing to pop — so back goes home instead.
  void _goBack() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      resetNavigatorTo(Navigator.of(context), '/');
    }
  }

  void _refreshDrafts() {
    if (!mounted) return;
    setState(() {
      _draftsFuture = _repository.allDrafts();
      _dueFuture = _repository.dueDrafts();
    });
  }

  /// The form's contents as draft data. The stored file name comes
  /// from [storedFileName]; the schedule is the loaded draft's
  /// unless [scheduledAt] overrides it ([clearSchedule] drops it).
  UploadFormData _formData({
    String? storedFileName,
    DateTime? scheduledAt,
    bool clearSchedule = false,
  }) {
    final String title = _titleController.text.trim();
    return UploadFormData(
      draftId: _loadedDraftId,
      title: title.isNotEmpty
          ? title
          : (_file?.name.split('.').first ?? 'Untitled draft'),
      fileName: storedFileName,
      tags: parsePhilomenaUploadTags(_tagsController.text),
      rating: _rating,
      description: _descriptionController.text.trim(),
      sources: parsePhilomenaUploadSources(_sourcesController.text),
      targetIds: _selectedTargets.toList(),
      anonymous: _anonymous,
      faCategory: _faCategory,
      faTheme: _faTheme,
      faSpecies: _faSpecies,
      faGender: _faGender,
      faScrap: _faScrap,
      faLockComments: _faLockComments,
      faFolderIds: _faFolderIds.toList(),
      workId: _linkedWork?.id,
      scheduledAt: clearSchedule ? null : (scheduledAt ?? _scheduledAt),
    );
  }

  /// Saves the current form as a draft (insert, or update when a
  /// draft is loaded). The picked file is copied into the drafts
  /// folder at save time; only its stored name goes on the draft.
  /// A loaded draft's unchanged file is reused, not re-copied; a
  /// replaced or removed file drops the old copy.
  /// Stores the picked file in the drafts folder and returns the
  /// stored name. A path-less pick (Android content URI, e.g.
  /// Google Photos) has no file to copy: its withData bytes are
  /// staged through a temp file first, so the existing File-based
  /// store still does the copy.
  Future<String> _storePickedDraftFile(PlatformFile file) async {
    if (file.path != null) {
      return _repository.storeLocalDraftFile(File(file.path!), file.name);
    }
    final Directory tempDir = await Directory.systemTemp.createTemp(
      'upload_draft_',
    );
    try {
      final File tempFile = File('${tempDir.path}/upload_draft_file');
      await tempFile.writeAsBytes(file.bytes!);
      final String stored = await _repository.storeLocalDraftFile(
        tempFile,
        file.name,
      );
      return stored;
    } finally {
      await tempDir.delete(recursive: true);
    }
  }

  Future<void> _saveDraft({
    DateTime? scheduledAt,
    bool clearSchedule = false,
  }) async {
    final PlatformFile? file = _file;
    String? storedFileName = _loadedDraftFileName;
    if (file != null && (file.path != null || file.bytes != null)) {
      final String path = file.path ?? '';
      final bool isStoredCopy =
          file.path != null &&
          storedFileName != null &&
          path.endsWith(storedFileName);
      if (!isStoredCopy) {
        final String? oldFileName = storedFileName;
        storedFileName = await _storePickedDraftFile(file);
        if (oldFileName != null && oldFileName != storedFileName) {
          await _repository.deleteLocalDraftFile(oldFileName);
        }
      }
    } else if (file == null && storedFileName != null) {
      await _repository.deleteLocalDraftFile(storedFileName);
      storedFileName = null;
    }
    final UploadDraft draft = draftFromFormData(
      _formData(
        storedFileName: storedFileName,
        scheduledAt: scheduledAt,
        clearSchedule: clearSchedule,
      ),
    );
    final int? loadedId = _loadedDraftId;
    if (loadedId != null) {
      await _repository.updateDraft(draft);
    } else {
      final int id = await _repository.insertDraft(draft);
      if (!mounted) return;
      setState(() => _loadedDraftId = id);
    }
    if (!mounted) return;
    setState(() {
      _loadedDraftFileName = storedFileName;
      _scheduledAt = draft.scheduledAt;
      _draftFileMissing = false;
    });
    _refreshDrafts();
    final DateTime? scheduled = draft.scheduledAt;
    _snack(
      scheduled != null
          ? 'Scheduled for ${DateFormatting.dateTime(scheduled)}.'
          : 'Draft saved.',
    );
  }

  /// Date picker + time picker for a schedule (same pattern as the
  /// Tasks reminder picker). Null when the user backs out of
  /// either picker.
  Future<DateTime?> _pickScheduleTime() async {
    final DateTime now = DateTime.now();
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: _scheduledAt ?? now,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !mounted) return null;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduledAt ?? now),
    );
    if (time == null || !mounted) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  /// Picks a date/time and saves the form as a scheduled draft.
  Future<void> _scheduleDraft() async {
    final DateTime? scheduledAt = await _pickScheduleTime();
    if (scheduledAt == null) return;
    await _saveDraft(scheduledAt: scheduledAt);
  }

  /// Loads a draft back into the form. The file is restored from
  /// the drafts folder; when it is gone the metadata still loads
  /// and the user picks a file again.
  Future<void> _loadDraft(UploadDraft draft, List<Identity> eligible) async {
    PlatformFile? file;
    bool missing = false;
    final String? fileName = draft.fileName;
    if (fileName != null) {
      final File? local = await _repository.localDraftFile(fileName);
      if (local != null) {
        file = PlatformFile(
          name: fileName,
          path: local.path,
          size: await local.length(),
        );
      } else {
        missing = true;
      }
    }
    StudioWork? linkedWork;
    final int? workId = draft.workId;
    if (workId != null) {
      linkedWork = await _repository.getWork(workId);
    }
    if (!mounted) return;
    final UploadFormData data = formDataFromDraft(draft);
    setState(() {
      _loadedDraftId = draft.id;
      _loadedDraftFileName = draft.fileName;
      _scheduledAt = draft.scheduledAt;
      _linkedWork = linkedWork;
      _draftFileMissing = missing;
      _file = file;
      _titleController.text = data.title;
      _tagsController.text = data.tags.join(' ');
      _descriptionController.text = data.description;
      _sourcesController.text = data.sources.join('\n');
      _rating = philomenaUploadRatings.contains(data.rating)
          ? data.rating
          : philomenaUploadRatings.first;
      _anonymous = data.anonymous;
      _faCategory = data.faCategory.isNotEmpty ? data.faCategory : '1';
      _faTheme = data.faTheme.isNotEmpty ? data.faTheme : '1';
      _faSpecies = data.faSpecies.isNotEmpty ? data.faSpecies : '1';
      _faGender = data.faGender.isNotEmpty ? data.faGender : '0';
      _faScrap = data.faScrap;
      _faLockComments = data.faLockComments;
      _faFolderIds
        ..clear()
        ..addAll(data.faFolderIds);
      _selectedTargets
        ..clear()
        ..addAll(data.targetIds);
      _targets.clear();
      _formErrors = [];
    });
    // Load the FA folders for a selected FA target, so the folder
    // picker is ready (the checkbox tap normally does this).
    for (final Identity identity in eligible) {
      if (_selectedTargets.contains(identity.id) &&
          isFurAffinityHost(identity.host)) {
        unawaited(_loadFurAffinityFolders(identity));
        break;
      }
    }
    if (missing) {
      _snack('Original file missing — pick a file again.');
    }
  }

  Future<void> _deleteDraft(UploadDraft draft) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${draftDisplayTitle(draft)}?'),
        content: const Text(
          'This deletes the draft and its saved file. '
          'This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _repository.deleteDraft(draft.id!);
    if (!mounted) return;
    if (_loadedDraftId == draft.id) {
      setState(() {
        _loadedDraftId = null;
        _loadedDraftFileName = null;
        _scheduledAt = null;
        _draftFileMissing = false;
      });
    }
    _refreshDrafts();
    _snack('Draft deleted.');
  }

  /// Drops a draft's schedule, keeping it as a plain draft.
  Future<void> _cancelSchedule(UploadDraft draft) async {
    await _repository.updateDraft(unscheduleDraft(draft));
    if (!mounted) return;
    if (_loadedDraftId == draft.id) {
      setState(() => _scheduledAt = null);
    }
    _refreshDrafts();
    _snack('Schedule cancelled — kept as a draft.');
  }

  /// Picks a new date/time for a scheduled draft, without loading
  /// it into the form.
  Future<void> _rescheduleDraft(UploadDraft draft) async {
    final DateTime now = DateTime.now();
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: draft.scheduledAt ?? now,
      firstDate: now,
      lastDate: DateTime(now.year + 5),
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(draft.scheduledAt ?? now),
    );
    if (time == null || !mounted) return;
    final DateTime scheduledAt = DateTime(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    );
    await _repository.updateDraft(draft.copyWith(scheduledAt: scheduledAt));
    if (!mounted) return;
    if (_loadedDraftId == draft.id) {
      setState(() => _scheduledAt = scheduledAt);
    }
    _refreshDrafts();
    _snack('Rescheduled for ${DateFormatting.dateTime(scheduledAt)}.');
  }

  /// Loads a due draft into the form and starts its upload right
  /// away, on the draft's selected targets.
  Future<void> _uploadNow(UploadDraft draft, List<Identity> eligible) async {
    await _loadDraft(draft, eligible);
    if (!mounted) return;
    if (_file == null) {
      _snack('Pick a file first.');
      return;
    }
    final List<Identity> targets = eligible
        .where((identity) => _selectedTargets.contains(identity.id))
        .toList();
    if (targets.isEmpty) {
      _snack('Choose at least one site to upload to.');
      return;
    }
    await _upload(targets);
  }

  Future<MultipartFile> _multipartFile() async {
    final PlatformFile file = _file!;
    if (file.path != null) {
      return MultipartFile.fromFile(file.path!, filename: file.name);
    }
    return MultipartFile.fromBytes(file.bytes ?? <int>[], filename: file.name);
  }

  List<String> _tagsWithRating() => philomenaUploadTagsWithRating(
    parsePhilomenaUploadTags(_tagsController.text),
    _rating,
  );

  Future<void> _upload(List<Identity> targets) async {
    final PlatformFile? file = _file;
    final List<String> errors = [];
    final bool hasPhilomena = targets.any(
      (target) => isPhilomenaHost(target.host),
    );
    final bool hasDanbooru = targets.any(
      (target) => isDanbooruUploadHost(target.host),
    );
    final bool hasFurAffinity = _hasFurAffinityTarget(targets);
    final bool hasBluesky = _hasBlueskyTarget(targets);
    if (file == null) {
      errors.add('Pick a file first.');
    } else {
      // The file only needs to be valid for at least one selected
      // target; each target re-validates it before its own upload,
      // so a file one site rejects (say, an MP4 for Derpibooru)
      // still reaches the sites that accept it.
      final String? philomenaFileError = hasPhilomena
          ? validatePhilomenaUploadFile(
              fileName: file.name,
              fileSize: file.size,
            )
          : null;
      final String? danbooruFileError = hasDanbooru
          ? validateDanbooruUploadFile(fileName: file.name, fileSize: file.size)
          : null;
      final String? furAffinityFileError = hasFurAffinity
          ? validateFurAffinityUploadFile(
              fileName: file.name,
              fileSize: file.size,
            )
          : null;
      final String? blueskyFileError = hasBluesky
          ? validateBlueskyUploadFile(fileName: file.name, fileSize: file.size)
          : null;
      // The file is blocked at the form only when every selected
      // family rejects it; each target re-validates it before its
      // own upload, so a file one site rejects (say, an MP4 for
      // Derpibooru) still reaches the sites that accept it.
      final List<String> fileErrors = [
        if (philomenaFileError != null) philomenaFileError,
        if (danbooruFileError != null) danbooruFileError,
        if (furAffinityFileError != null) furAffinityFileError,
        if (blueskyFileError != null) blueskyFileError,
      ];
      final int selectedFamilies = [
        hasPhilomena,
        hasDanbooru,
        hasFurAffinity,
        hasBluesky,
      ].where((selected) => selected).length;
      if (selectedFamilies > 0 && fileErrors.length == selectedFamilies) {
        errors.addAll(fileErrors);
      }
    }
    if (targets.isEmpty) {
      errors.add('Choose at least one site to upload to.');
    }
    if (hasDanbooru &&
        targets.any((target) => isE926Host(target.host)) &&
        _rating != 'safe') {
      errors.add('e926 only allows safe uploads: choose Safe to upload there.');
    }
    final List<String> tags = _tagsWithRating();
    if (hasPhilomena) {
      final String? tagsError = validatePhilomenaUploadTags(tags);
      if (tagsError != null) errors.add(tagsError);
    }
    if (hasDanbooru) {
      final List<String> danbooruTags = _danbooruTags();
      final String? tagsError = validateDanbooruUploadTags(danbooruTags);
      if (tagsError != null) errors.add(tagsError);
    }
    if (hasFurAffinity) {
      final String? titleError = validateFurAffinityUploadTitle(
        _titleController.text,
      );
      if (titleError != null) errors.add(titleError);
      final String? keywordsError = validateFurAffinityUploadKeywords(
        _faKeywords(),
      );
      if (keywordsError != null) errors.add(keywordsError);
    }
    if (errors.isNotEmpty) {
      setState(() => _formErrors = errors);
      return;
    }

    final List<String> sources = parsePhilomenaUploadSources(
      _sourcesController.text,
    );
    final String description = _descriptionController.text.trim();
    _cancellingAll = false;
    setState(() {
      _formErrors = [];
      _uploading = true;
      for (final Identity target in targets) {
        _targets[target.id] = _TargetUpload(status: _TargetStatus.pending);
      }
    });
    // Uploads run one target after another, at least 5 seconds
    // apart: Philomena allows one upload every 5 seconds, and
    // blep.art caps at 2 requests per second, so the same spacing
    // keeps both happy. (e621 allows new uploaders only one post
    // per minute until their first post is approved — that one is
    // not waited out here; the site's 422 answer says so when it
    // happens.) FurAffinity additionally flood-protects uploads,
    // so FA targets are at least 70 seconds apart (PostyBirb's
    // minimum post wait interval for the site).
    DateTime? lastUploadStarted;
    DateTime? lastFurAffinityUploadStarted;
    for (final Identity target in targets) {
      if (_cancellingAll || !mounted) break;
      final _TargetUpload state = _targets[target.id]!;
      // A target cancelled while it was still waiting must not be
      // uploaded when its turn comes.
      if (state.status == _TargetStatus.cancelled) continue;
      if (lastUploadStarted != null) {
        final Duration waited = DateTime.now().difference(lastUploadStarted);
        if (waited < const Duration(seconds: 5)) {
          await Future.delayed(const Duration(seconds: 5) - waited);
        }
        if (_cancellingAll || !mounted) break;
        if (state.status == _TargetStatus.cancelled) continue;
      }
      if (isFurAffinityHost(target.host) &&
          lastFurAffinityUploadStarted != null) {
        final Duration sinceFa = DateTime.now().difference(
          lastFurAffinityUploadStarted,
        );
        if (sinceFa < const Duration(seconds: 70)) {
          await Future.delayed(const Duration(seconds: 70) - sinceFa);
        }
        if (_cancellingAll || !mounted) break;
        if (state.status == _TargetStatus.cancelled) continue;
      }
      lastUploadStarted = DateTime.now();
      if (isFurAffinityHost(target.host)) {
        lastFurAffinityUploadStarted = lastUploadStarted;
      }
      final CancelToken token = CancelToken();
      setState(() {
        state.status = _TargetStatus.uploading;
        state.progress = 0;
        state.cancelToken = token;
      });
      try {
        if (isPhilomenaHost(target.host)) {
          final PhilomenaUploadResult result = await _uploadClientFor(target)
              .uploadPhilomena(
                file: await _multipartFile(),
                tags: tags,
                description: description,
                sources: sources,
                anonymous: _anonymous,
                onSendProgress: (int sent, int total) {
                  if (!mounted || total <= 0) return;
                  setState(() => state.progress = sent / total);
                },
                cancelToken: token,
              );
          if (!mounted) return;
          setState(() {
            state.status = _TargetStatus.done;
            state.progress = 1;
            state.resultUrl = result.url;
          });
        } else if (isDanbooruUploadHost(target.host)) {
          // Danbooru-family target: re-validate the file for this
          // site (a file valid for another selected target may not
          // be valid here) instead of failing the whole batch.
          final String? fileError = validateDanbooruUploadFile(
            fileName: file!.name,
            fileSize: file.size,
          );
          if (fileError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError;
            });
            continue;
          }
          final DanbooruUploadResult result = await _uploadClientFor(target)
              .uploadDanbooru(
                file: await _multipartFile(),
                tags: _danbooruTags(),
                rating: danbooruRatingLetter(_rating),
                description: description,
                sources: sources,
                onSendProgress: (int sent, int total) {
                  if (!mounted || total <= 0) return;
                  setState(() => state.progress = sent / total);
                },
                cancelToken: token,
              );
          if (!mounted) return;
          setState(() {
            state.status = _TargetStatus.done;
            state.progress = 1;
            state.resultUrl = result.url;
          });
        } else if (isFurAffinityHost(target.host)) {
          // FurAffinity target: re-validate the file for this site
          // (10 MB, images only) instead of failing the batch.
          final String? fileError = validateFurAffinityUploadFile(
            fileName: file!.name,
            fileSize: file.size,
          );
          if (fileError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError;
            });
            continue;
          }
          final FurAffinityUploadResult result = await _uploadClientFor(target)
              .uploadFurAffinity(
                file: await _multipartFile(),
                title: _titleController.text,
                keywords: _faKeywords(),
                rating: furAffinityRatingValue(_rating),
                description: description,
                category: _faCategory,
                theme: _faTheme,
                species: _faSpecies,
                gender: _faGender,
                folderIds: _faFolderIds.toList(),
                scrap: _faScrap,
                lockComments: _faLockComments,
                onSendProgress: (int sent, int total) {
                  if (!mounted || total <= 0) return;
                  setState(() => state.progress = sent / total);
                },
                cancelToken: token,
              );
          if (!mounted) return;
          setState(() {
            state.status = _TargetStatus.done;
            state.progress = 1;
            state.resultUrl = result.url;
          });
        } else if (isBlueskyHost(target.host)) {
          // Bluesky target: re-validate the file (1 MB image cap)
          // and the post text (300 characters) for this site
          // instead of failing the whole batch.
          final String? fileError = validateBlueskyUploadFile(
            fileName: file!.name,
            fileSize: file.size,
          );
          final List<String> blueskyTags = _danbooruTags();
          final String text = blueskyUploadText(
            description: description,
            tags: blueskyTags,
            sources: sources,
          );
          final String? textError = validateBlueskyUploadText(text);
          if (fileError != null || textError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError ?? textError;
            });
            continue;
          }
          final List<int> bytes =
              file.bytes ?? await File(file.path!).readAsBytes();
          final BlueskyUploadResult result = await _uploadClientFor(target)
              .uploadBluesky(
                bytes: bytes,
                fileName: file.name,
                text: text,
                tags: blueskyTags,
                ratingWord: _rating,
                altText: _titleController.text.trim().isNotEmpty
                    ? _titleController.text.trim()
                    : description,
                onSendProgress: (int sent, int total) {
                  if (!mounted || total <= 0) return;
                  setState(() => state.progress = sent / total);
                },
                cancelToken: token,
              );
          if (!mounted) return;
          setState(() {
            state.status = _TargetStatus.done;
            state.progress = 1;
            state.resultUrl = result.url;
          });
        } else if (isDeviantArtHost(target.host)) {
          // DeviantArt target: Sta.sh submit + publish with the
          // OAuth session (stash scope; the guard already kept
          // read-only sign-ins unselectable).
          final String? fileError = validateDeviantArtUploadFile(
            fileName: file!.name,
            fileSize: file.size,
          );
          if (fileError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError;
            });
            continue;
          }
          final DeviantArtUploadResult result = await _uploadClientFor(target)
              .uploadDeviantArt(
                file: await _multipartFile(),
                fileName: file.name,
                title: _titleController.text,
                description: description,
                tags: _danbooruTags(),
                sources: sources,
                ratingWord: _rating,
                onSendProgress: (int sent, int total) {
                  if (!mounted || total <= 0) return;
                  setState(() => state.progress = sent / total);
                },
                cancelToken: token,
              );
          if (!mounted) return;
          setState(() {
            state.status = _TargetStatus.done;
            state.progress = 1;
            state.resultUrl = Uri.tryParse(result.url);
          });
        } else {
          throw UnsupportedError(
            'Uploads are not supported on ${target.host}.',
          );
        }
      } on DioException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = CancelToken.isCancel(e)
              ? _TargetStatus.cancelled
              : _TargetStatus.failed;
          state.error = CancelToken.isCancel(e) ? 'Cancelled.' : e.message;
        });
      } on PhilomenaUploadException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.message;
        });
      } on DanbooruUploadException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.message;
          state.duplicateUrl = e.duplicateUrl;
        });
      } on DeviantArtUploadException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.message;
        });
      } on BlueskyUploadException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.message;
        });
      } on FurAffinityUploadException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.message;
        });
      } on Object catch (e) {
        // Anything else (including the client's UnsupportedError for a
        // host that stopped being an upload target) fails this target
        // only.
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.toString();
        });
      }
    }
    // Post-success: mark the linked finished work published and
    // drop the uploaded draft. Only this batch's targets count —
    // `_targets` still holds earlier batches' results.
    final Set<int> batchIds = targets.map((target) => target.id).toSet();
    final List<Uri> succeededUrls = [
      for (final MapEntry<int, _TargetUpload> entry in _targets.entries)
        if (batchIds.contains(entry.key) &&
            entry.value.status == _TargetStatus.done &&
            entry.value.resultUrl != null)
          entry.value.resultUrl!,
    ];
    if (succeededUrls.isNotEmpty && mounted) {
      final StudioWork? linked = _linkedWork;
      if (linked != null && linked.id != null) {
        // Re-fetch before each mark: markWorkPublished appends to
        // the passed work's URLs, so a stale copy would drop the
        // previous target's URL.
        for (final Uri url in succeededUrls) {
          final StudioWork fresh =
              await _repository.getWork(linked.id!) ?? linked;
          await _repository.markWorkPublished(fresh, url.toString());
          if (!mounted) return;
        }
        final StudioWork? refreshed = await _repository.getWork(linked.id!);
        if (mounted && refreshed != null) {
          setState(() => _linkedWork = refreshed);
        }
      }
      // A one-shot draft (saved or scheduled) is deleted once it
      // has been uploaded; the user can save the form again for
      // another round.
      final int? draftId = _loadedDraftId;
      if (draftId != null) {
        await _repository.deleteDraft(draftId);
        if (!mounted) return;
        setState(() {
          _loadedDraftId = null;
          _loadedDraftFileName = null;
          _scheduledAt = null;
          _draftFileMissing = false;
        });
        _refreshDrafts();
        _snack(
          linked != null
              ? 'Uploaded — work marked published, draft deleted.'
              : 'Uploaded — draft deleted.',
        );
      } else if (linked != null) {
        _snack('Uploaded — work marked published.');
      }
    }
    if (mounted) setState(() => _uploading = false);
  }

  /// The form's tags as Danbooru tags: underscores kept, Philomena
  /// rating words stripped (the rating travels separately).
  List<String> _danbooruTags() => danbooruUploadTagsWithoutRating(
    parseDanbooruUploadTags(_tagsController.text),
  );

  /// The form's tags as FurAffinity keywords: underscores kept,
  /// Philomena rating words stripped (the rating travels
  /// separately as the finalize `rating` value).
  List<String> _faKeywords() => danbooruUploadTagsWithoutRating(
    parseFurAffinityUploadKeywords(_tagsController.text),
  );

  void _cancelTarget(Identity target) {
    final _TargetUpload? state = _targets[target.id];
    if (state == null) return;
    if (state.status == _TargetStatus.uploading) {
      state.cancelToken?.cancel();
    } else if (state.status == _TargetStatus.pending) {
      setState(() => state.status = _TargetStatus.cancelled);
    }
  }

  void _cancelAll() {
    _cancellingAll = true;
    for (final _TargetUpload state in _targets.values) {
      if (state.status == _TargetStatus.uploading) {
        state.cancelToken?.cancel();
      } else if (state.status == _TargetStatus.pending) {
        state.status = _TargetStatus.cancelled;
      }
    }
    setState(() {});
  }

  /// Banner shown when the page was opened from the Finished
  /// page's Submit picker.
  Widget _workBanner() {
    final StudioWork work = widget.work!;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.cloud_upload),
        title: Text('Submitting “${work.title}”'),
        subtitle: const Text(
          'Title, tags and description were filled in from the '
          'finished work. Pick the file by hand — after a '
          'successful upload the work is marked published with '
          'the post link.',
        ),
      ),
    );
  }

  /// "Scheduled uploads due" card, shown at the top when drafts
  /// whose time has come exist. Scheduling is in-app only: nothing
  /// uploads by itself — the user sends each due draft by hand
  /// from here.
  Widget _dueDraftsCard(List<Identity> eligible) {
    return FutureBuilder<List<UploadDraft>>(
      future: _dueFuture,
      builder: (context, snapshot) {
        final List<UploadDraft> due = snapshot.data == null
            ? []
            : dueDraftsIn(snapshot.data!, DateTime.now());
        if (due.isEmpty) return const SizedBox.shrink();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ListTile(
                  leading: Icon(Icons.schedule),
                  title: Text('Scheduled uploads due'),
                  subtitle: Text(
                    'Scheduled uploads do not run by themselves — '
                    'send each one by hand from here.',
                  ),
                ),
                for (final UploadDraft draft in due)
                  ListTile(
                    title: Text(draftDisplayTitle(draft)),
                    subtitle: Text(
                      'Due ${DateFormatting.dateTime(draft.scheduledAt!)}',
                    ),
                    trailing: Wrap(
                      spacing: 4,
                      children: [
                        TextButton(
                          onPressed: _uploading
                              ? null
                              : () => _uploadNow(draft, eligible),
                          child: const Text('Upload now'),
                        ),
                        TextButton(
                          onPressed: _uploading
                              ? null
                              : () => _rescheduleDraft(draft),
                          child: const Text('Reschedule'),
                        ),
                        TextButton(
                          onPressed: _uploading
                              ? null
                              : () => _cancelSchedule(draft),
                          child: const Text('Cancel schedule'),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Saved drafts, below the form: tap to load one back into the
  /// form, delete to drop it (and its saved file). A loaded draft
  /// is marked, and saving again updates it instead of duplicating
  /// it.
  Widget _draftsSection(List<Identity> eligible) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        const Text(
          'Saved drafts',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Drafts are saved on this device with their file. Tap '
            'one to load it back into the form; saving again '
            'updates it. A draft is deleted once it has been '
            'uploaded.',
          ),
        ),
        const SizedBox(height: 8),
        FutureBuilder<List<UploadDraft>>(
          future: _draftsFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: HexagonalLoadingIndicator()),
              );
            }
            if (snapshot.hasError) {
              return const IconMessage(
                icon: Icon(Icons.warning_amber),
                title: Text('Failed to load drafts'),
              );
            }
            final List<UploadDraft> drafts = snapshot.data ?? [];
            if (drafts.isEmpty) {
              return const Text('No saved drafts yet.');
            }
            return Column(
              children: [
                for (final UploadDraft draft in drafts)
                  _draftTile(draft, eligible),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _draftTile(UploadDraft draft, List<Identity> eligible) {
    final DateTime? scheduledAt = draft.scheduledAt;
    final bool loaded = _loadedDraftId == draft.id;
    return Card(
      child: ListTile(
        leading: Icon(
          scheduledAt != null ? Icons.schedule : Icons.drafts_outlined,
        ),
        title: Text(draftDisplayTitle(draft)),
        subtitle: Text(
          [
            '${draft.targetIds.length} ${draft.targetIds.length == 1 ? 'target' : 'targets'}',
            'saved ${DateFormatting.named(draft.updatedAt)}',
            if (scheduledAt != null)
              'Scheduled for ${DateFormatting.dateTime(scheduledAt)}',
            if (loaded) 'Loaded',
          ].join(' • '),
        ),
        onTap: _uploading ? null : () => _loadDraft(draft, eligible),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline),
          tooltip: 'Delete draft',
          onPressed: _uploading ? null : () => _deleteDraft(draft),
        ),
      ),
    );
  }

  Widget _fileCard() {
    final PlatformFile? file = _file;
    if (file == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.image_outlined),
          title: const Text('No file picked'),
          subtitle: Text(
            _draftFileMissing
                ? 'The draft’s original file is missing — pick a '
                      'file again to upload this draft.'
                : 'JPG, PNG, GIF, APNG, SVG, WebP, WebM or MP4. Size '
                      'limits depend on the site (100 MB, 20 MB for '
                      'GIF/APNG on e621/blep.art, 10 MB and images '
                      'only on FurAffinity).',
          ),
          trailing: FilledButton.tonalIcon(
            onPressed: _uploading ? null : _pickFile,
            icon: const Icon(Icons.attach_file),
            label: const Text('Pick a file'),
          ),
        ),
      );
    }
    final String extension = file.name.split('.').last.toLowerCase();
    final bool previewable = {
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
    }.contains(extension);
    // A bytes-only pick (Android content URI) has no path:
    // preview from the withData bytes instead of falling back to
    // the video placeholder.
    final bool hasImage =
        previewable && (file.path != null || file.bytes != null);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The picked file as a one-tile grid: the image, a
          // delete icon on the tile, the filename below — never a
          // list row.
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 1,
              mainAxisExtent: 220,
            ),
            itemCount: 1,
            itemBuilder: (context, index) => Stack(
              fit: StackFit.expand,
              children: [
                if (hasImage && file.path != null)
                  Image.file(File(file.path!), fit: BoxFit.cover)
                else if (hasImage)
                  Image.memory(file.bytes!, fit: BoxFit.cover)
                else
                  ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.surfaceContainerHighest,
                    child: const Center(
                      child: Icon(Icons.movie_outlined, size: 48),
                    ),
                  ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: Material(
                    color: Theme.of(
                      context,
                    ).colorScheme.surface.withValues(alpha: 0.85),
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: 'Remove file',
                      onPressed: _uploading
                          ? null
                          : () => setState(() => _file = null),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              file.name,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(_formatBytes(file.size)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: FilledButton.tonalIcon(
              onPressed: _uploading ? null : _pickFile,
              icon: const Icon(Icons.attach_file),
              label: const Text('Pick a different file'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _targetTile(Identity identity, bool isCurrent) {
    final bool selected = _selectedTargets.contains(identity.id);
    final _TargetUpload? state = _targets[identity.id];
    // Every account shows here: one that cannot upload is
    // disabled with the reason (see uploadTargetGuard) instead
    // of silently missing from the list.
    final UploadTargetGuard guard = uploadTargetGuard(identity);
    return Column(
      children: [
        CheckboxListTile(
          value: guard.eligible && selected,
          onChanged: _uploading || !guard.eligible
              ? null
              : (bool? value) {
                  setState(() {
                    if (value ?? false) {
                      _selectedTargets.add(identity.id);
                    } else {
                      _selectedTargets.remove(identity.id);
                    }
                  });
                  // Load the account's FA folders the first time it
                  // is selected, so the folder picker is ready.
                  if ((value ?? false) && isFurAffinityHost(identity.host)) {
                    unawaited(_loadFurAffinityFolders(identity));
                  }
                },
          title: Text(
            identity.username ?? identity.host,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            guard.eligible
                ? (isCurrent ? '${identity.host} (current)' : identity.host)
                : '${identity.host} — ${guard.reason}',
          ),
        ),
        if (state != null) _targetProgress(identity, state),
      ],
    );
  }

  Widget _targetProgress(Identity identity, _TargetUpload state) {
    final String host = identity.host;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.status == _TargetStatus.uploading) ...[
            LinearProgressIndicator(value: state.progress),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.progress == null
                        ? 'Uploading to $host…'
                        : 'Uploading to $host… '
                              '${(state.progress! * 100).round()}%',
                  ),
                ),
                TextButton(
                  onPressed: () => _cancelTarget(identity),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ] else if (state.status == _TargetStatus.done &&
              state.resultUrl != null) ...[
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text('Uploaded to $host')),
                TextButton(
                  onPressed: () => launch(state.resultUrl!.toString()),
                  child: const Text('View'),
                ),
              ],
            ),
          ] else if (state.status == _TargetStatus.failed) ...[
            Row(
              children: [
                const Icon(Icons.error, color: Colors.red, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(state.error ?? 'Upload failed.')),
                if (state.duplicateUrl != null)
                  TextButton(
                    onPressed: () => launch(state.duplicateUrl!.toString()),
                    child: const Text('View original'),
                  ),
                TextButton(
                  onPressed: _uploading ? null : () => _upload([identity]),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ] else if (state.status == _TargetStatus.cancelled) ...[
            Row(
              children: [
                const Icon(Icons.cancel_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text('Cancelled on $host.')),
                TextButton(
                  onPressed: _uploading ? null : () => _upload([identity]),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Expanded(child: Text('Waiting to upload to $host…')),
                TextButton(
                  onPressed: () => _cancelTarget(identity),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubStream(
      create: () => context.watch<IdentityClient>().all().stream,
      builder: (context, snapshot) => Scaffold(
        appBar: TransparentAppBar(
          child: DefaultAppBar(
            leading: BackButton(onPressed: _goBack),
            title: const Text('Upload'),
            actions: [
              IconButton(
                icon: const Icon(Icons.save),
                tooltip: 'Save draft',
                onPressed: _uploading ? null : () => _saveDraft(),
              ),
              IconButton(
                icon: const Icon(Icons.schedule),
                tooltip: 'Schedule upload',
                onPressed: _uploading ? null : _scheduleDraft,
              ),
            ],
          ),
        ),
        // Sections keep the menu button: the drawer lives on this page.
        // (The leading stays the custom back button: Upload is a
        // multi-step form and _goBack walks its steps.)
        drawer: const RouterDrawer(),
        body: LimitedWidthLayout.builder(
          builder: (context) {
            final List<Identity>? identities = snapshot.data;
            final Identity? current = identities == null
                ? null
                : context.watch<IdentityClient>().identity;
            final List<Identity> eligible = identities == null
                ? []
                : _eligibleTargets(identities);
            final List<Identity> selected = eligible
                .where((identity) => _selectedTargets.contains(identity.id))
                .toList();
            return ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              children: [
                if (widget.work != null) _workBanner(),
                _dueDraftsCard(eligible),
                _fileCard(),
                const SizedBox(height: 16),
                const Text(
                  'Rating',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    for (final String rating in philomenaUploadRatings)
                      ButtonSegment(
                        value: rating,
                        label: Text(
                          rating[0].toUpperCase() + rating.substring(1),
                        ),
                      ),
                  ],
                  selected: {_rating},
                  onSelectionChanged: _uploading
                      ? null
                      : (Set<String> value) =>
                            setState(() => _rating = value.single),
                ),
                // FurAffinity details, shown only when an FA target
                // is selected: FA has a title (required, max 60
                // chars) and a submit-form metadata set the other
                // sites do not. The description is sent as plain
                // text in the `message` field — FA's field takes
                // BBCode, and plain text is valid BBCode.
                if (_hasFurAffinityTarget(selected)) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'FurAffinity details',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _titleController,
                    decoration: const InputDecoration(
                      labelText: 'Title',
                      hintText: 'Submission title',
                      border: OutlineInputBorder(),
                    ),
                    maxLength: furAffinityUploadMaxTitleLength,
                    enabled: !_uploading,
                  ),
                  const SizedBox(height: 8),
                  DropdownMenu<String>(
                    initialSelection: _faCategory,
                    onSelected: (String? value) {
                      if (value == null || _uploading) return;
                      setState(() => _faCategory = value);
                    },
                    label: const Text('Category'),
                    expandedInsets: EdgeInsets.zero,
                    menuHeight: 300,
                    dropdownMenuEntries: [
                      for (final FurAffinityUploadOption option
                          in furAffinityUploadCategories)
                        DropdownMenuEntry<String>(
                          value: option.value,
                          label: option.label,
                          enabled: option.value.isNotEmpty,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownMenu<String>(
                    initialSelection: _faTheme,
                    onSelected: (String? value) {
                      if (value == null || _uploading) return;
                      setState(() => _faTheme = value);
                    },
                    label: const Text('Theme'),
                    expandedInsets: EdgeInsets.zero,
                    menuHeight: 300,
                    dropdownMenuEntries: [
                      for (final FurAffinityUploadOption option
                          in furAffinityUploadThemes)
                        DropdownMenuEntry<String>(
                          value: option.value,
                          label: option.label,
                          enabled: option.value.isNotEmpty,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownMenu<String>(
                    initialSelection: _faSpecies,
                    enableFilter: true,
                    onSelected: (String? value) {
                      if (value == null || _uploading) return;
                      setState(() => _faSpecies = value);
                    },
                    label: const Text('Species'),
                    expandedInsets: EdgeInsets.zero,
                    menuHeight: 300,
                    dropdownMenuEntries: [
                      for (final FurAffinityUploadOption option
                          in furAffinityUploadSpecies)
                        DropdownMenuEntry<String>(
                          value: option.value,
                          label: option.label,
                          enabled: option.value.isNotEmpty,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  DropdownMenu<String>(
                    initialSelection: _faGender,
                    onSelected: (String? value) {
                      if (value == null || _uploading) return;
                      setState(() => _faGender = value);
                    },
                    label: const Text('Gender'),
                    expandedInsets: EdgeInsets.zero,
                    menuHeight: 300,
                    dropdownMenuEntries: [
                      for (final FurAffinityUploadOption option
                          in furAffinityUploadGenders)
                        DropdownMenuEntry<String>(
                          value: option.value,
                          label: option.label,
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    title: const Text('Upload to scraps'),
                    value: _faScrap,
                    onChanged: _uploading
                        ? null
                        : (bool value) => setState(() => _faScrap = value),
                  ),
                  SwitchListTile(
                    title: const Text('Lock comments'),
                    value: _faLockComments,
                    onChanged: _uploading
                        ? null
                        : (bool value) =>
                              setState(() => _faLockComments = value),
                  ),
                  if (_faFoldersLoading)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: LinearProgressIndicator(),
                    )
                  else if (_faFolders.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: MultiSelectFormField<FurAffinityFolder>(
                        options: _faFolders,
                        valueMapper: (FurAffinityFolder folder) => folder.value,
                        titleMapper: (FurAffinityFolder folder) => folder.label,
                        value: _faFolders
                            .where(
                              (FurAffinityFolder folder) =>
                                  _faFolderIds.contains(folder.value),
                            )
                            .toSet(),
                        onChanged: (Set<FurAffinityFolder> selectedFolders) =>
                            setState(
                              () => _faFolderIds
                                ..clear()
                                ..addAll(
                                  selectedFolders.map(
                                    (FurAffinityFolder folder) => folder.value,
                                  ),
                                ),
                            ),
                        decoration: const InputDecoration(
                          labelText: 'Folders',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                ],
                const SizedBox(height: 16),
                TagInput(controller: _tagsController, labelText: 'Tags'),
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'At least 3 tags for Derpibooru and FurAffinity (1 '
                    'for e621 and blep.art; Bluesky posts them as '
                    'hashtags). Separate tags with spaces; use _ '
                    'inside a tag name (pinkie_pie). The rating '
                    'picker sets the rating on each site.',
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _descriptionController,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 4,
                  enabled: !_uploading,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _sourcesController,
                  decoration: const InputDecoration(
                    labelText: 'Sources (optional)',
                    hintText:
                        'One URL per line, up to 15 (10 on e621/blep.art; '
                        'Bluesky appends them to the post text)',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                  enabled: !_uploading,
                ),
                const SizedBox(height: 8),
                // Anonymous posting only exists on Philomena sites;
                // e621 and blep.art always post under the account.
                if (_selectedTargets.isEmpty ||
                    eligible
                        .where(
                          (identity) => _selectedTargets.contains(identity.id),
                        )
                        .any((identity) => isPhilomenaHost(identity.host)))
                  SwitchListTile(
                    title: const Text('Post anonymously'),
                    subtitle: const Text(
                      'Philomena sites only — e621, blep.art and '
                      'Bluesky always post under your account.',
                    ),
                    value: _anonymous,
                    onChanged: _uploading
                        ? null
                        : (bool value) => setState(() => _anonymous = value),
                  ),
                if (_hasBlueskyTarget(selected))
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Bluesky: JPG/PNG/WebP up to 1 MB, post text '
                      '(description + sources + hashtags) up to 300 '
                      'characters. The rating picker becomes a '
                      'content label (suggestive / nudity / sexual).',
                    ),
                  ),
                const Divider(),
                const Text(
                  'Upload to',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                if (identities == null)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: HexagonalLoadingIndicator()),
                  )
                else if (snapshot.hasError)
                  const IconMessage(
                    icon: Icon(Icons.warning_amber),
                    title: Text('Failed to load accounts'),
                  )
                else if (identities.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'No accounts yet. Add a Derpibooru, '
                            'Tantabus, Furbooru, e621, e926 or '
                            'blep.art account with an API key, a '
                            'FurAffinity account with a website '
                            'session, or a Bluesky account signed in '
                            'with an app password.',
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const IdentitiesPage(),
                              ),
                            ),
                            child: const Text('Manage accounts'),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  // All accounts, eligible or explained — never a
                  // silently shorter list.
                  for (final Identity identity in identities)
                    _targetTile(identity, identity == current),
                  if (eligible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: FilledButton(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const IdentitiesPage(),
                          ),
                        ),
                        child: const Text('Manage accounts'),
                      ),
                    ),
                ],
                if (_formErrors.isNotEmpty)
                  Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final String error in _formErrors)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text('• $error'),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                if (_uploading)
                  FilledButton.tonalIcon(
                    onPressed: _cancelAll,
                    icon: const Icon(Icons.cancel),
                    label: const Text('Cancel all'),
                  )
                else
                  FilledButton.icon(
                    onPressed: eligible.isEmpty
                        ? null
                        : () => _upload(
                            eligible
                                .where(
                                  (identity) =>
                                      _selectedTargets.contains(identity.id),
                                )
                                .toList(),
                          ),
                    icon: const Icon(Icons.cloud_upload),
                    label: const Text('Upload'),
                  ),
                const SizedBox(height: 16),
                const Text(
                  'Uploads are manual, one file at a time — review '
                  'everything before you post. Philomena asks that '
                  'automated tools never use the upload endpoint, and '
                  'e621/blep.art/Bluesky uploads go through their '
                  'official APIs the same way.',
                  style: TextStyle(fontStyle: FontStyle.italic),
                ),
                const SizedBox(height: 16),
                _draftsSection(eligible),
              ],
            );
          },
        ),
      ),
    );
  }
}
