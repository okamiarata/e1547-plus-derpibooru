import 'package:e1547/studio/studio.dart';

/// Page-level form ↔ draft mapping for the Upload page
/// (`lib/upload/widget/page.dart`).
///
/// Kept pure (no widgets, no I/O) so it is unit-testable without
/// pumping the page: the page converts its controllers and picked
/// file into an [UploadFormData], maps it to an [UploadDraft] to
/// save, and maps a loaded draft back into form data. The page
/// itself owns the file copy (`storeLocalDraftFile`), the date/time
/// pickers and the repository calls.
///
/// [fileName] is the stored name in the app support directory's
/// `studio_drafts/` folder, or null when no file is attached.
/// [draftId] is the loaded draft's id, or null for a new draft —
/// the page inserts when it is null and updates when it is set.
/// [scheduledAt] is null for a plain draft; a set value means the
/// upload is scheduled for that time (in-app only: the draft
/// stores the time, nothing runs in the background — the Upload
/// page surfaces due drafts when it opens).
class UploadFormData {
  const UploadFormData({
    this.draftId,
    this.title = '',
    this.fileName,
    this.tags = const [],
    this.rating = 'safe',
    this.description = '',
    this.sources = const [],
    this.targetIds = const [],
    this.anonymous = false,
    this.faCategory = '',
    this.faTheme = '',
    this.faSpecies = '',
    this.faGender = '',
    this.faScrap = false,
    this.faLockComments = false,
    this.faFolderIds = const [],
    this.workId,
    this.scheduledAt,
  });

  final int? draftId;
  final String title;
  final String? fileName;
  final List<String> tags;
  final String rating;
  final String description;
  final List<String> sources;
  final List<int> targetIds;
  final bool anonymous;
  final String faCategory;
  final String faTheme;
  final String faSpecies;
  final String faGender;
  final bool faScrap;
  final bool faLockComments;
  final List<String> faFolderIds;
  final int? workId;
  final DateTime? scheduledAt;
}

/// The form's contents as a draft to insert or update.
UploadDraft draftFromFormData(UploadFormData data) => UploadDraft(
  id: data.draftId,
  title: data.title,
  fileName: data.fileName,
  tags: data.tags,
  rating: data.rating,
  description: data.description,
  sources: data.sources,
  targetIds: data.targetIds,
  anonymous: data.anonymous,
  faCategory: data.faCategory,
  faTheme: data.faTheme,
  faSpecies: data.faSpecies,
  faGender: data.faGender,
  faScrap: data.faScrap,
  faLockComments: data.faLockComments,
  faFolderIds: data.faFolderIds,
  workId: data.workId,
  scheduledAt: data.scheduledAt,
);

/// A saved draft back as form data (the page writes the fields
/// into its controllers and restores the file from its stored
/// file name).
UploadFormData formDataFromDraft(UploadDraft draft) => UploadFormData(
  draftId: draft.id,
  title: draft.title,
  fileName: draft.fileName,
  tags: draft.tags,
  rating: draft.rating,
  description: draft.description,
  sources: draft.sources,
  targetIds: draft.targetIds,
  anonymous: draft.anonymous,
  faCategory: draft.faCategory,
  faTheme: draft.faTheme,
  faSpecies: draft.faSpecies,
  faGender: draft.faGender,
  faScrap: draft.faScrap,
  faLockComments: draft.faLockComments,
  faFolderIds: draft.faFolderIds,
  workId: draft.workId,
  scheduledAt: draft.scheduledAt,
);

/// The title shown for a draft in the drafts list: the FA title
/// when set, else the stored file name, else a fallback.
String draftDisplayTitle(UploadDraft draft) {
  if (draft.title.trim().isNotEmpty) return draft.title.trim();
  final String? fileName = draft.fileName;
  if (fileName != null && fileName.isNotEmpty) return fileName;
  return 'Untitled draft';
}

/// A draft with its schedule cleared, keeping every other field
/// (built directly — `UploadDraft.copyWith` cannot set a nullable
/// field to null).
UploadDraft unscheduleDraft(UploadDraft draft) => UploadDraft(
  id: draft.id,
  title: draft.title,
  fileName: draft.fileName,
  tags: draft.tags,
  rating: draft.rating,
  description: draft.description,
  sources: draft.sources,
  targetIds: draft.targetIds,
  anonymous: draft.anonymous,
  faCategory: draft.faCategory,
  faTheme: draft.faTheme,
  faSpecies: draft.faSpecies,
  faGender: draft.faGender,
  faScrap: draft.faScrap,
  faLockComments: draft.faLockComments,
  faFolderIds: draft.faFolderIds,
  workId: draft.workId,
  createdAt: draft.createdAt,
  updatedAt: draft.updatedAt,
);

/// Scheduled drafts whose time has come, oldest first — what the
/// Upload page shows in its "Scheduled uploads due" card.
List<UploadDraft> dueDraftsIn(List<UploadDraft> drafts, DateTime now) {
  final List<UploadDraft> due = drafts
      .where(
        (draft) =>
            draft.scheduledAt != null && !draft.scheduledAt!.isAfter(now),
      )
      .toList();
  due.sort((a, b) => a.scheduledAt!.compareTo(b.scheduledAt!));
  return due;
}

/// Scheduled drafts whose time has not come yet, soonest first —
/// shown with their date in the drafts list.
List<UploadDraft> pendingScheduledDraftsIn(
  List<UploadDraft> drafts,
  DateTime now,
) {
  final List<UploadDraft> pending = drafts
      .where(
        (draft) => draft.scheduledAt != null && draft.scheduledAt!.isAfter(now),
      )
      .toList();
  pending.sort((a, b) => a.scheduledAt!.compareTo(b.scheduledAt!));
  return pending;
}
