import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/traits/traits.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/markup/markup.dart';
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

/// §642: one file of a multi-upload/series in the form, with
/// its own title/description/tags/type/age/thumbnail (the
/// per-slot fields SoFurry multi-upload asks).
class _MultiEntry {
  _MultiEntry({this.file, this.storedFileName, UploadMultiItem? item})
    : titleController = TextEditingController(text: item?.title ?? ''),
      descriptionController = TextEditingController(
        text: item?.description ?? '',
      ),
      tagsController = TextEditingController(text: item?.tags ?? ''),
      purchaseLinkController = TextEditingController(
        text: item?.purchaseLink ?? '',
      ),
      foldersController = TextEditingController(text: item?.folders ?? ''),
      type = item?.type ?? UploadItemType.drawing,
      age = item?.age ?? UploadItemAge.clean,
      thumbnail = _thumbnailOf(item),
      category = item?.category ?? UploadItemCategory.artwork,
      privacy = item?.privacy ?? UploadItemPrivacy.public,
      optimize = item?.optimize ?? true,
      pixelPerfect = item?.pixelPerfect ?? false,
      allowDownloads = item?.allowDownloads ?? true,
      allowComments = item?.allowComments ?? true,
      workInProgress = item?.workInProgress ?? false,
      advertisement = item?.advertisement ?? false;

  static NoteImage? _thumbnailOf(UploadMultiItem? item) {
    final String raw = item?.thumbnail ?? '';
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return NoteImage.fromJson(decoded.cast<String, dynamic>());
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  PlatformFile? file;

  /// Stored draft copy name, when restored from / saved to a
  /// draft; null for a fresh pick not saved yet.
  String? storedFileName;

  final TextEditingController titleController;
  final TextEditingController descriptionController;
  final TextEditingController tagsController;
  final TextEditingController purchaseLinkController;
  final TextEditingController foldersController;
  UploadItemType type;
  UploadItemAge age;
  NoteImage? thumbnail;

  /// SoFurry individual fields per file (§642).
  UploadItemCategory category;
  UploadItemPrivacy privacy;
  bool optimize;
  bool pixelPerfect;
  bool allowDownloads;
  bool allowComments;
  bool workInProgress;
  bool advertisement;

  String get displayName => file?.name ?? storedFileName ?? 'Missing file';

  UploadMultiItem toItem() => UploadMultiItem(
    fileName: storedFileName ?? file?.name ?? '',
    title: titleController.text.trim(),
    description: descriptionController.text.trim(),
    tags: tagsController.text.trim(),
    type: type,
    age: age,
    thumbnail: thumbnail == null ? '' : jsonEncode(thumbnail!.toJson()),
    category: category,
    privacy: privacy,
    purchaseLink: purchaseLinkController.text.trim(),
    folders: foldersController.text.trim(),
    optimize: optimize,
    pixelPerfect: pixelPerfect,
    allowDownloads: allowDownloads,
    allowComments: allowComments,
    workInProgress: workInProgress,
    advertisement: advertisement,
  );

  void dispose() {
    titleController.dispose();
    descriptionController.dispose();
    tagsController.dispose();
    purchaseLinkController.dispose();
    foldersController.dispose();
  }
}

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
/// and Bluesky, by hand. Every listed account appears under
/// "Upload to": one that cannot upload (Pixiv, DeviantArt, a
/// guest Bluesky, a Furbooru without API key, …) shows disabled
/// with the reason instead of silently missing (see
/// [uploadTargetGuard]). Yerf and the duplicate Pixiv R-18
/// identity are not listed at all (§651).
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

  /// §643: real pixel dimensions of the picked image, for
  /// the preview, the e621/blep similar-posts check and the
  /// FurAffinity 3.7 MPix resize warning.
  ({int width, int height})? _fileDimensions;

  /// §640: chosen content type + thumbnail. Incompatible
  /// targets disable with the reason and deselect on change.
  UploadContentType _contentType = UploadContentType.artwork;
  NoteImage? _thumbnail;

  /// §642: multi-upload/series. Incompatible sources disable
  /// with the reason and deselect on activation, exactly
  /// like an incompatible content type (§640).
  bool _multiUpload = false;
  final List<_MultiEntry> _multiItems = [];

  /// §652 organic Submit flow: step 0 chooses Single /
  /// Multi / an extra category, step 1 (single/multi) the
  /// content type, step 2 the form. A loaded draft opens on
  /// the form; going back a step keeps every field.
  int _step = 0;
  SubmitExtraCategory? _extra;
  bool _publishImmediately = true;
  bool _applyRatingAll = true;

  /// §642 Inkbunny submission details (series-level).
  InkbunnySubmissionDetails _inkbunny = const InkbunnySubmissionDetails();
  final TextEditingController _ibTitleController = TextEditingController();
  final TextEditingController _ibDescriptionController =
      TextEditingController();
  final TextEditingController _ibKeywordsController = TextEditingController();
  final TextEditingController _ibPoolsController = TextEditingController();

  /// §642 Weasyl submission details (series-level).
  WeasylSubmissionDetails _weasyl = const WeasylSubmissionDetails();
  final TextEditingController _wzTitleController = TextEditingController();
  final TextEditingController _wzSubcategoryController =
      TextEditingController();
  final TextEditingController _wzFolderController = TextEditingController();
  final TextEditingController _wzDescriptionController =
      TextEditingController();
  final TextEditingController _wzTagsController = TextEditingController();
  final TextEditingController _wzEmbedController = TextEditingController();
  final TextEditingController _wzEmbedLinkController = TextEditingController();
  final TextEditingController _wzCharNameController = TextEditingController();
  final TextEditingController _wzCharAgeController = TextEditingController();
  final TextEditingController _wzCharGenderController = TextEditingController();
  final TextEditingController _wzCharHeightController = TextEditingController();
  final TextEditingController _wzCharWeightController = TextEditingController();
  final TextEditingController _wzCharSpeciesController =
      TextEditingController();
  final TextEditingController _wzJournalController = TextEditingController();

  /// §643 Bluesky post options + single-image alt text.
  BlueskyPostOptions _blueskyOptions = const BlueskyPostOptions();
  final TextEditingController _blueskyAltController = TextEditingController();
  final TextEditingController _blueskyListController = TextEditingController();

  /// §643 Pixiv details (no official upload API).
  PixivSubmissionDetails _pixiv = const PixivSubmissionDetails();
  final TextEditingController _pxTitleController = TextEditingController();
  final TextEditingController _pxCaptionController = TextEditingController();
  final TextEditingController _pxTagsController = TextEditingController();
  final TextEditingController _pxSeriesController = TextEditingController();
  final TextEditingController _pxTranslationController =
      TextEditingController();
  final TextEditingController _pxCollectionsController =
      TextEditingController();
  final TextEditingController _pxPublishDateController =
      TextEditingController();
  final TextEditingController _pxWorkLanguageController =
      TextEditingController();
  final TextEditingController _pxNovelTextController = TextEditingController();
  final TextEditingController _pxCoverController = TextEditingController();
  final TextEditingController _pxBackgroundController = TextEditingController();
  final TextEditingController _pxSurveyController = TextEditingController();
  final TextEditingController _pxTemplateSlotsController =
      TextEditingController();
  final TextEditingController _pxRecommendedTagsController =
      TextEditingController();

  /// §644 FANBOX submission details.
  FanboxSubmissionDetails _fanbox = const FanboxSubmissionDetails();
  final TextEditingController _fbTitleController = TextEditingController();
  final TextEditingController _fbCoverController = TextEditingController();
  final TextEditingController _fbImageController = TextEditingController();
  final TextEditingController _fbTextController = TextEditingController();
  final TextEditingController _fbScheduleController = TextEditingController();
  final TextEditingController _fbBlogBlocksController = TextEditingController();
  final TextEditingController _fbHashtagsController = TextEditingController();
  final TextEditingController _fbCustomUrlController = TextEditingController();
  final TextEditingController _fbFileNameController = TextEditingController();
  final TextEditingController _fbEmbedUrlController = TextEditingController();
  final TextEditingController _fbPlanNameController = TextEditingController();
  final TextEditingController _fbPlanAmountController = TextEditingController();
  final TextEditingController _fbPlanCoverController = TextEditingController();
  final TextEditingController _fbPlanDescriptionController =
      TextEditingController();
  final TextEditingController _fbPlanDiscordController =
      TextEditingController();
  final TextEditingController _fbPlanFanCardController =
      TextEditingController();

  /// §644 WildDream submission details.
  WildDreamSubmissionDetails _wilddream = const WildDreamSubmissionDetails();
  final TextEditingController _wdTitleController = TextEditingController();
  final TextEditingController _wdDescriptionController =
      TextEditingController();
  final TextEditingController _wdTagsController = TextEditingController();
  final TextEditingController _wdCoverController = TextEditingController();
  final TextEditingController _wdPagesController = TextEditingController();
  final TextEditingController _wdArticleController = TextEditingController();
  final TextEditingController _wdVideoUrlController = TextEditingController();
  final TextEditingController _wdSpeciesController = TextEditingController();
  final TextEditingController _wdCategoryController = TextEditingController();
  final TextEditingController _wdCopyrightController = TextEditingController();
  final TextEditingController _wdRatingController = TextEditingController();
  final TextEditingController _wdCollectionController = TextEditingController();
  final TextEditingController _wdRecentTagsController = TextEditingController();
  final TextEditingController _wdTimestampController = TextEditingController();
  final TextEditingController _wdCollectionTitleController =
      TextEditingController();
  final TextEditingController _wdDefaultSortController = TextEditingController(
    text: 'filename',
  );
  final TextEditingController _wdTranslationController =
      TextEditingController();
  final TextEditingController _wdCollectionDescriptionController =
      TextEditingController();
  final TextEditingController _wdArticleSourceController =
      TextEditingController();
  final TextEditingController _wdArticleAuthorizationController =
      TextEditingController();
  final TextEditingController _wdVideoUidController = TextEditingController();
  final TextEditingController _wdVideoProfileController =
      TextEditingController();

  /// §645 F-List character details.
  FListSubmissionDetails _flist = const FListSubmissionDetails();
  final TextEditingController _flNameController = TextEditingController();
  final TextEditingController _flDescriptionController =
      TextEditingController();
  final TextEditingController _flAvatarController = TextEditingController();
  final TextEditingController _flCharacterListController =
      TextEditingController();
  final TextEditingController _flImagesController = TextEditingController();
  final TextEditingController _flKinksController = TextEditingController();
  final TextEditingController _flCustomKinksController =
      TextEditingController();
  final Map<String, TextEditingController> _flFieldControllers = {};

  /// §646 Sheezy/Tumblr/channel destination details.
  SheezySubmissionDetails _sheezy = const SheezySubmissionDetails();
  final TextEditingController _szTitleController = TextEditingController();
  final TextEditingController _szContentController = TextEditingController();
  final TextEditingController _szAttributesController = TextEditingController();
  final TextEditingController _szTagsController = TextEditingController();
  final TextEditingController _szMainFileController = TextEditingController();
  final TextEditingController _szThumbnailController = TextEditingController();
  final TextEditingController _szAccountController = TextEditingController();
  final TextEditingController _szUploadedController = TextEditingController(
    text: '0',
  );
  TumblrSubmissionDetails _tumblr = const TumblrSubmissionDetails();
  final TextEditingController _tbBlogController = TextEditingController();
  final TextEditingController _tbTitleController = TextEditingController();
  final TextEditingController _tbBodyController = TextEditingController();
  final TextEditingController _tbTagsController = TextEditingController();
  final TextEditingController _tbSourceController = TextEditingController();
  final TextEditingController _tbBlocksController = TextEditingController();
  final TextEditingController _tbScheduleController = TextEditingController();
  ChannelDestinationDetails _channels = const ChannelDestinationDetails();
  final TextEditingController _tgChannelController = TextEditingController();
  final TextEditingController _tgCaptionController = TextEditingController();
  final TextEditingController _tgTagsController = TextEditingController();
  final TextEditingController _tgSecretController = TextEditingController();
  final TextEditingController _dcChannelController = TextEditingController();
  final TextEditingController _dcMessageController = TextEditingController();
  final TextEditingController _dcSecretController = TextEditingController();
  NewgroundsSubmissionDetails _newgrounds = const NewgroundsSubmissionDetails();
  PawpalzSubmissionDetails _pawpalz = const PawpalzSubmissionDetails();
  final TextEditingController _ppTextController = TextEditingController();
  final TextEditingController _ppLinkController = TextEditingController();
  final TextEditingController _ppPollController = TextEditingController();
  final TextEditingController _ppGroupController = TextEditingController();
  final TextEditingController _ppArtistController = TextEditingController();
  final TextEditingController _ppTagsController = TextEditingController();
  final Map<String, TextEditingController> _ngControllers = {
    for (final String key in const [
      'title',
      'short',
      'file',
      'icon',
      'genre',
      'commentary',
      'tags',
      'advanced',
      'awards',
      'vars',
      'date',
      'tz',
      'template',
      'credits',
      'team',
      'preview',
      'api',
    ])
      key: TextEditingController(),
  };

  TextEditingController _fListFieldController(String prefix, String name) =>
      _flFieldControllers.putIfAbsent(
        '$prefix:$name',
        () => TextEditingController(
          text: switch (prefix) {
            'contact' => _flist.contactSites[name] ?? '',
            'sexual' => _flist.sexualDetails[name] ?? '',
            'general' => _flist.generalDetails[name] ?? '',
            _ => _flist.rpingPreferences[name] ?? '',
          },
        ),
      );

  Map<String, String> _fListFieldValues(
    String prefix,
    List<String> fields,
    Map<String, String> fallback,
  ) => {
    for (final String name in fields)
      if ((_flFieldControllers['$prefix:$name']?.text ?? fallback[name] ?? '')
          .trim()
          .isNotEmpty)
        name: _flFieldControllers['$prefix:$name']?.text ?? fallback[name]!,
  };

  /// §643 Itaku submission details.
  ItakuSubmissionDetails _itaku = const ItakuSubmissionDetails();
  final TextEditingController _itTitleController = TextEditingController();
  final TextEditingController _itDescriptionController =
      TextEditingController();
  final TextEditingController _itTagsController = TextEditingController();
  final TextEditingController _itCommissionController = TextEditingController();
  final TextEditingController _itTagNameController = TextEditingController();
  final TextEditingController _itSuggestedTagsController =
      TextEditingController();
  final TextEditingController _itTagSetsController = TextEditingController();
  final TextEditingController _itExistingImagesController =
      TextEditingController();
  final TextEditingController _itImageSearchController =
      TextEditingController();
  final TextEditingController _itFoldersController = TextEditingController();
  final TextEditingController _itContentWarningController =
      TextEditingController();
  final TextEditingController _itPollQuestionController =
      TextEditingController();
  final TextEditingController _itPollOptionsController =
      TextEditingController();
  final TextEditingController _itCurrencyController = TextEditingController();
  final TextEditingController _itPriceMinController = TextEditingController();
  final TextEditingController _itPriceMaxController = TextEditingController();
  final TextEditingController _itReferencesController = TextEditingController();
  final TextEditingController _itSlotsController = TextEditingController();
  final TextEditingController _itHoursController = TextEditingController();
  final TextEditingController _itExampleController = TextEditingController();
  final TextEditingController _itTagCategoryController =
      TextEditingController();
  final TextEditingController _itTagParentController = TextEditingController();
  final TextEditingController _itTagSynonymController = TextEditingController();
  final TextEditingController _itTagWarningController = TextEditingController();
  final TextEditingController _itHistoryController = TextEditingController();

  /// §642 e621 details + DeviantArt submit type (explicit
  /// only for DreamUp AI; default Deviation).
  E621UploadDetails _e621 = const E621UploadDetails();
  bool _showDTextPreview = false;
  DeviantArtSubmitType _daSubmitType = DeviantArtSubmitType.deviation;
  DeviantArtSubmissionDetails _daDetails = const DeviantArtSubmissionDetails();
  final TextEditingController _daTitleController = TextEditingController();
  final TextEditingController _daTagsController = TextEditingController();
  final TextEditingController _daDescriptionController =
      TextEditingController();
  final TextEditingController _daGalleryController = TextEditingController();
  final TextEditingController _daGroupController = TextEditingController();
  final TextEditingController _daDetailsController = TextEditingController();
  final TextEditingController _daLicenseController = TextEditingController();
  final TextEditingController _daLegalController = TextEditingController();
  final TextEditingController _e6FileUrlController = TextEditingController();
  final TextEditingController _e6ArtistsController = TextEditingController();
  final TextEditingController _e6ContributorsController =
      TextEditingController();
  final TextEditingController _e6SexController = TextEditingController();
  final TextEditingController _e6CountController = TextEditingController();
  final TextEditingController _e6NamesController = TextEditingController();
  final TextEditingController _e6BodyController = TextEditingController();
  final TextEditingController _e6SpeciesController = TextEditingController();
  final TextEditingController _e6ContentiousController =
      TextEditingController();
  final TextEditingController _e6OtherTagsController = TextEditingController();
  final TextEditingController _e6ParentController = TextEditingController();

  /// Last account list seen in build, so changing the type
  /// can deselect targets that no longer accept it.
  List<Identity> _lastIdentities = const [];
  String _rating = philomenaUploadRatings.first;
  bool _anonymous = false;

  /// §642 Derpibooru form: Fetch link alternative to the
  /// file, plain tag editing, markdown preview toggle.
  final TextEditingController _fetchController = TextEditingController();
  String? _fetchUrl;
  bool _plainTags = false;
  bool _showDescriptionPreview = false;
  bool _uploading = false;

  // FurAffinity-only fields (shown when an FA target is selected):
  // FA has a title (max 60 chars) and a metadata form the other
  // sites do not.
  /// §643: FurAffinity's own Submission Type
  /// (Artwork/Story/Poetry/Music), synced with the canonical
  /// content type; Story/Poetry/Music also set the implied
  /// finalize category (13/14/16) so a saved draft reopens
  /// with the same type. Only Artwork's route is wired.
  FurAffinitySubmissionType _faType = FurAffinitySubmissionType.artwork;
  String _faCategory = '1';
  String _faTheme = '1';
  String _faSpecies = '1';
  String _faGender = '0';
  bool _faScrap = false;
  bool _faLockComments = false;
  final Set<String> _faFolderIds = {};
  List<FurAffinityFolder> _faFolders = [];

  /// §643: name of a folder to create — previewed only;
  /// creating folders needs a HAR, so it is never sent.
  final TextEditingController _faNewFolderController = TextEditingController();
  bool _faFoldersLoading = false;
  int? _faFoldersIdentityId;

  final TextEditingController _tagsController = TextEditingController();

  /// §640: shared tags or per-source tags; both keep their
  /// text across mode/type switches.
  UploadTagMode _tagMode = UploadTagMode.all;
  final Map<int, TextEditingController> _perSourceTagControllers = {};

  /// Autocomplete clients per exact account (§640), created
  /// lazily and disposed with the page.
  final Map<int, Client> _tagClients = {};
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

  /// §642: stored series file names of the loaded draft, so
  /// saving can drop copies of removed items.
  final Set<String> _loadedMultiFileNames = {};

  late Future<List<UploadDraft>> _draftsFuture = _repository.allDrafts();
  late Future<List<UploadDraft>> _dueFuture = _repository.dueDrafts();

  @override
  void initState() {
    super.initState();
    _linkedWork = widget.work;
    // §641: the per-destination adaptation preview follows
    // the form as it is typed.
    for (final TextEditingController c in [
      _tagsController,
      _descriptionController,
      _sourcesController,
      _titleController,
    ]) {
      c.addListener(_refreshPreview);
    }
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
    for (final TextEditingController c in _perSourceTagControllers.values) {
      c.dispose();
    }
    for (final Client c in _tagClients.values) {
      c.dispose();
    }
    _descriptionController.dispose();
    _sourcesController.dispose();
    _fetchController.dispose();
    _ibTitleController.dispose();
    _ibDescriptionController.dispose();
    _ibKeywordsController.dispose();
    _ibPoolsController.dispose();
    _wzTitleController.dispose();
    _wzSubcategoryController.dispose();
    _wzFolderController.dispose();
    _wzDescriptionController.dispose();
    _wzTagsController.dispose();
    _wzEmbedController.dispose();
    _wzEmbedLinkController.dispose();
    _wzCharNameController.dispose();
    _wzCharAgeController.dispose();
    _wzCharGenderController.dispose();
    _wzCharHeightController.dispose();
    _wzCharWeightController.dispose();
    _wzCharSpeciesController.dispose();
    _wzJournalController.dispose();
    _e6FileUrlController.dispose();
    _e6ArtistsController.dispose();
    _e6ContributorsController.dispose();
    _e6SexController.dispose();
    _e6CountController.dispose();
    _e6NamesController.dispose();
    _e6BodyController.dispose();
    _e6SpeciesController.dispose();
    _e6ContentiousController.dispose();
    _e6OtherTagsController.dispose();
    _e6ParentController.dispose();
    _daTitleController.dispose();
    _daTagsController.dispose();
    _daDescriptionController.dispose();
    _daGalleryController.dispose();
    _daGroupController.dispose();
    _daDetailsController.dispose();
    _daLicenseController.dispose();
    _daLegalController.dispose();
    _blueskyAltController.dispose();
    _blueskyListController.dispose();
    _fbTitleController.dispose();
    _fbCoverController.dispose();
    _fbImageController.dispose();
    _fbTextController.dispose();
    _fbScheduleController.dispose();
    _fbBlogBlocksController.dispose();
    _fbHashtagsController.dispose();
    _fbCustomUrlController.dispose();
    _fbFileNameController.dispose();
    _fbEmbedUrlController.dispose();
    _fbPlanNameController.dispose();
    _fbPlanAmountController.dispose();
    _fbPlanCoverController.dispose();
    _fbPlanDescriptionController.dispose();
    _fbPlanDiscordController.dispose();
    _fbPlanFanCardController.dispose();
    _wdTitleController.dispose();
    _wdDescriptionController.dispose();
    _wdTagsController.dispose();
    _wdCoverController.dispose();
    _wdPagesController.dispose();
    _wdArticleController.dispose();
    _wdVideoUrlController.dispose();
    _wdSpeciesController.dispose();
    _wdCategoryController.dispose();
    _wdCopyrightController.dispose();
    _wdRatingController.dispose();
    _wdCollectionController.dispose();
    _wdRecentTagsController.dispose();
    _wdTimestampController.dispose();
    _wdCollectionTitleController.dispose();
    _wdDefaultSortController.dispose();
    _wdTranslationController.dispose();
    _wdCollectionDescriptionController.dispose();
    _wdArticleSourceController.dispose();
    _wdArticleAuthorizationController.dispose();
    _wdVideoUidController.dispose();
    _wdVideoProfileController.dispose();
    _pxTitleController.dispose();
    _pxCaptionController.dispose();
    _pxTagsController.dispose();
    _pxSeriesController.dispose();
    _pxTranslationController.dispose();
    _pxCollectionsController.dispose();
    _pxPublishDateController.dispose();
    _pxWorkLanguageController.dispose();
    _pxNovelTextController.dispose();
    _pxCoverController.dispose();
    _pxBackgroundController.dispose();
    _pxSurveyController.dispose();
    _pxTemplateSlotsController.dispose();
    _pxRecommendedTagsController.dispose();
    _flNameController.dispose();
    _flDescriptionController.dispose();
    _flAvatarController.dispose();
    _flCharacterListController.dispose();
    _flImagesController.dispose();
    _flKinksController.dispose();
    _flCustomKinksController.dispose();
    for (final TextEditingController c in _flFieldControllers.values) {
      c.dispose();
    }
    _itTitleController.dispose();
    _itDescriptionController.dispose();
    _itTagsController.dispose();
    _itCommissionController.dispose();
    _itTagNameController.dispose();
    _itSuggestedTagsController.dispose();
    _itTagSetsController.dispose();
    _itExistingImagesController.dispose();
    _itImageSearchController.dispose();
    _itFoldersController.dispose();
    _itContentWarningController.dispose();
    _itPollQuestionController.dispose();
    _itPollOptionsController.dispose();
    _itCurrencyController.dispose();
    _itPriceMinController.dispose();
    _itPriceMaxController.dispose();
    _itReferencesController.dispose();
    _itSlotsController.dispose();
    _itHoursController.dispose();
    _itExampleController.dispose();
    _itTagCategoryController.dispose();
    _itTagParentController.dispose();
    _itTagSynonymController.dispose();
    _itTagWarningController.dispose();
    _itHistoryController.dispose();
    _titleController.dispose();
    _faNewFolderController.dispose();
    for (final _MultiEntry entry in _multiItems) {
      entry.dispose();
    }
    super.dispose();
  }

  /// Whether any of [targets] is a FurAffinity account.
  bool _hasFurAffinityTarget(List<Identity> targets) =>
      targets.any((target) => isFurAffinityHost(target.host));

  /// §651 global inheritance for repeated fields.
  String _inherit(String perSource, String global, bool inheritGlobal) =>
      inheritGlobal ? uploadFieldOrGlobal(perSource, global) : perSource;

  String get _globalTitle => _titleController.text;
  String get _globalDescription => _descriptionController.text;
  String get _globalTags => _tagsController.text;
  String get _globalSource =>
      (parsePhilomenaUploadSources(_sourcesController.text).isEmpty
      ? ''
      : parsePhilomenaUploadSources(_sourcesController.text).first);

  List<Identity> _eligibleTargets(List<Identity> identities) =>
      uploadTargetIdentities(identities)
          .where(
            (identity) => isEligibleUploadTarget(
              identity,
              contentType: _contentType,
              multiUpload: _multiUpload,
              rating: _rating,
            ),
          )
          .toList();

  /// §651: prune only selections that may not be selected at
  /// all (stale ids, Yerf/Pixiv R-18, e926 with a non-Safe
  /// rating). A source selected to prepare its fields stays
  /// selected even when the current type/multi combination
  /// cannot upload there; its tile shows that reason and the
  /// upload simply does not send to it.
  void _deselectIncompatible() {
    // §652: a selection that the current filter (or extra
    // category) no longer lists is pruned, so a hidden source
    // never keeps showing its panel or receiving an upload.
    _selectedTargets.removeWhere(
      (id) => !_lastIdentities.any(
        (identity) =>
            identity.id == id &&
            (_extra != null
                ? _extra!.matchesHost(identity.host) &&
                      isUploadTargetListed(identity)
                : isSubmitSourceAvailable(
                    identity,
                    contentType: _contentType,
                    multiUpload: _multiUpload,
                    rating: _rating,
                  )),
      ),
    );
  }

  /// §642: toggle multi-upload/series. Turning it on seeds
  /// the series with the already-picked file and keeps preparation
  /// selections; sources that cannot take multi show why; turning it off
  /// keeps the first file as the single upload.
  void _setMultiUpload(bool value) {
    if (_uploading || value == _multiUpload) return;
    setState(() {
      _multiUpload = value;
      if (value && _multiItems.isEmpty && _file != null) {
        _multiItems.add(
          _MultiEntry(
            file: _file,
            storedFileName: _loadedDraftFileName,
            item: UploadMultiItem(
              fileName: _file!.name,
              title: _titleController.text.trim(),
              description: _descriptionController.text.trim(),
              age: UploadItemAge.fromRatingWord(_rating),
            ),
          ),
        );
      }
      if (!value && _file == null && _multiItems.isNotEmpty) {
        _file = _multiItems.first.file;
      }
      _deselectIncompatible();
      _formErrors = [];
    });
  }

  /// §640/§651: switch content type. Targets that cannot
  /// take the new type keep any preparation selection and
  /// show the reason; they just receive no upload.
  void _setContentType(UploadContentType type) {
    if (_uploading || type == _contentType) return;
    setState(() {
      _contentType = type;
      // §643: keep FurAffinity's Submission Type in sync
      // (Writing keeps the Story/Poetry choice).
      _faType = switch (type) {
        UploadContentType.writing =>
          _faType.isWriting ? _faType : FurAffinitySubmissionType.story,
        UploadContentType.music => FurAffinitySubmissionType.music,
        _ => FurAffinitySubmissionType.artwork,
      };
      final String? implied = _faType.impliedCategory;
      if (implied != null) _faCategory = implied;
      _deselectIncompatible();
      _formErrors = [];
    });
  }

  /// §652 step 1: Single or Multi, then the type step.
  /// Switching keeps the file/series seeding rules of
  /// [_setMultiUpload] and every typed field.
  void _chooseFlow(bool multi) {
    if (_uploading) return;
    _extra = null;
    if (multi != _multiUpload) {
      _setMultiUpload(multi);
    }
    setState(() => _step = 1);
  }

  /// §652 step 2: the content type, then the form with only
  /// the sources available for single/multi + this type.
  void _chooseType(UploadContentType type) {
    if (_uploading) return;
    _extra = null;
    if (type != _contentType) _setContentType(type);
    setState(() {
      _step = 2;
      _deselectIncompatible();
    });
  }

  /// §652 step 1 extra category: preset the existing panel
  /// for that source, select its accounts so the panel shows,
  /// and go straight to the form listing only that family.
  /// No route is invented — preparation panels stay
  /// preparation panels.
  void _chooseExtra(SubmitExtraCategory category, List<Identity> identities) {
    if (_uploading || !category.enabled) return;
    setState(() {
      _extra = category;
      switch (category) {
        case SubmitExtraCategory.fanboxPlan:
        case SubmitExtraCategory.flistCharacter:
          _multiUpload = false;
        case SubmitExtraCategory.itakuCommission:
          _multiUpload = false;
          _itaku = _itaku.copyWith(type: ItakuSubmissionType.commission);
        case SubmitExtraCategory.itakuTag:
          _multiUpload = false;
          _itaku = _itaku.copyWith(type: ItakuSubmissionType.tag);
        case SubmitExtraCategory.newgroundsGame:
          _multiUpload = false;
          _newgrounds = _newgrounds.copyWith(type: NewgroundsPostType.game);
        case SubmitExtraCategory.newgroundsDump:
          _multiUpload = false;
          _newgrounds = _newgrounds.copyWith(type: NewgroundsPostType.dump);
        case SubmitExtraCategory.sofurry3d:
          _multiUpload = true;
          if (_multiItems.isEmpty) {
            _multiItems.add(
              _MultiEntry(
                item: const UploadMultiItem(
                  fileName: '',
                  type: UploadItemType.model3d,
                  category: UploadItemCategory.model3d,
                ),
              ),
            );
          }
        case SubmitExtraCategory.weasylCharacter:
          // The Weasyl panel lives in the multi card (§642).
          _multiUpload = true;
          _weasyl = _weasyl.copyWith(type: WeasylSubmissionType.character);
        case SubmitExtraCategory.deviantartSell:
          _multiUpload = false;
          _daSubmitType = DeviantArtSubmitType.sell;
        case SubmitExtraCategory.deviantartDreamUp:
          _multiUpload = false;
          _daSubmitType = DeviantArtSubmitType.dreamUp;
          _daDetails = _daDetails.copyWith(aiMark: DeviantArtAiMark.includesAi);
        case SubmitExtraCategory.pixivCollections:
          _multiUpload = false;
          _pixiv = _pixiv.copyWith(type: PixivSubmissionType.collections);
        case SubmitExtraCategory.pawpalzPoll:
          _multiUpload = false;
          _pawpalz = _pawpalz.copyWith(type: PawpalzPostType.poll);
        case SubmitExtraCategory.itchIo:
          break;
      }
      _selectedTargets
        ..removeWhere(
          (id) => !identities.any(
            (identity) =>
                identity.id == id && category.matchesHost(identity.host),
          ),
        )
        ..addAll(
          identities
              .where((identity) => category.matchesHost(identity.host))
              .map((identity) => identity.id),
        );
      _formErrors = [];
      _step = 2;
    });
  }

  /// §652: the extra category a loaded draft belongs to —
  /// the stored name when present, else inferred from the
  /// panel types older drafts already carry.
  SubmitExtraCategory? _inferExtra(List<Identity> listed, String stored) {
    final SubmitExtraCategory? named = SubmitExtraCategory.fromName(stored);
    if (named != null && named.enabled) return named;
    bool selectedHost(bool Function(String host) test) => listed.any(
      (identity) =>
          _selectedTargets.contains(identity.id) && test(identity.host),
    );
    if (_itaku.type == ItakuSubmissionType.commission) {
      return SubmitExtraCategory.itakuCommission;
    }
    if (_itaku.type == ItakuSubmissionType.tag) {
      return SubmitExtraCategory.itakuTag;
    }
    if (_newgrounds.type == NewgroundsPostType.game) {
      return SubmitExtraCategory.newgroundsGame;
    }
    if (_newgrounds.type == NewgroundsPostType.dump) {
      return SubmitExtraCategory.newgroundsDump;
    }
    if (_weasyl.type == WeasylSubmissionType.character) {
      return SubmitExtraCategory.weasylCharacter;
    }
    if (_pixiv.type == PixivSubmissionType.collections) {
      return SubmitExtraCategory.pixivCollections;
    }
    if (_pawpalz.type == PawpalzPostType.poll) {
      return SubmitExtraCategory.pawpalzPoll;
    }
    if (_daSubmitType == DeviantArtSubmitType.sell) {
      return SubmitExtraCategory.deviantartSell;
    }
    if (_daSubmitType == DeviantArtSubmitType.dreamUp) {
      return SubmitExtraCategory.deviantartDreamUp;
    }
    if (_multiItems.any(
      (entry) =>
          entry.type == UploadItemType.model3d ||
          entry.category == UploadItemCategory.model3d,
    )) {
      return SubmitExtraCategory.sofurry3d;
    }
    if (selectedHost(isFListHost)) {
      return SubmitExtraCategory.flistCharacter;
    }
    if (selectedHost(isFanboxHost) &&
        (_fbPlanNameController.text.trim().isNotEmpty ||
            _fbPlanAmountController.text.trim().isNotEmpty)) {
      return SubmitExtraCategory.fanboxPlan;
    }
    return null;
  }

  /// §643: pick FurAffinity's Submission Type directly; it
  /// drives the canonical content type (Story/Poetry are
  /// Writing, Music is Music), so incompatible sources —
  /// FurAffinity itself for Story/Poetry/Music, whose route
  /// is not wired yet — show the reason; selecting it still
  /// reveals its fields (§651).
  void _setFurAffinityType(FurAffinitySubmissionType type) {
    if (_uploading || type == _faType) return;
    setState(() {
      _faType = type;
      _contentType = switch (type) {
        FurAffinitySubmissionType.artwork => UploadContentType.artwork,
        FurAffinitySubmissionType.story ||
        FurAffinitySubmissionType.poetry => UploadContentType.writing,
        FurAffinitySubmissionType.music => UploadContentType.music,
      };
      final String? implied = type.impliedCategory;
      if (implied != null) _faCategory = implied;
      _deselectIncompatible();
      _formErrors = [];
    });
  }

  /// §640: the tag text that applies to [identity]: its
  /// per-source field in per-source mode (empty falls back
  /// to the shared field), else the shared field.
  String _tagTextFor(Identity identity) {
    if (_tagMode == UploadTagMode.perSource) {
      final String own =
          _perSourceTagControllers[identity.id]?.text.trim() ?? '';
      if (own.isNotEmpty) return own;
    }
    return _tagsController.text;
  }

  void _refreshPreview() {
    if (mounted) setState(() {});
  }

  TextEditingController _perSourceController(Identity identity) =>
      _perSourceTagControllers.putIfAbsent(
        identity.id,
        () =>
            TextEditingController(text: _tagsController.text)
              ..addListener(_refreshPreview),
      );

  /// Gallery-search autocomplete against this exact
  /// account/source (§640), not the active Gallery source.
  Client _tagClientFor(Identity identity) => _tagClients.putIfAbsent(
    identity.id,
    () {
      final IdentityClient identities = context.read<IdentityClient>();
      return Client(
        identity: identity,
        traits: ValueNotifier<Traits>(
          Traits(
            id: identity.id,
            userId: null,
            denylist: const [],
            homeTags: '',
            avatar: null,
            perPage: null,
          ),
        ),
        storage: context.read<AppStorage>(),
        onHeadersChanged: (headers) {
          unawaited(
            identities.persistIdentityHeaderKeys(identity.id, values: headers),
          );
        },
      );
    },
  );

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

  /// §643: decode just the header of the picked image to
  /// learn its dimensions (null for non-images/unreadable).
  Future<void> _probeFileDimensions(PlatformFile? file) async {
    if (file == null) {
      if (mounted) setState(() => _fileDimensions = null);
      return;
    }
    try {
      final List<int>? bytes =
          file.bytes ??
          (file.path == null ? null : await File(file.path!).readAsBytes());
      if (bytes == null) return;
      final ui.Codec codec = await ui.instantiateImageCodec(
        Uint8List.fromList(bytes),
      );
      final ui.FrameInfo frame = await codec.getNextFrame();
      if (!mounted || _file?.name != file.name) return;
      setState(
        () => _fileDimensions = (
          width: frame.image.width,
          height: frame.image.height,
        ),
      );
    } on Object {
      if (mounted) setState(() => _fileDimensions = null);
    }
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
        dialogTitle: 'Pick a file to upload',
        type: FileType.custom,
        // §640: only extensions of the chosen content type
        // that a wired family accepts; each target still
        // validates format/size before sending.
        allowedExtensions: uploadPickerExtensions(_contentType),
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
      _fetchUrl = null;
      _formErrors = [];
      // §640: a picked file of another type switches the
      // selector to its type (and deselects incompatible
      // targets) instead of failing every target later.
      final UploadContentType? inferred = uploadContentTypeForFileName(
        file.name,
      );
      if (inferred != null && inferred != _contentType) {
        _contentType = inferred;
        _deselectIncompatible();
      }
      // §643: a picked Story/Poetry/Music file names its
      // FurAffinity type too (txt keeps Story vs Poetry).
      final FurAffinitySubmissionType? faInferred =
          FurAffinitySubmissionType.forFileName(file.name);
      if (faInferred != null && !(faInferred.isWriting && _faType.isWriting)) {
        _faType = faInferred;
        final String? implied = faInferred.impliedCategory;
        if (implied != null) _faCategory = implied;
      }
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
    unawaited(_probeFileDimensions(file));
  }

  /// §642: add several files to the series, in pick order
  /// (reorderable in the list). Each gets its own title from
  /// the file name and the shared rating as its age.
  Future<void> _pickMultiFiles() async {
    final FilePickerResult? result;
    try {
      result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Pick files for the series',
        type: FileType.custom,
        allowedExtensions: {
          ...uploadPickerExtensions(_contentType),
          ...soFurryMultiFormatLimitsMb.keys,
          ...inkbunnyUploadExtensions,
          'zip',
          'md',
          'pdf',
          'webp',
        }.toList(),
        allowMultiple: true,
        withData: true,
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _formErrors = ['Could not pick files: $e']);
      return;
    }
    final List<PlatformFile> picked = result?.files ?? <PlatformFile>[];
    if (picked.isEmpty || !mounted) return;
    final List<PlatformFile> readable = picked
        .where((file) => file.path != null || file.bytes != null)
        .toList();
    setState(() {
      for (final PlatformFile file in readable) {
        _multiItems.add(
          _MultiEntry(
            file: file,
            item: UploadMultiItem(
              fileName: file.name,
              title: file.name.split('.').first,
              age: UploadItemAge.fromRatingWord(_rating),
            ),
          ),
        );
      }
      _file ??= readable.isEmpty ? null : readable.first;
      _formErrors = readable.length == picked.length
          ? []
          : ['Some picked files could not be read and were skipped.'];
    });
  }

  InkbunnySubmissionDetails _currentInkbunny({bool inheritGlobal = true}) =>
      _inkbunny.copyWith(
        title: _inherit(_ibTitleController.text, _globalTitle, inheritGlobal),
        description: _inherit(
          _ibDescriptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        keywords: _inherit(
          _ibKeywordsController.text,
          _globalTags,
          inheritGlobal,
        ),
        pools: _ibPoolsController.text,
      );

  void _setInkbunny(InkbunnySubmissionDetails details) {
    _inkbunny = details;
    _ibTitleController.text = details.title;
    _ibDescriptionController.text = details.description;
    _ibKeywordsController.text = details.keywords;
    _ibPoolsController.text = details.pools;
  }

  WeasylSubmissionDetails _currentWeasyl({bool inheritGlobal = true}) =>
      _weasyl.copyWith(
        title: _inherit(_wzTitleController.text, _globalTitle, inheritGlobal),
        subcategory: _wzSubcategoryController.text,
        folder: _wzFolderController.text,
        description: _inherit(
          _wzDescriptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        tags: _inherit(_wzTagsController.text, _globalTags, inheritGlobal),
        googleDocsEmbed: _wzEmbedController.text,
        embedLink: _wzEmbedLinkController.text,
        characterName: _wzCharNameController.text,
        characterAge: _wzCharAgeController.text,
        characterGender: _wzCharGenderController.text,
        characterHeight: _wzCharHeightController.text,
        characterWeight: _wzCharWeightController.text,
        characterSpecies: _wzCharSpeciesController.text,
        journalContent: _inherit(
          _wzJournalController.text,
          _globalDescription,
          inheritGlobal,
        ),
      );

  void _setWeasyl(WeasylSubmissionDetails details) {
    _weasyl = details;
    _wzTitleController.text = details.title;
    _wzSubcategoryController.text = details.subcategory;
    _wzFolderController.text = details.folder;
    _wzDescriptionController.text = details.description;
    _wzTagsController.text = details.tags;
    _wzEmbedController.text = details.googleDocsEmbed;
    _wzEmbedLinkController.text = details.embedLink;
    _wzCharNameController.text = details.characterName;
    _wzCharAgeController.text = details.characterAge;
    _wzCharGenderController.text = details.characterGender;
    _wzCharHeightController.text = details.characterHeight;
    _wzCharWeightController.text = details.characterWeight;
    _wzCharSpeciesController.text = details.characterSpecies;
    _wzJournalController.text = details.journalContent;
  }

  PixivSubmissionDetails _currentPixiv({bool inheritGlobal = true}) =>
      _pixiv.copyWith(
        title: _inherit(_pxTitleController.text, _globalTitle, inheritGlobal),
        caption: _inherit(
          _pxCaptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        tags: _inherit(_pxTagsController.text, _globalTags, inheritGlobal),
        series: _pxSeriesController.text,
        translation: _pxTranslationController.text,
        collections: _pxCollectionsController.text,
        publishDate: _pxPublishDateController.text,
        workLanguage: _pxWorkLanguageController.text,
        novelText: _pxNovelTextController.text,
        cover: _pxCoverController.text,
        background: _pxBackgroundController.text,
        survey: _pxSurveyController.text,
        templateSlots: _pxTemplateSlotsController.text,
        recommendedTags: _pxRecommendedTagsController.text,
      );

  void _setPixiv(PixivSubmissionDetails details) {
    _pixiv = details;
    _pxTitleController.text = details.title;
    _pxCaptionController.text = details.caption;
    _pxTagsController.text = details.tags;
    _pxSeriesController.text = details.series;
    _pxTranslationController.text = details.translation;
    _pxCollectionsController.text = details.collections;
    _pxPublishDateController.text = details.publishDate;
    _pxWorkLanguageController.text = details.workLanguage;
    _pxNovelTextController.text = details.novelText;
    _pxCoverController.text = details.cover;
    _pxBackgroundController.text = details.background;
    _pxSurveyController.text = details.survey;
    _pxTemplateSlotsController.text = details.templateSlots;
    _pxRecommendedTagsController.text = details.recommendedTags;
  }

  /// §652: DeviantArt panel state from its controllers
  /// (empty title/description/tags inherit the globals in
  /// previews, §651; the draft stores them raw).
  DeviantArtSubmissionDetails _currentDeviantArt({bool inheritGlobal = true}) =>
      _daDetails.copyWith(
        title: _inherit(_daTitleController.text, _globalTitle, inheritGlobal),
        description: _inherit(
          _daDescriptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        recommendedTags: _inherit(
          _daTagsController.text,
          _globalTags,
          inheritGlobal,
        ),
        gallery: _daGalleryController.text,
        group: _daGroupController.text,
        details: _daDetailsController.text,
        license: _daLicenseController.text,
        legal: _daLegalController.text,
      );

  void _setDeviantArt(
    DeviantArtSubmitType type,
    DeviantArtSubmissionDetails details,
  ) {
    _daSubmitType = type;
    _daDetails = details;
    _daTitleController.text = details.title;
    _daDescriptionController.text = details.description;
    _daTagsController.text = details.recommendedTags;
    _daGalleryController.text = details.gallery;
    _daGroupController.text = details.group;
    _daDetailsController.text = details.details;
    _daLicenseController.text = details.license;
    _daLegalController.text = details.legal;
  }

  FanboxSubmissionDetails _currentFanbox({
    bool inheritGlobal = true,
  }) => _fanbox.copyWith(
    title: _inherit(_fbTitleController.text, _globalTitle, inheritGlobal),
    cover: _fbCoverController.text,
    image: _fbImageController.text,
    text: _inherit(_fbTextController.text, _globalDescription, inheritGlobal),
    schedule: _fbScheduleController.text,
    blogBlocks: _fbBlogBlocksController.text,
    hashtags: _inherit(_fbHashtagsController.text, _globalTags, inheritGlobal),
    customUrl: _fbCustomUrlController.text,
    embedUrl: _fbEmbedUrlController.text,
    fileName: _fbFileNameController.text,
    fileSizeBytes: _file?.size,
    plan: _fanbox.plan.copyWith(
      name: _fbPlanNameController.text,
      amountJpy: int.tryParse(_fbPlanAmountController.text.trim()),
      cover: _fbPlanCoverController.text,
      description: _fbPlanDescriptionController.text,
      discordRole: _fbPlanDiscordController.text,
      fanCard: _fbPlanFanCardController.text,
    ),
  );

  void _setFanbox(FanboxSubmissionDetails details) {
    _fanbox = details;
    _fbTitleController.text = details.title;
    _fbCoverController.text = details.cover;
    _fbImageController.text = details.image;
    _fbTextController.text = details.text;
    _fbScheduleController.text = details.schedule;
    _fbBlogBlocksController.text = details.blogBlocks;
    _fbHashtagsController.text = details.hashtags;
    _fbCustomUrlController.text = details.customUrl;
    _fbEmbedUrlController.text = details.embedUrl;
    _fbFileNameController.text = details.fileName;
    _fbPlanNameController.text = details.plan.name;
    _fbPlanAmountController.text = details.plan.amountJpy?.toString() ?? '';
    _fbPlanCoverController.text = details.plan.cover;
    _fbPlanDescriptionController.text = details.plan.description;
    _fbPlanDiscordController.text = details.plan.discordRole;
    _fbPlanFanCardController.text = details.plan.fanCard;
  }

  WildDreamSubmissionDetails _currentWildDream({bool inheritGlobal = true}) =>
      _wilddream.copyWith(
        title: _inherit(_wdTitleController.text, _globalTitle, inheritGlobal),
        description: _inherit(
          _wdDescriptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        tags: _inherit(_wdTagsController.text, _globalTags, inheritGlobal),
        cover: _wdCoverController.text,
        pages: _wdPagesController.text,
        articleText: _wdArticleController.text,
        videoUrl: _wdVideoUrlController.text,
        species: _wdSpeciesController.text,
        category: _wdCategoryController.text,
        copyright: _wdCopyrightController.text,
        rating: _wdRatingController.text,
        collection: _wdCollectionController.text,
        recentTags: _wdRecentTagsController.text,
        timestamp: _wdTimestampController.text,
        collectionTitle: _inherit(
          _wdCollectionTitleController.text,
          _globalTitle,
          inheritGlobal,
        ),
        defaultSort: _wdDefaultSortController.text,
        translation: _wdTranslationController.text,
        collectionDescription: _inherit(
          _wdCollectionDescriptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        articleSource: _wdArticleSourceController.text,
        articleAuthorization: _wdArticleAuthorizationController.text,
        videoUid: _wdVideoUidController.text,
        videoProfile: _wdVideoProfileController.text,
      );

  void _setWildDream(WildDreamSubmissionDetails details) {
    _wilddream = details;
    _wdTitleController.text = details.title;
    _wdDescriptionController.text = details.description;
    _wdTagsController.text = details.tags;
    _wdCoverController.text = details.cover;
    _wdPagesController.text = details.pages;
    _wdArticleController.text = details.articleText;
    _wdVideoUrlController.text = details.videoUrl;
    _wdSpeciesController.text = details.species;
    _wdCategoryController.text = details.category;
    _wdCopyrightController.text = details.copyright;
    _wdRatingController.text = details.rating;
    _wdCollectionController.text = details.collection;
    _wdRecentTagsController.text = details.recentTags;
    _wdTimestampController.text = details.timestamp;
    _wdCollectionTitleController.text = details.collectionTitle;
    _wdDefaultSortController.text = details.defaultSort;
    _wdTranslationController.text = details.translation;
    _wdCollectionDescriptionController.text = details.collectionDescription;
    _wdArticleSourceController.text = details.articleSource;
    _wdArticleAuthorizationController.text = details.articleAuthorization;
    _wdVideoUidController.text = details.videoUid;
    _wdVideoProfileController.text = details.videoProfile;
  }

  FListSubmissionDetails _currentFList({bool inheritGlobal = true}) =>
      _flist.copyWith(
        name: _inherit(_flNameController.text, _globalTitle, inheritGlobal),
        description: _inherit(
          _flDescriptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        avatar: _flAvatarController.text,
        characterList: _flCharacterListController.text,
        images: _flImagesController.text,
        contactSites: _fListFieldValues(
          'contact',
          fListContactSites,
          _flist.contactSites,
        ),
        sexualDetails: _fListFieldValues(
          'sexual',
          fListSexualDetailFields,
          _flist.sexualDetails,
        ),
        generalDetails: _fListFieldValues(
          'general',
          fListGeneralDetailFields,
          _flist.generalDetails,
        ),
        rpingPreferences: _fListFieldValues(
          'rping',
          fListRpingPreferenceFields,
          _flist.rpingPreferences,
        ),
        kinks: _flKinksController.text,
        customKinks: _flCustomKinksController.text,
      );

  void _setFList(FListSubmissionDetails details) {
    _flist = details;
    _flNameController.text = details.name;
    _flDescriptionController.text = details.description;
    _flAvatarController.text = details.avatar;
    _flCharacterListController.text = details.characterList;
    _flImagesController.text = details.images;
    _flKinksController.text = details.kinks;
    _flCustomKinksController.text = details.customKinks;
    for (final MapEntry<String, TextEditingController> e
        in _flFieldControllers.entries) {
      final int split = e.key.indexOf(':');
      final String prefix = e.key.substring(0, split);
      final String name = e.key.substring(split + 1);
      e.value.text = switch (prefix) {
        'contact' => details.contactSites[name] ?? '',
        'sexual' => details.sexualDetails[name] ?? '',
        'general' => details.generalDetails[name] ?? '',
        _ => details.rpingPreferences[name] ?? '',
      };
    }
  }

  SheezySubmissionDetails _currentSheezy({bool inheritGlobal = true}) =>
      _sheezy.copyWith(
        title: _inherit(_szTitleController.text, _globalTitle, inheritGlobal),
        content: _inherit(
          _szContentController.text,
          _globalDescription,
          inheritGlobal,
        ),
        attributes: _szAttributesController.text,
        customTags: _inherit(
          _szTagsController.text,
          _globalTags,
          inheritGlobal,
        ),
        mainFile: _inherit(
          _szMainFileController.text,
          _file?.name ?? '',
          inheritGlobal,
        ),
        thumbnail: _szThumbnailController.text,
        account: _szAccountController.text,
        uploadedLast24h: int.tryParse(_szUploadedController.text.trim()) ?? 0,
      );

  void _setSheezy(SheezySubmissionDetails details) {
    _sheezy = details;
    _szTitleController.text = details.title;
    _szContentController.text = details.content;
    _szAttributesController.text = details.attributes;
    _szTagsController.text = details.customTags;
    _szMainFileController.text = details.mainFile;
    _szThumbnailController.text = details.thumbnail;
    _szAccountController.text = details.account;
    _szUploadedController.text = '${details.uploadedLast24h}';
  }

  TumblrSubmissionDetails _currentTumblr({
    bool inheritGlobal = true,
  }) => _tumblr.copyWith(
    blog: _tbBlogController.text,
    title: _inherit(_tbTitleController.text, _globalTitle, inheritGlobal),
    body: _inherit(_tbBodyController.text, _globalDescription, inheritGlobal),
    tags: _inherit(_tbTagsController.text, _globalTags, inheritGlobal),
    sourceUrl: _inherit(_tbSourceController.text, _globalSource, inheritGlobal),
    blocks: _tbBlocksController.text,
    schedule: _tbScheduleController.text,
  );

  void _setTumblr(TumblrSubmissionDetails details) {
    _tumblr = details;
    _tbBlogController.text = details.blog;
    _tbTitleController.text = details.title;
    _tbBodyController.text = details.body;
    _tbTagsController.text = details.tags;
    _tbSourceController.text = details.sourceUrl;
    _tbBlocksController.text = details.blocks;
    _tbScheduleController.text = details.schedule;
  }

  PawpalzSubmissionDetails _currentPawpalz({bool inheritGlobal = true}) =>
      _pawpalz.copyWith(
        text: _inherit(
          _ppTextController.text,
          _globalDescription,
          inheritGlobal,
        ),
        linkUrl: _inherit(_ppLinkController.text, _globalSource, inheritGlobal),
        pollOptions: _ppPollController.text,
        group: _ppGroupController.text,
        artistCredit: _ppArtistController.text,
        tags: _inherit(_ppTagsController.text, _globalTags, inheritGlobal),
      );
  void _setPawpalz(PawpalzSubmissionDetails d) {
    _pawpalz = d;
    _ppTextController.text = d.text;
    _ppLinkController.text = d.linkUrl;
    _ppPollController.text = d.pollOptions;
    _ppGroupController.text = d.group;
    _ppArtistController.text = d.artistCredit;
    _ppTagsController.text = d.tags;
  }

  ChannelDestinationDetails _currentChannels({bool inheritGlobal = true}) =>
      _channels.copyWith(
        telegramChannel: _tgChannelController.text,
        telegramCaption: _inherit(
          _tgCaptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        telegramHashtags: _inherit(
          _tgTagsController.text,
          _globalTags,
          inheritGlobal,
        ),
        telegramSecretConfigured:
            _channels.telegramSecretConfigured ||
            _tgSecretController.text.trim().isNotEmpty,
        discordChannel: _dcChannelController.text,
        discordMessage: _inherit(
          _dcMessageController.text,
          _globalDescription,
          inheritGlobal,
        ),
        discordSecretConfigured:
            _channels.discordSecretConfigured ||
            _dcSecretController.text.trim().isNotEmpty,
      );

  void _setChannels(ChannelDestinationDetails details) {
    _channels = details;
    _tgChannelController.text = details.telegramChannel;
    _tgCaptionController.text = details.telegramCaption;
    _tgTagsController.text = details.telegramHashtags;
    _dcChannelController.text = details.discordChannel;
    _dcMessageController.text = details.discordMessage;
    // Secrets are never restored from a draft.
    _tgSecretController.clear();
    _dcSecretController.clear();
  }

  NewgroundsSubmissionDetails _currentNewgrounds({
    bool inheritGlobal = true,
  }) => _newgrounds.copyWith(
    title: _inherit(_ngControllers['title']!.text, _globalTitle, inheritGlobal),
    shortDescription: _inherit(
      _ngControllers['short']!.text,
      _globalDescription,
      inheritGlobal,
    ),
    mainFile: _ngControllers['file']!.text,
    fileSizeBytes: _file?.size,
    icon: _ngControllers['icon']!.text,
    genre: _ngControllers['genre']!.text,
    commentary: _inherit(
      _ngControllers['commentary']!.text,
      _globalDescription,
      inheritGlobal,
    ),
    tags: _inherit(_ngControllers['tags']!.text, _globalTags, inheritGlobal),
    advanced: _ngControllers['advanced']!.text,
    awards: _ngControllers['awards']!.text,
    projectVars: _ngControllers['vars']!.text,
    scheduleDate: _ngControllers['date']!.text,
    scheduleTimezone: _ngControllers['tz']!.text,
    template: _ngControllers['template']!.text,
    credits: _ngControllers['credits']!.text,
    team: _ngControllers['team']!.text,
    preview: _ngControllers['preview']!.text,
    api: _ngControllers['api']!.text,
  );

  void _setNewgrounds(NewgroundsSubmissionDetails details) {
    _newgrounds = details;
    _ngControllers['title']!.text = details.title;
    _ngControllers['short']!.text = details.shortDescription;
    _ngControllers['file']!.text = details.mainFile;
    _ngControllers['icon']!.text = details.icon;
    _ngControllers['genre']!.text = details.genre;
    _ngControllers['commentary']!.text = details.commentary;
    _ngControllers['tags']!.text = details.tags;
    _ngControllers['advanced']!.text = details.advanced;
    _ngControllers['awards']!.text = details.awards;
    _ngControllers['vars']!.text = details.projectVars;
    _ngControllers['date']!.text = details.scheduleDate;
    _ngControllers['tz']!.text = details.scheduleTimezone;
    _ngControllers['template']!.text = details.template;
    _ngControllers['credits']!.text = details.credits;
    _ngControllers['team']!.text = details.team;
    _ngControllers['preview']!.text = details.preview;
    _ngControllers['api']!.text = details.api;
    _ngControllers['images']!.text = '${details.commentaryImages}';
    _ngControllers['embeds']!.text = '${details.commentaryEmbeds}';
    _ngControllers['origin']!.text = details.originalOrScouted;
    _ngControllers['kbps']!.text = details.bitrateKbps?.toString() ?? '';
    _ngControllers['khz']!.text = details.sampleRateKhz?.toString() ?? '';
    _ngControllers['ownership']!.text = details.ownership;
    _ngControllers['cc']!.text = details.creativeCommons;
    _ngControllers['usage']!.text = details.usage;
    _ngControllers['mood']!.text = details.mood;
  }

  ItakuSubmissionDetails _currentItaku({bool inheritGlobal = true}) =>
      _itaku.copyWith(
        title: _inherit(_itTitleController.text, _globalTitle, inheritGlobal),
        description: _inherit(
          _itDescriptionController.text,
          _globalDescription,
          inheritGlobal,
        ),
        tags: _inherit(_itTagsController.text, _globalTags, inheritGlobal),
        commissionInfo: _itCommissionController.text,
        tagName: _itTagNameController.text,
        suggestedTags: _itSuggestedTagsController.text,
        tagSets: _itTagSetsController.text,
        existingImages: _itExistingImagesController.text,
        imageSearch: _itImageSearchController.text,
        folders: _itFoldersController.text,
        contentWarning: _itContentWarningController.text,
        pollQuestion: _itPollQuestionController.text,
        pollOptions: _itPollOptionsController.text,
        currency: _itCurrencyController.text,
        priceMin: _itPriceMinController.text,
        priceMax: _itPriceMaxController.text,
        references: _itReferencesController.text,
        slots: _itSlotsController.text,
        hours: _itHoursController.text,
        example: _itExampleController.text,
        tagCategory: _itTagCategoryController.text,
        tagParent: _itTagParentController.text,
        tagSynonym: _itTagSynonymController.text,
        tagWarning: _itTagWarningController.text,
        history: _itHistoryController.text,
      );

  void _setItaku(ItakuSubmissionDetails details) {
    _itaku = details;
    _itTitleController.text = details.title;
    _itDescriptionController.text = details.description;
    _itTagsController.text = details.tags;
    _itCommissionController.text = details.commissionInfo;
    _itTagNameController.text = details.tagName;
    _itSuggestedTagsController.text = details.suggestedTags;
    _itTagSetsController.text = details.tagSets;
    _itExistingImagesController.text = details.existingImages;
    _itImageSearchController.text = details.imageSearch;
    _itFoldersController.text = details.folders;
    _itContentWarningController.text = details.contentWarning;
    _itPollQuestionController.text = details.pollQuestion;
    _itPollOptionsController.text = details.pollOptions;
    _itCurrencyController.text = details.currency;
    _itPriceMinController.text = details.priceMin;
    _itPriceMaxController.text = details.priceMax;
    _itReferencesController.text = details.references;
    _itSlotsController.text = details.slots;
    _itHoursController.text = details.hours;
    _itExampleController.text = details.example;
    _itTagCategoryController.text = details.tagCategory;
    _itTagParentController.text = details.tagParent;
    _itTagSynonymController.text = details.tagSynonym;
    _itTagWarningController.text = details.tagWarning;
    _itHistoryController.text = details.history;
  }

  E621UploadDetails _currentE621() => _e621.copyWith(
    fileUrl: _e6FileUrlController.text,
    artists: _e6ArtistsController.text,
    contributors: _e6ContributorsController.text,
    characterSex: _e6SexController.text,
    characterCount: _e6CountController.text,
    characterNames: _e6NamesController.text,
    bodyTypes: _e6BodyController.text,
    species: _e6SpeciesController.text,
    contentious: _e6ContentiousController.text,
    otherTags: _e6OtherTagsController.text,
    parentId: _e6ParentController.text,
  );

  /// §642: Fetch link — validates the direct image link and
  /// previews it whole; the Philomena upload sends it as the
  /// API `url` parameter instead of a file.
  void _fetchLink() {
    final String link = _fetchController.text.trim();
    final String? error = validatePhilomenaFetchLink(link);
    setState(() {
      if (error != null) {
        _formErrors = [error];
      } else {
        _fetchUrl = link;
        _file = null;
        _formErrors = [];
      }
    });
  }

  /// §642: the tag controller the Derpibooru groups edit —
  /// the selected Philomena account's per-source field in
  /// per-source mode, else the shared field.
  TextEditingController _philomenaTagController(List<Identity> selected) {
    if (_tagMode == UploadTagMode.perSource) {
      for (final Identity identity in selected) {
        if (isPhilomenaHost(identity.host)) {
          return _perSourceController(identity);
        }
      }
    }
    return _tagsController;
  }

  /// §642 plain/save/load/clear: the Derpibooru preset kept
  /// locally (tags, description, sources, rating, anonymous,
  /// fetch link).
  Future<void> _savePhilomenaPreset() async {
    final PhilomenaUploadPreset preset = PhilomenaUploadPreset(
      tags: _tagsController.text,
      description: _descriptionController.text,
      sources: _sourcesController.text,
      rating: _rating,
      anonymous: _anonymous,
      fetchLink: _fetchUrl ?? _fetchController.text.trim(),
    );
    await context.read<AppStorage>().preferences.setString(
      philomenaUploadPresetKey,
      jsonEncode(preset.toJson()),
    );
    _snack('Derpibooru preset saved.');
  }

  void _loadPhilomenaPreset() {
    final String? raw = context.read<AppStorage>().preferences.getString(
      philomenaUploadPresetKey,
    );
    if (raw == null) {
      _snack('No saved Derpibooru preset yet — Save first.');
      return;
    }
    final PhilomenaUploadPreset preset = PhilomenaUploadPreset.fromJson(
      (jsonDecode(raw) as Map).cast<String, dynamic>(),
    );
    setState(() {
      _tagsController.text = preset.tags;
      _descriptionController.text = preset.description;
      _sourcesController.text = preset.sources;
      if (philomenaUploadRatings.contains(preset.rating)) {
        _rating = preset.rating;
      }
      _anonymous = preset.anonymous;
      _fetchController.text = preset.fetchLink;
      _fetchUrl = validatePhilomenaFetchLink(preset.fetchLink) == null
          ? preset.fetchLink
          : null;
      if (_fetchUrl != null) _file = null;
      _formErrors = [];
    });
    _snack('Derpibooru preset loaded.');
  }

  Future<void> _clearPhilomenaPreset() async {
    await context.read<AppStorage>().preferences.remove(
      philomenaUploadPresetKey,
    );
    _snack('Saved Derpibooru preset cleared.');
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
    // §652: back walks the flow steps first, keeping fields.
    if (_step == 2) {
      setState(() => _step = _extra != null ? 0 : 1);
      return;
    }
    if (_step == 1) {
      setState(() => _step = 0);
      return;
    }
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

  /// §652: draft items with every source panel carried on
  /// the first one. A single/extra form with no series items
  /// still gets one carrier item, so panel fields (FANBOX
  /// Plan, Itaku Commission, F-List character…) survive a
  /// draft save instead of vanishing with the empty list.
  List<UploadMultiItem> _draftItems(String? storedFileName) {
    UploadMultiItem withPanels(UploadMultiItem item) => item.copyWith(
      inkbunny: _currentInkbunny(inheritGlobal: false).toJsonString(),
      weasyl: _currentWeasyl(inheritGlobal: false).toJsonString(),
      itaku: _currentItaku(inheritGlobal: false).toJsonString(),
      pixiv: _currentPixiv(inheritGlobal: false).toJsonString(),
      fanbox: _currentFanbox(inheritGlobal: false).toJsonString(),
      wilddream: _currentWildDream(inheritGlobal: false).toJsonString(),
      flist: _currentFList(inheritGlobal: false).toJsonString(),
      sheezy: _currentSheezy(inheritGlobal: false).toJsonString(),
      tumblr: _currentTumblr(inheritGlobal: false).toJsonString(),
      channels: _currentChannels(inheritGlobal: false).toJsonString(),
      newgrounds: _currentNewgrounds(inheritGlobal: false).toJsonString(),
      pawpalz: _currentPawpalz(inheritGlobal: false).toJsonString(),
      deviantart: deviantArtDraftJson(
        _daSubmitType,
        _currentDeviantArt(inheritGlobal: false),
      ),
      submitExtra: _extra?.name ?? '',
    );
    if (_multiItems.isEmpty) {
      return [withPanels(UploadMultiItem(fileName: storedFileName ?? ''))];
    }
    return [
      for (int i = 0; i < _multiItems.length; i++)
        i == 0 ? withPanels(_multiItems[i].toItem()) : _multiItems[i].toItem(),
    ];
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
      contentType: _contentType,
      thumbnail: _thumbnail,
      tagMode: _tagMode,
      perSourceTags: {
        for (final MapEntry<int, TextEditingController> e
            in _perSourceTagControllers.entries)
          e.key: e.value.text,
      },
      multiUpload: _multiUpload,
      multiItems: _draftItems(storedFileName),
      publishImmediately: _publishImmediately,
      applyRatingAll: _applyRatingAll,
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
    // §642: store every series file; the draft's single
    // file_name stays the first item for older readers.
    if (_multiUpload) {
      final Set<String> keep = {};
      for (final _MultiEntry entry in _multiItems) {
        final PlatformFile? itemFile = entry.file;
        if (itemFile == null) {
          if (entry.storedFileName != null) keep.add(entry.storedFileName!);
          continue;
        }
        final bool isStoredCopy =
            itemFile.path != null &&
            entry.storedFileName != null &&
            itemFile.path!.endsWith(entry.storedFileName!);
        if (!isStoredCopy) {
          entry.storedFileName = await _storePickedDraftFile(itemFile);
        }
        keep.add(entry.storedFileName!);
      }
      // Drop stored copies of items removed since loading.
      for (final String old in _loadedMultiFileNames) {
        if (!keep.contains(old)) {
          await _repository.deleteLocalDraftFile(old);
        }
      }
      _loadedMultiFileNames
        ..clear()
        ..addAll(keep);
      storedFileName = _multiItems.isEmpty
          ? storedFileName
          : _multiItems.first.storedFileName;
    }
    if (!_multiUpload &&
        file != null &&
        (file.path != null || file.bytes != null)) {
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
    } else if (!_multiUpload && file == null && storedFileName != null) {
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
  Future<void> _loadDraft(UploadDraft draft, List<Identity> listed) async {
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
    final UploadFormData data = formDataFromDraft(draft);
    // §642: restore every series file from the drafts folder;
    // a lost one stays as a missing slot to re-pick/remove.
    final List<_MultiEntry> multiEntries = [];
    for (final UploadMultiItem item in data.multiItems) {
      PlatformFile? itemFile;
      if (item.fileName.isNotEmpty) {
        final File? local = await _repository.localDraftFile(item.fileName);
        if (local != null) {
          itemFile = PlatformFile(
            name: item.fileName,
            path: local.path,
            size: await local.length(),
          );
        }
      }
      multiEntries.add(
        _MultiEntry(
          file: itemFile,
          storedFileName: item.fileName.isEmpty ? null : item.fileName,
          item: item,
        ),
      );
    }
    if (!mounted) return;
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
      _contentType = data.contentType;
      // §643: reopen the FurAffinity type from the content
      // type + implied category saved on the draft.
      _faType = switch (data.contentType) {
        UploadContentType.writing =>
          _faCategory == '14'
              ? FurAffinitySubmissionType.poetry
              : FurAffinitySubmissionType.story,
        UploadContentType.music => FurAffinitySubmissionType.music,
        _ => FurAffinitySubmissionType.artwork,
      };
      _thumbnail = data.thumbnail;
      _tagMode = data.tagMode;
      _multiUpload = data.multiUpload;
      _publishImmediately = data.publishImmediately;
      final InkbunnySubmissionDetails? ibDetails = data.multiItems.isEmpty
          ? null
          : InkbunnySubmissionDetails.fromJsonString(
              data.multiItems.first.inkbunny,
            );
      if (ibDetails != null) _setInkbunny(ibDetails);
      final WeasylSubmissionDetails? wzDetails = data.multiItems.isEmpty
          ? null
          : WeasylSubmissionDetails.fromJsonString(
              data.multiItems.first.weasyl,
            );
      if (wzDetails != null) _setWeasyl(wzDetails);
      final ItakuSubmissionDetails? itDetails = data.multiItems.isEmpty
          ? null
          : ItakuSubmissionDetails.fromJsonString(data.multiItems.first.itaku);
      if (itDetails != null) _setItaku(itDetails);
      final PixivSubmissionDetails? pxDetails = data.multiItems.isEmpty
          ? null
          : PixivSubmissionDetails.fromJsonString(data.multiItems.first.pixiv);
      if (pxDetails != null) _setPixiv(pxDetails);
      final FanboxSubmissionDetails? fbDetails = data.multiItems.isEmpty
          ? null
          : FanboxSubmissionDetails.fromJsonString(
              data.multiItems.first.fanbox,
            );
      if (fbDetails != null) _setFanbox(fbDetails);
      final WildDreamSubmissionDetails? wdDetails = data.multiItems.isEmpty
          ? null
          : WildDreamSubmissionDetails.fromJsonString(
              data.multiItems.first.wilddream,
            );
      if (wdDetails != null) _setWildDream(wdDetails);
      final FListSubmissionDetails? flDetails = data.multiItems.isEmpty
          ? null
          : FListSubmissionDetails.fromJsonString(data.multiItems.first.flist);
      if (flDetails != null) _setFList(flDetails);
      final SheezySubmissionDetails? szDetails = data.multiItems.isEmpty
          ? null
          : SheezySubmissionDetails.fromJsonString(
              data.multiItems.first.sheezy,
            );
      if (szDetails != null) _setSheezy(szDetails);
      final TumblrSubmissionDetails? tbDetails = data.multiItems.isEmpty
          ? null
          : TumblrSubmissionDetails.fromJsonString(
              data.multiItems.first.tumblr,
            );
      if (tbDetails != null) _setTumblr(tbDetails);
      final ChannelDestinationDetails? chDetails = data.multiItems.isEmpty
          ? null
          : ChannelDestinationDetails.fromJsonString(
              data.multiItems.first.channels,
            );
      if (chDetails != null) _setChannels(chDetails);
      final NewgroundsSubmissionDetails? ngDetails = data.multiItems.isEmpty
          ? null
          : NewgroundsSubmissionDetails.fromJsonString(
              data.multiItems.first.newgrounds,
            );
      if (ngDetails != null) _setNewgrounds(ngDetails);
      final PawpalzSubmissionDetails? ppDetails = data.multiItems.isEmpty
          ? null
          : PawpalzSubmissionDetails.fromJsonString(
              data.multiItems.first.pawpalz,
            );
      if (ppDetails != null) _setPawpalz(ppDetails);
      final ({DeviantArtSubmitType type, DeviantArtSubmissionDetails details})?
      daDraft = data.multiItems.isEmpty
          ? null
          : deviantArtDraftFromJson(data.multiItems.first.deviantart);
      if (daDraft != null) _setDeviantArt(daDraft.type, daDraft.details);
      _applyRatingAll = data.applyRatingAll;
      for (final _MultiEntry entry in _multiItems) {
        entry.dispose();
      }
      _multiItems
        ..clear()
        ..addAll(multiEntries);
      _loadedMultiFileNames
        ..clear()
        ..addAll(
          data.multiItems
              .map((item) => item.fileName)
              .where((name) => name.isNotEmpty),
        );
      for (final MapEntry<int, String> e in data.perSourceTags.entries) {
        (_perSourceTagControllers[e.key] ??= TextEditingController()).text =
            e.value;
      }
      _selectedTargets
        ..clear()
        ..addAll(
          data.targetIds.where(
            (id) => listed.any(
              (identity) =>
                  identity.id == id &&
                  isUploadTargetSelectable(
                    identity,
                    contentType: data.contentType,
                    multiUpload: data.multiUpload,
                    rating: data.rating,
                  ),
            ),
          ),
        );
      _targets.clear();
      _formErrors = [];
      // §652: a loaded draft already made its choices, so it
      // opens on the form — extra drafts on their category.
      _extra = _inferExtra(
        listed,
        data.multiItems.isEmpty ? '' : data.multiItems.first.submitExtra,
      );
      _step = 2;
    });
    unawaited(_probeFileDimensions(file));
    // Load the FA folders for a selected FA target, so the folder
    // picker is ready (the checkbox tap normally does this).
    for (final Identity identity in listed) {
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
        content: Text(
          context.tr(
            'This deletes the draft and its saved file. This cannot be undone.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('Delete')),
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
  Future<void> _uploadNow(UploadDraft draft, List<Identity> listed) async {
    await _loadDraft(draft, listed);
    if (!mounted) return;
    if (_multiUpload
        ? _multiItems.where((e) => e.file != null).length < 2
        : _file == null) {
      _snack(
        _multiUpload
            ? 'Pick at least 2 files for the series.'
            : 'Pick a file first.',
      );
      return;
    }
    final List<Identity> targets = _eligibleTargets(
      listed,
    ).where((identity) => _selectedTargets.contains(identity.id)).toList();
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

  List<String> _tagsWithRatingFor(Identity identity) =>
      _adaptationFor(identity).tags;

  /// §641: the canonical form adapted to this destination's
  /// equivalents — the preview and the upload both read this.
  /// §651: per-source title/description/tags override the
  /// globals only when written; empty inherits the global.
  String _effectiveTitleFor(Identity identity) {
    final String host = identity.host;
    final String perSource = isDeviantArtHost(host)
        ? _daTitleController.text
        : isWeasylHost(host)
        ? _wzTitleController.text
        : isInkbunnyHost(host)
        ? _ibTitleController.text
        : isItakuHost(host)
        ? _itTitleController.text
        : isPixivHost(host)
        ? _pxTitleController.text
        : isFanboxHost(host)
        ? _fbTitleController.text
        : isWildDreamHost(host)
        ? _wdTitleController.text
        : isSheezyHost(host)
        ? _szTitleController.text
        : isTumblrHost(host)
        ? _tbTitleController.text
        : isNewgroundsHost(host)
        ? _ngControllers['title']!.text
        : isFListHost(host)
        ? _flNameController.text
        : '';
    return uploadFieldOrGlobal(perSource, _globalTitle);
  }

  String _effectiveDescriptionFor(Identity identity) {
    final String host = identity.host;
    final String perSource = isDeviantArtHost(host)
        ? _daDescriptionController.text
        : isWeasylHost(host)
        ? _wzDescriptionController.text
        : isInkbunnyHost(host)
        ? _ibDescriptionController.text
        : isItakuHost(host)
        ? _itDescriptionController.text
        : isPixivHost(host)
        ? _pxCaptionController.text
        : isFanboxHost(host)
        ? _fbTextController.text
        : isWildDreamHost(host)
        ? _wdDescriptionController.text
        : isSheezyHost(host)
        ? _szContentController.text
        : isTumblrHost(host)
        ? _tbBodyController.text
        : isNewgroundsHost(host)
        ? _ngControllers['commentary']!.text
        : isFListHost(host)
        ? _flDescriptionController.text
        : isPawpalzHost(host)
        ? _ppTextController.text
        : '';
    return uploadFieldOrGlobal(perSource, _globalDescription);
  }

  String _effectiveTagTextFor(Identity identity) {
    final String host = identity.host;
    final String perSource = isDeviantArtHost(host)
        ? _daTagsController.text
        : isWeasylHost(host)
        ? _wzTagsController.text
        : isInkbunnyHost(host)
        ? _ibKeywordsController.text
        : isItakuHost(host)
        ? _itTagsController.text
        : isPixivHost(host)
        ? _pxTagsController.text
        : isFanboxHost(host)
        ? _fbHashtagsController.text
        : isWildDreamHost(host)
        ? _wdTagsController.text
        : isSheezyHost(host)
        ? _szTagsController.text
        : isTumblrHost(host)
        ? _tbTagsController.text
        : isNewgroundsHost(host)
        ? _ngControllers['tags']!.text
        : isPawpalzHost(host)
        ? _ppTagsController.text
        : '';
    return uploadFieldOrGlobal(perSource, _tagTextFor(identity));
  }

  UploadAdaptation _adaptationFor(Identity identity) => adaptUploadForHost(
    host: identity.host,
    contentType: _contentType,
    rating: _rating,
    title: _effectiveTitleFor(identity),
    description: _effectiveDescriptionFor(identity),
    sources: parsePhilomenaUploadSources(_sourcesController.text),
    tagText: _effectiveTagTextFor(identity),
    anonymous: _anonymous,
    thumbnailChosen: _thumbnail != null,
    fileName: _file?.name ?? '',
  );

  Future<void> _upload(List<Identity> targets) async {
    final PlatformFile? file = _file;
    final List<String> errors = [];
    final bool hasDanbooru = targets.any(
      (target) => isDanbooruUploadHost(target.host),
    );
    final bool hasFurAffinity = _hasFurAffinityTarget(targets);
    if (_multiUpload) {
      // §642: series validation — at least 2 readable files,
      // every target's multi cap/format rules.
      final List<_MultiEntry> readable = _multiItems
          .where((e) => e.file != null)
          .toList();
      if (readable.length != _multiItems.length) {
        errors.add(
          'Some series files are missing — re-pick or remove '
          'those slots before uploading.',
        );
      }
      if (readable.length < 2) {
        errors.add(
          'Multi-upload needs at least 2 files — add another '
          'file or turn multi-upload off.',
        );
      }
      for (final Identity target in targets) {
        final String? error = validateUploadMultiForTarget(
          identity: target,
          type: _contentType,
          files: [
            for (final _MultiEntry e in readable)
              (fileName: e.file!.name, fileSize: e.file!.size),
          ],
        );
        if (error != null) errors.add('${target.host}: $error');
      }
    } else if (file == null && _fetchUrl == null) {
      errors.add('Pick a file first, or Fetch a direct image link.');
    } else if (file == null) {
      // §642 Fetch link: Philomena-only alternative to the
      // file; other targets need the picked file.
      for (final Identity target in targets) {
        if (!isPhilomenaHost(target.host)) {
          errors.add(
            '${target.host}: Fetch link only uploads to '
            'Derpibooru/Philomena — pick the file for this '
            'source or deselect it.',
          );
        }
      }
      final String? fetchError = validatePhilomenaFetchLink(_fetchUrl!);
      if (fetchError != null) errors.add(fetchError);
    } else {
      // §640: validate type/format/size per target. The file
      // only needs to be valid for at least one selected
      // target; each target re-validates before its own
      // upload, so a file one site rejects still reaches the
      // sites that accept it.
      final List<String> fileErrors = [
        for (final Identity target in targets)
          if (validateUploadFileForTarget(
                identity: target,
                type: _contentType,
                fileName: file.name,
                fileSize: file.size,
              )
              case final String error)
            '${target.host}: $error',
      ];
      if (targets.isNotEmpty && fileErrors.length == targets.length) {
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
    // §640: tag validation per target (its own field in
    // per-source mode).
    for (final Identity target in targets) {
      if (isPhilomenaHost(target.host)) {
        final String? tagsError = validatePhilomenaUploadTags(
          _tagsWithRatingFor(target),
        );
        if (tagsError != null) errors.add('${target.host}: $tagsError');
        final String? sourcesError = validatePhilomenaUploadSourcesText(
          _sourcesController.text,
        );
        if (sourcesError != null) {
          errors.add('${target.host}: $sourcesError');
        }
      }
      if (isDanbooruUploadHost(target.host)) {
        // §643: blep.art (and e926) share the e621 form,
        // including the min-10 general tags rule.
        errors.addAll(
          _currentE621().problems.map((problem) => '${target.host}: $problem'),
        );
        final String? tagsError = validateDanbooruUploadTags(
          _danbooruTagsFor(target),
        );
        if (tagsError != null) errors.add('${target.host}: $tagsError');
      }
    }
    if (targets.any((target) => isDeviantArtHost(target.host)) &&
        _daSubmitType.blockReason != null) {
      errors.add('DeviantArt: ${_daSubmitType.blockReason}');
    }
    if (hasFurAffinity) {
      final String? titleError = validateFurAffinityUploadTitle(
        _adaptationFor(
              targets.firstWhere((target) => isFurAffinityHost(target.host)),
            ).title ??
            '',
      );
      if (titleError != null) errors.add(titleError);
      final String? keywordsError = validateFurAffinityUploadKeywords(
        _faKeywordsFor(
          targets.firstWhere((target) => isFurAffinityHost(target.host)),
        ),
      );
      if (keywordsError != null) errors.add(keywordsError);
      // §643: optional custom thumbnail must be jpg/png/gif
      // for every FurAffinity type; a .txt Story/Poetry file
      // must be UTF-8 (checked when its bytes are at hand).
      final String? thumbnailError = validateFurAffinityUploadThumbnail(
        _thumbnail?.value,
      );
      if (thumbnailError != null) errors.add(thumbnailError);
      if (file != null) {
        final String? utf8Error = furAffinityUtf8Problem(
          fileName: file.name,
          bytes: file.bytes,
        );
        if (utf8Error != null) errors.add(utf8Error);
      }
    }
    if (errors.isNotEmpty) {
      setState(() => _formErrors = errors);
      return;
    }
    // Fetch-link uploads have no local file; only the
    // Philomena branch below runs for them (validated above).
    final PlatformFile? uploadFile =
        file ??
        (_multiUpload
            ? _multiItems.firstWhere((e) => e.file != null).file
            : null);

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
        // §640/§642: final per-target type/format/size gate
        // (multi gate covers every series file).
        final String? gateError = (!_multiUpload && uploadFile == null)
            ? null
            : _multiUpload
            ? validateUploadMultiForTarget(
                identity: target,
                type: _contentType,
                files: [
                  for (final _MultiEntry e in _multiItems)
                    if (e.file != null)
                      (fileName: e.file!.name, fileSize: e.file!.size),
                ],
              )
            : validateUploadFileForTarget(
                identity: target,
                type: _contentType,
                fileName: uploadFile!.name,
                fileSize: uploadFile.size,
              );
        if (gateError != null) {
          setState(() {
            state.status = _TargetStatus.failed;
            state.error = gateError;
          });
          continue;
        }
        if (isPhilomenaHost(target.host)) {
          final UploadAdaptation adapted = _adaptationFor(target);
          final PhilomenaUploadResult result = await _uploadClientFor(target)
              .uploadPhilomena(
                file: uploadFile == null ? null : await _multipartFile(),
                fetchUrl: uploadFile == null ? _fetchUrl : null,
                tags: adapted.tags,
                description: adapted.description,
                sources: adapted.sources,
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
            fileName: uploadFile!.name,
            fileSize: uploadFile.size,
          );
          if (fileError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError;
            });
            continue;
          }
          final UploadAdaptation adapted = _adaptationFor(target);
          final E621UploadDetails e621Details = _currentE621();
          final DanbooruUploadResult result = await _uploadClientFor(target)
              .uploadDanbooru(
                file: await _multipartFile(),
                tags: _danbooruTagsFor(target),
                rating: danbooruRatingLetter(_rating),
                description: adapted.description,
                sources: e621Details.noSource
                    ? const []
                    : [
                        ...adapted.sources,
                        if (e621Details.fileUrl.trim().isNotEmpty &&
                            !adapted.sources.contains(
                              e621Details.fileUrl.trim(),
                            ))
                          e621Details.fileUrl.trim(),
                      ],
                parentId: e621Details.parentId,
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
            fileName: uploadFile!.name,
            fileSize: uploadFile.size,
          );
          if (fileError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError;
            });
            continue;
          }
          final UploadAdaptation adapted = _adaptationFor(target);
          final FurAffinityUploadResult result = await _uploadClientFor(target)
              .uploadFurAffinity(
                file: await _multipartFile(),
                title: adapted.title ?? '',
                keywords: adapted.tags,
                rating: furAffinityRatingValue(_rating),
                description: adapted.description,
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
            fileName: uploadFile!.name,
            fileSize: uploadFile.size,
          );
          final UploadAdaptation adapted = _adaptationFor(target);
          final List<String> blueskyTags = adapted.tags;
          final String text = adapted.description;
          final String? textError = validateBlueskyUploadText(text);
          if (fileError != null || textError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError ?? textError;
            });
            continue;
          }
          final BlueskyUploadResult result;
          if (_multiUpload) {
            // §642: one post, every series image in order,
            // per-item title as alt, series+item tags merged.
            final List<BlueskyUploadImage> images = [];
            for (final _MultiEntry entry in _multiItems) {
              final PlatformFile itemFile = entry.file!;
              images.add((
                bytes:
                    itemFile.bytes ?? await File(itemFile.path!).readAsBytes(),
                fileName: itemFile.name,
                altText: entry.titleController.text.trim().isNotEmpty
                    ? entry.titleController.text.trim()
                    : (adapted.title ?? description),
              ));
            }
            result = await _uploadClientFor(target).uploadBlueskyMulti(
              images: images,
              text: text,
              tags: mergedUploadMultiTags(
                seriesTags: blueskyTags,
                items: [for (final _MultiEntry e in _multiItems) e.toItem()],
              ),
              ratingWord: _rating,
              options: _blueskyOptions.copyWith(
                replyListUri: _blueskyListController.text.trim(),
              ),
              onSendProgress: (int sent, int total) {
                if (!mounted || total <= 0) return;
                setState(() => state.progress = sent / total);
              },
              cancelToken: token,
            );
          } else {
            final List<int> bytes =
                uploadFile.bytes ?? await File(uploadFile.path!).readAsBytes();
            result = await _uploadClientFor(target).uploadBluesky(
              bytes: bytes,
              fileName: uploadFile.name,
              text: text,
              tags: blueskyTags,
              ratingWord: _rating,
              options: _blueskyOptions.copyWith(
                replyListUri: _blueskyListController.text.trim(),
              ),
              altText: _blueskyAltController.text.trim().isNotEmpty
                  ? _blueskyAltController.text.trim()
                  : (adapted.title ?? description),
              onSendProgress: (int sent, int total) {
                if (!mounted || total <= 0) return;
                setState(() => state.progress = sent / total);
              },
              cancelToken: token,
            );
          }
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
            fileName: uploadFile!.name,
            fileSize: uploadFile.size,
          );
          if (fileError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError;
            });
            continue;
          }
          final UploadAdaptation adapted = _adaptationFor(target);
          final DeviantArtUploadResult result = await _uploadClientFor(target)
              .uploadDeviantArt(
                file: await _multipartFile(),
                fileName: uploadFile.name,
                title: adapted.title ?? '',
                description: adapted.description,
                tags: adapted.tags,
                sources: const [],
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
  List<String> _danbooruTagsFor(Identity identity) {
    final List<String> tags = [..._adaptationFor(identity).tags];
    for (final String tag in _currentE621().composedTags) {
      if (!tags.contains(tag)) tags.add(tag);
    }
    return tags;
  }

  /// The form's tags as FurAffinity keywords: underscores kept,
  /// Philomena rating words stripped (the rating travels
  /// separately as the finalize `rating` value).
  List<String> _faKeywordsFor(Identity identity) =>
      _adaptationFor(identity).tags;

  /// §643: the FurAffinity finalize step as it will be sent
  /// (same builder as the client), for the panel preview.
  FurAffinityFinalizePreview _faFinalizePreview(List<Identity> selected) {
    final Identity? fa = selected
        .where((identity) => isFurAffinityHost(identity.host))
        .firstOrNull;
    final UploadAdaptation? adapted = fa == null ? null : _adaptationFor(fa);
    return FurAffinityFinalizePreview(
      type: _faType,
      title: adapted?.title ?? _titleController.text,
      description: adapted?.description ?? _descriptionController.text,
      keywords:
          adapted?.tags ?? parseFurAffinityUploadKeywords(_tagsController.text),
      ratingWord: _rating,
      category: _faCategory,
      theme: _faTheme,
      species: _faSpecies,
      gender: _faGender,
      folderIds: _faFolderIds.toList(),
      folderLabels: [
        for (final FurAffinityFolder folder in _faFolders)
          if (_faFolderIds.contains(folder.value)) folder.label,
      ],
      newFolderName: _faNewFolderController.text,
      scrap: _faScrap,
      lockComments: _faLockComments,
    );
  }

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
        subtitle: Text(
          context.tr(
            'Title, tags and description were filled in from the finished work. Pick the file by hand — after a successful upload the work is marked published with the post link.',
          ),
        ),
      ),
    );
  }

  /// "Scheduled uploads due" card, shown at the top when drafts
  /// whose time has come exist. Scheduling is in-app only: nothing
  /// uploads by itself — the user sends each due draft by hand
  /// from here.
  Widget _dueDraftsCard(List<Identity> listed) {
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
                ListTile(
                  leading: Icon(Icons.schedule),
                  title: Text(context.tr('Scheduled uploads due')),
                  subtitle: Text(
                    context.tr(
                      'Scheduled uploads do not run by themselves — send each one by hand from here.',
                    ),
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
                              : () => _uploadNow(draft, listed),
                          child: Text(context.tr('Upload now')),
                        ),
                        TextButton(
                          onPressed: _uploading
                              ? null
                              : () => _rescheduleDraft(draft),
                          child: Text(context.tr('Reschedule')),
                        ),
                        TextButton(
                          onPressed: _uploading
                              ? null
                              : () => _cancelSchedule(draft),
                          child: Text(context.tr('Cancel schedule')),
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
  Widget _draftsSection(List<Identity> listed) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Text(
          context.tr('Saved drafts'),
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            context.tr(
              'Drafts are saved on this device with their file. Tap one to load it back into the form; saving again updates it. A draft is deleted once it has been uploaded.',
            ),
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
              return IconMessage(
                icon: Icon(Icons.warning_amber),
                title: Text(context.tr('Failed to load drafts')),
              );
            }
            final List<UploadDraft> drafts = snapshot.data ?? [];
            if (drafts.isEmpty) {
              return Text(context.tr('No saved drafts yet.'));
            }
            return Column(
              children: [
                for (final UploadDraft draft in drafts)
                  _draftTile(draft, listed),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _draftTile(UploadDraft draft, List<Identity> listed) {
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
        onTap: _uploading ? null : () => _loadDraft(draft, listed),
        trailing: IconButton(
          icon: const Icon(Icons.delete_outline),
          tooltip: context.tr('Delete draft'),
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
          title: Text(context.tr('No file picked')),
          subtitle: Text(
            _draftFileMissing
                ? 'The draft’s original file is missing — pick a '
                      'file again to upload this draft.'
                : 'Formats and size limits depend on the content '
                      'type and the site (100 MB Philomena/Danbooru, '
                      '20 MB GIF/APNG on e621/blep.art, 10 MB '
                      'FurAffinity, 1 MB Bluesky). Incompatible '
                      'sources are disabled below with the reason.',
          ),
          trailing: FilledButton.tonalIcon(
            onPressed: _uploading ? null : _pickFile,
            icon: const Icon(Icons.attach_file),
            label: Text(context.tr('Pick a file')),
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
          // §640: preview whole, never cropped — image and
          // thumbnail contain at real aspect; a video shows
          // its first frame contain (or the chosen thumbnail);
          // music/writing/comic show the thumbnail or their
          // kind icon.
          Stack(
            children: [
              SizedBox(
                height: 260,
                width: double.infinity,
                child: _filePreview(file, hasImage),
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
                    tooltip: context.tr('Remove file'),
                    onPressed: _uploading
                        ? null
                        : () => setState(() {
                            _file = null;
                            _fileDimensions = null;
                          }),
                  ),
                ),
              ),
            ],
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
            child: Text(
              _fileDimensions == null
                  ? _formatBytes(file.size)
                  : '${_formatBytes(file.size)} · '
                        '${_fileDimensions!.width}×'
                        '${_fileDimensions!.height} px',
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: FilledButton.tonalIcon(
              onPressed: _uploading ? null : _pickFile,
              icon: const Icon(Icons.attach_file),
              label: Text(context.tr('Pick a different file')),
            ),
          ),
        ],
      ),
    );
  }

  /// §640 preview: whole file/thumbnail, contain, real
  /// aspect — never the old cover crop.
  Widget _filePreview(PlatformFile file, bool hasImage) {
    final NoteImage? thumbnail = _thumbnail;
    if (thumbnail != null && !hasImage) {
      return CoverImage(image: thumbnail, fit: BoxFit.contain);
    }
    if (hasImage && file.path != null) {
      return Image.file(File(file.path!), fit: BoxFit.contain);
    }
    if (hasImage) {
      return Image.memory(file.bytes!, fit: BoxFit.contain);
    }
    if (_contentType == UploadContentType.video && file.path != null) {
      final VideoPlayer player = context.watch<VideoService>().getVideo(
        file.path!,
      );
      return SubStream<bool>(
        create: () => player.initialized,
        keys: [player],
        builder: (context, snapshot) {
          final bool initialized = snapshot.data ?? player.isInitialized;
          if (!initialized) {
            return const Center(child: Icon(Icons.movie_outlined, size: 48));
          }
          return LeasedVideo(
            player: player,
            fill: Colors.transparent,
            controls: null,
            fit: BoxFit.contain,
          );
        },
      );
    }
    return ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(switch (_contentType) {
          UploadContentType.music => Icons.music_note,
          UploadContentType.writing => Icons.menu_book,
          UploadContentType.comic => Icons.auto_stories,
          UploadContentType.video => Icons.movie_outlined,
          _ => Icons.image_outlined,
        }, size: 48),
      ),
    );
  }

  bool _showPhilomenaPanel(List<Identity> selected) =>
      selected.any((identity) => isPhilomenaHost(identity.host));

  /// §642 Derpibooru: file OR Fetch link, previewed whole.
  Widget _fetchCard() {
    final String? fetchUrl = _fetchUrl;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr('Or Fetch link (Derpibooru/Philomena)'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _fetchController,
              decoration: InputDecoration(
                labelText: 'Fetch link',
                hintText: context.tr(
                  'Direct link to the image file (not a post page)',
                ),
                border: const OutlineInputBorder(),
              ),
              enabled: !_uploading,
              onSubmitted: (_) => _fetchLink(),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _uploading ? null : _fetchLink,
              icon: const Icon(Icons.link),
              label: Text(context.tr('Fetch')),
            ),
            if (fetchUrl != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 260,
                width: double.infinity,
                child: Image.network(
                  fetchUrl,
                  fit: BoxFit.contain,
                  errorBuilder: (context, error, stack) => Center(
                    child: Text(
                      context.tr(
                        'Could not preview that link — check it '
                        'is the direct image file.',
                      ),
                    ),
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _uploading
                    ? null
                    : () => setState(() => _fetchUrl = null),
                icon: const Icon(Icons.close),
                label: Text(context.tr('Remove fetch link')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// §642 Derpibooru: plain/save/load/clear preset and the
  /// tappable tag groups (spoiler/rating/species/oc:name).
  /// Plain hides the groups, leaving plain tag text only.
  Widget _derpibooruPanel(List<Identity> selected) {
    final TextEditingController tagController = _philomenaTagController(
      selected,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            context.tr(
              'At least 3 tags including a rating tag and an '
              'artist tag (artist:name or artist_needed).',
            ),
          ),
        ),
        SwitchListTile(
          title: Text(context.tr('Plain')),
          subtitle: Text(context.tr('Plain tag text only, no tag groups.')),
          value: _plainTags,
          onChanged: _uploading
              ? null
              : (bool value) => setState(() => _plainTags = value),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonalIcon(
              onPressed: _uploading ? null : _savePhilomenaPreset,
              icon: const Icon(Icons.save_outlined),
              label: Text(context.tr('Save')),
            ),
            FilledButton.tonalIcon(
              onPressed: _uploading ? null : _loadPhilomenaPreset,
              icon: const Icon(Icons.folder_open_outlined),
              label: Text(context.tr('Load')),
            ),
            FilledButton.tonalIcon(
              onPressed: _uploading ? null : _clearPhilomenaPreset,
              icon: const Icon(Icons.clear),
              label: Text(context.tr('Clear')),
            ),
          ],
        ),
        if (!_plainTags)
          for (final PhilomenaTagGroup group in philomenaUploadTagGroups) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                context.tr(group.label),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final String tag in group.tags)
                  FilterChip(
                    label: Text(tag),
                    selected: philomenaTagTextHas(tagController.text, tag),
                    onSelected: _uploading
                        ? null
                        : (_) => setState(() {
                            tagController.text = togglePhilomenaTagText(
                              tagController.text,
                              tag,
                            );
                            if (philomenaRatingTags.contains(tag) &&
                                philomenaUploadRatings.contains(tag)) {
                              _rating = tag;
                            }
                          }),
                  ),
              ],
            ),
          ],
      ],
    );
  }

  bool _showE621Panel(List<Identity> selected) =>
      selected.any((identity) => isDanbooruUploadHost(identity.host));

  /// §642 e621 form: file/URL, similar posts, sources/
  /// no-source, artists/contributors, characters, body/
  /// species, contentious, rating E/Q/S, other tags min 10,
  /// related preview, parent ID, DText preview.
  Widget _e621Panel(List<Identity> selected) {
    final E621UploadDetails details = _currentE621();
    final E621Rating rating = E621Rating.fromRatingWord(_rating);
    Widget field(
      TextEditingController controller,
      String label, {
      String? hint,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        enabled: !_uploading,
        onChanged: (_) => setState(() {}),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
            context.tr(
              'Same Danbooru form on e621, e926 and blep.art. '
              'Rating ${rating.label} from the Rating picker. '
              'Similar posts: check reverse search before '
              'uploading a URL/file that may already exist'
              '${_fileDimensions == null ? '.' : ' — this file is ${_fileDimensions!.width}×${_fileDimensions!.height} px.'} '
              'Other tags need at least 10 general tags on '
              'every Danbooru site, blep.art included.',
            ),
          ),
        ),
        field(
          _e6FileUrlController,
          'File URL (source / similar-posts check)',
          hint: 'https://…/art.png',
        ),
        SwitchListTile(
          title: Text(context.tr('No source')),
          subtitle: Text(context.tr('Upload without source URLs.')),
          value: _e621.noSource,
          onChanged: _uploading
              ? null
              : (bool v) => setState(() => _e621 = _e621.copyWith(noSource: v)),
        ),
        field(_e6ArtistsController, 'Artists', hint: 'artist_name'),
        field(_e6ContributorsController, 'Contributors'),
        field(_e6SexController, 'Character sex', hint: 'male female herm'),
        field(_e6CountController, 'Character count', hint: 'solo duo group'),
        field(_e6NamesController, 'Character names'),
        field(_e6BodyController, 'Body types', hint: 'anthro feral'),
        field(_e6SpeciesController, 'Species', hint: 'canine fox'),
        field(_e6ContentiousController, 'Contentious tags'),
        field(
          _e6OtherTagsController,
          'Other tags (min 10 general)',
          hint: 'tag1 tag2 …',
        ),
        field(_e6ParentController, 'Parent ID (optional)'),
        if (details.composedTags.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(bottom: 4),
            child: Text(
              'Related tags preview',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final String tag in details.composedTags)
                Chip(label: Text(tag)),
            ],
          ),
          const SizedBox(height: 8),
        ],
        SwitchListTile(
          title: Text(context.tr('Description DText preview')),
          value: _showDTextPreview,
          onChanged: (bool v) => setState(() => _showDTextPreview = v),
        ),
        if (_showDTextPreview)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: _descriptionController.text.trim().isEmpty
                  ? Text(context.tr('Nothing to preview yet.'))
                  : DText(_descriptionController.text),
            ),
          ),
        for (final String problem in details.problems)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('• $problem'),
          ),
      ],
    );
  }

  /// §643 Bluesky panel (see bluesky.dart options).
  Widget _blueskyPanel(List<Identity> selected) {
    final String text = selected.isEmpty
        ? ''
        : _adaptationFor(selected.first).description;
    final int graphemes = blueskyGraphemeCount(text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr(
            'Post text: $graphemes / 300 graphemes. Tags '
            'travel as #hashtags in the text (e.g. #art '
            '#furry #furryart). Video posts play in the '
            'feed; ALT text describes each image. Drafts save '
            'with the shared Submit draft. Pick an image '
            'file (camera photos included); GIFs go '
            'through Bluesky video processing, not the '
            'image embed, so a GIF shows as processing '
            'there and is refused here honestly.',
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _blueskyAltController,
          decoration: const InputDecoration(
            labelText:
                'Alt text (single image; multi uses each '
                'item title as its alt)',
            border: OutlineInputBorder(),
          ),
          enabled: !_uploading,
        ),
        const SizedBox(height: 8),
        _singleChoiceDropdown<String>(
          label: 'Language',
          value: _blueskyOptions.language,
          options: const ['es', 'en'],
          labelFor: (code) => code == 'es' ? 'Español' : 'English',
          onChanged: (code) => setState(
            () => _blueskyOptions = _blueskyOptions.copyWith(language: code),
          ),
        ),
        _singleChoiceDropdown<BlueskySelfLabel>(
          label: 'Content label',
          value:
              _blueskyOptions.selfLabel ??
              BlueskySelfLabel.fromRatingWord(_rating),
          options: BlueskySelfLabel.values,
          labelFor: (label) => label.label,
          onChanged: (label) => setState(
            () => _blueskyOptions = _blueskyOptions.copyWith(selfLabel: label),
          ),
        ),
        const SizedBox(height: 8),
        Text(context.tr('Who can reply')),
        _singleChoiceDropdown<BlueskyReplyWho>(
          label: 'Who can reply',
          value: _blueskyOptions.replyWho,
          options: BlueskyReplyWho.values,
          labelFor: (who) => context.tr(who.label),
          onChanged: (who) => setState(
            () => _blueskyOptions = _blueskyOptions.copyWith(replyWho: who),
          ),
        ),
        if (_blueskyOptions.replyWho == BlueskyReplyWho.lists)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              controller: _blueskyListController,
              decoration: const InputDecoration(
                labelText: 'List AT URI (at://…/app.bsky.graph.list/…)',
                border: OutlineInputBorder(),
              ),
              enabled: !_uploading,
            ),
          ),
        SwitchListTile(
          title: Text(context.tr('Allow quotes')),
          value: _blueskyOptions.allowQuotes,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () => _blueskyOptions = _blueskyOptions.copyWith(
                    allowQuotes: v,
                  ),
                ),
        ),
      ],
    );
  }

  /// §643 Pixiv Illustrations/Manga/Novels/Collections,
  /// no official API: prepare + preview equivalent only.
  Widget _pixivPanel() {
    Widget field(TextEditingController controller, String label) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        enabled: !_uploading,
        onChanged: (_) => setState(() {}),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _singleChoiceDropdown<PixivSubmissionType>(
          label: 'Pixiv type',
          value: _pixiv.type,
          options: PixivSubmissionType.values,
          labelFor: (type) => type.label,
          onChanged: (type) {
            setState(() => _pixiv = _pixiv.copyWith(type: type));
            if (type.isMulti && !_multiUpload) _setMultiUpload(true);
            if (type == PixivSubmissionType.novels) {
              _setContentType(UploadContentType.writing);
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(context.tr(_pixiv.type.description)),
        ),
        field(_pxTitleController, 'Title'),
        field(_pxCaptionController, 'Caption (empty = global description)'),
        field(_pxTagsController, 'Tags'),
        field(_pxSeriesController, 'Series / collection'),
        field(_pxTranslationController, 'Caption translation'),
        field(_pxCollectionsController, 'Collections'),
        field(_pxWorkLanguageController, 'Work language (es/en/ja…)'),
        if (_pixiv.type == PixivSubmissionType.novels) ...[
          field(_pxNovelTextController, 'Novel text (300000)'),
          field(_pxCoverController, 'Cover (file/URL/post, preview/edit)'),
          field(_pxBackgroundController, 'Background'),
          field(_pxSurveyController, 'Survey'),
        ],
        if (_pixiv.type == PixivSubmissionType.collections) ...[
          field(
            _pxTemplateSlotsController,
            'Template slots (one work per line)',
          ),
          field(_pxRecommendedTagsController, 'Recommended tags'),
          SwitchListTile(
            title: Text(context.tr('Spoiler blur')),
            value: _pixiv.spoilerBlur,
            onChanged: _uploading
                ? null
                : (bool v) =>
                      setState(() => _pixiv = _pixiv.copyWith(spoilerBlur: v)),
          ),
          Text(
            context.tr(
              'Collections: title 100, caption 3000, '
              '1-10 tags, edit tags, All-Ages, comments, '
              'language, draft/preview. Not editable '
              'after publishing except tags.',
            ),
          ),
        ],
        field(_pxPublishDateController, 'Publish date (Premium)'),
        _singleChoiceDropdown<PixivAgeRestriction>(
          label: 'Age restriction',
          value: _pixiv.age,
          options: PixivAgeRestriction.values,
          labelFor: (age) => age.label,
          onChanged: (age) =>
              setState(() => _pixiv = _pixiv.copyWith(age: age)),
        ),
        _singleChoiceDropdown<PixivVisibility>(
          label: 'Visibility',
          value: _pixiv.visibility,
          options: PixivVisibility.values,
          labelFor: (v) => context.tr(v.label),
          onChanged: (v) =>
              setState(() => _pixiv = _pixiv.copyWith(visibility: v)),
        ),
        for (final (String label, bool value, ValueChanged<bool> onChanged)
            in <(String, bool, ValueChanged<bool>)>[
              (
                'Original work',
                _pixiv.original,
                (bool v) =>
                    setState(() => _pixiv = _pixiv.copyWith(original: v)),
              ),
              (
                'AI-generated (explicit disclosure)',
                _pixiv.aiGenerated,
                (bool v) =>
                    setState(() => _pixiv = _pixiv.copyWith(aiGenerated: v)),
              ),
              (
                'Comments open',
                _pixiv.commentsOpen,
                (bool v) =>
                    setState(() => _pixiv = _pixiv.copyWith(commentsOpen: v)),
              ),
              (
                'Allow tag editing',
                _pixiv.editTags,
                (bool v) =>
                    setState(() => _pixiv = _pixiv.copyWith(editTags: v)),
              ),
              (
                'Community tags',
                _pixiv.communityTags,
                (bool v) =>
                    setState(() => _pixiv = _pixiv.copyWith(communityTags: v)),
              ),
              (
                'Image response',
                _pixiv.imageResponse,
                (bool v) =>
                    setState(() => _pixiv = _pixiv.copyWith(imageResponse: v)),
              ),
              (
                'Premium scheduling',
                _pixiv.premium,
                (bool v) =>
                    setState(() => _pixiv = _pixiv.copyWith(premium: v)),
              ),
              if (_pixiv.type == PixivSubmissionType.novels) ...[
                (
                  'One-shot (off = Series)',
                  _pixiv.oneShot,
                  (bool v) =>
                      setState(() => _pixiv = _pixiv.copyWith(oneShot: v)),
                ),
                (
                  'Create series',
                  _pixiv.createSeries,
                  (bool v) =>
                      setState(() => _pixiv = _pixiv.copyWith(createSeries: v)),
                ),
                (
                  'Vertical writing',
                  _pixiv.vertical,
                  (bool v) =>
                      setState(() => _pixiv = _pixiv.copyWith(vertical: v)),
                ),
                (
                  'Save as draft / preview',
                  _pixiv.draft,
                  (bool v) =>
                      setState(() => _pixiv = _pixiv.copyWith(draft: v)),
                ),
              ],
            ])
          SwitchListTile(
            title: Text(context.tr(label)),
            value: value,
            onChanged: _uploading ? null : onChanged,
          ),
        Text(
          context.tr(
            'Illustrations: images, up to 10 tags, title '
            '32, caption 3000. Manga: #Manga tag, series, '
            'work language. Novels: title 100, text '
            '300000, cover preview/edit, Open comments, '
            'collections, community tags, vertical, '
            'background, survey, image response, date, '
            'draft/preview.',
          ),
        ),
        for (final String problem in _currentPixiv().problems)
          Text('• ${context.tr(problem)}'),
      ],
    );
  }

  /// §644 FANBOX Blog/Image/File/Text/Video-music.

  /// §651: every single-choice Submit section is a dropdown
  /// menu, never buttons/chips (Rating included). Multi-choice
  /// tag groups keep their FilterChips.
  Widget _singleChoiceDropdown<T>({
    required String label,
    required T value,
    required List<T> options,
    required String Function(T option) labelFor,
    required ValueChanged<T> onChanged,
    bool Function(T option)? optionEnabled,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: DropdownMenu<T>(
        key: ValueKey<String>('$label:$value'),
        initialSelection: value,
        label: Text(context.tr(label)),
        expandedInsets: EdgeInsets.zero,
        enabled: !_uploading,
        onSelected: (T? next) {
          if (next != null) onChanged(next);
        },
        dropdownMenuEntries: [
          for (final T option in options)
            DropdownMenuEntry<T>(
              value: option,
              label: labelFor(option),
              enabled: optionEnabled?.call(option) ?? true,
            ),
        ],
      ),
    );
  }

  /// §651: one source's details section — rolled up /
  /// collapsed by default in a clearly outlined card (clear
  /// start and end), large title with the source icon, and
  /// tap to expand. Only rendered for selected sources.
  String _selectedHost(
    List<Identity> selected,
    bool Function(String host) test,
    String fallback,
  ) {
    for (final Identity identity in selected) {
      if (test(identity.host)) return identity.host;
    }
    return fallback;
  }

  Widget _sourceDetailsSection({
    required String title,
    required String host,
    required Widget child,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: ExpansionTile(
          initiallyExpanded: false,
          leading: SiteFavicon(url: 'https://$host', size: 32),
          title: Text(
            context.tr(title),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [child],
        ),
      ),
    );
  }

  Widget _panelField(
    TextEditingController controller,
    String label, {
    int? maxLength,
    int maxLines = 1,
    String? hint,
    bool obscure = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: controller,
      maxLength: maxLength,
      maxLines: maxLines,
      obscureText: obscure,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
      enabled: !_uploading,
      onChanged: (_) => setState(() {}),
    ),
  );

  /// §646 Sheezy Journal/Literature/Artwork. Route not
  /// wired (HAR): prepare + validate, draft only.
  Widget _sheezyPanel() {
    final SheezySubmissionDetails details = _currentSheezy();
    final bool work = _sheezy.type != SheezyPostType.journal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _singleChoiceDropdown<SheezyPostType>(
          label: 'Sheezy type',
          value: _sheezy.type,
          options: SheezyPostType.values,
          labelFor: (type) => type.label,
          onChanged: (type) {
            setState(() => _sheezy = _sheezy.copyWith(type: type));
            _setContentType(type.contentType);
          },
        ),
        const SizedBox(height: 8),
        if (work) ...[
          _panelField(_szAccountController, 'Account'),
          _panelField(
            _szMainFileController,
            _sheezy.type == SheezyPostType.artwork
                ? 'Main file (required; image, Procreate, PSD, MP3, MP4, SWF)'
                : 'Main file (required; picked file counts)',
          ),
          _panelField(
            _szThumbnailController,
            'Thumbnail (required, file/URL/post)',
          ),
          _panelField(
            _szUploadedController,
            'Uploaded last 24h (limit $sheezyUploadLimitPer24h/24h)',
          ),
        ],
        _panelField(_szTitleController, 'Title (required)'),
        _panelField(
          _szContentController,
          switch (_sheezy.type) {
            SheezyPostType.journal =>
              'Content (required, max $sheezyJournalContentMax)',
            SheezyPostType.literature => 'Text (max $sheezyWorkTextMax)',
            SheezyPostType.artwork =>
              'Description (required, max $sheezyArtworkDescriptionMax)',
          },
          maxLines: 5,
          maxLength: switch (_sheezy.type) {
            SheezyPostType.journal => sheezyJournalContentMax,
            SheezyPostType.literature => sheezyWorkTextMax,
            SheezyPostType.artwork => sheezyArtworkDescriptionMax,
          },
        ),
        _panelField(
          _szAttributesController,
          'Attributes (one per line)',
          maxLines: 3,
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final SheezyTagGroup group in SheezyTagGroup.values)
              FilterChip(
                label: Text(group.label),
                selected: _sheezy.tagGroups.contains(group),
                onSelected: _uploading
                    ? null
                    : (bool on) => setState(() {
                        final Set<SheezyTagGroup> next = {..._sheezy.tagGroups};
                        on ? next.add(group) : next.remove(group);
                        _sheezy = _sheezy.copyWith(tagGroups: next);
                      }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _panelField(
          _szTagsController,
          'Custom tags (min ${details.minCustomTags})',
        ),
        _singleChoiceDropdown<SheezyRating>(
          label: 'Rating',
          value: _sheezy.rating,
          options: SheezyRating.values,
          labelFor: (rating) => '${rating.code} ${rating.label}',
          onChanged: (rating) =>
              setState(() => _sheezy = _sheezy.copyWith(rating: rating)),
        ),
        const SizedBox(height: 8),
        _singleChoiceDropdown<String>(
          label: 'Visibility',
          value: _sheezy.visibility,
          options: sheezyVisibilityOptions,
          labelFor: (o) => o,
          onChanged: (o) =>
              setState(() => _sheezy = _sheezy.copyWith(visibility: o)),
        ),
        _singleChoiceDropdown<String>(
          label: 'Comments',
          value: _sheezy.comments,
          options: sheezyCommentOptions,
          labelFor: (o) => o,
          onChanged: (o) =>
              setState(() => _sheezy = _sheezy.copyWith(comments: o)),
        ),
        const SizedBox(height: 8),
        for (final String problem in details.problemsFor(
          mainFileAttached: _file != null || _multiItems.isNotEmpty,
          thumbnailAttached: _thumbnail != null,
        ))
          Text('• ${context.tr(problem)}'),
      ],
    );
  }

  /// §646 Tumblr base source. Posting not wired (own
  /// registered app/OAuth): prepare, draft only.
  Widget _tumblrPanel() {
    final TumblrSubmissionDetails details = _currentTumblr();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _singleChoiceDropdown<TumblrPostType>(
          label: 'Tumblr type',
          value: _tumblr.type,
          options: TumblrPostType.values,
          labelFor: (type) => type.label,
          onChanged: (type) {
            setState(() => _tumblr = _tumblr.copyWith(type: type));
            final UploadContentType? contentType = type.contentType;
            if (contentType != null) _setContentType(contentType);
          },
        ),
        const SizedBox(height: 8),
        _panelField(
          _tbBlogController,
          'Blog (name or <blog>.tumblr.com)',
          hint: details.feedUrl,
        ),
        _panelField(_tbTitleController, 'Title'),
        _panelField(_tbBodyController, 'Body / caption', maxLines: 4),
        _panelField(_tbTagsController, 'Tags (comma-separated)'),
        _panelField(_tbSourceController, 'Source / link URL'),
        _panelField(
          _tbBlocksController,
          'Blocks (Image/GIF/Link/Audio/Video/Poll/Read more)',
          maxLines: 5,
          hint: 'Image: …\nGIF: …\nPoll: …\nRead more',
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final TumblrContentWarning warning
                in TumblrContentWarning.values)
              FilterChip(
                label: Text('Warning: ${warning.label}'),
                selected: _tumblr.contentWarnings.contains(warning),
                onSelected: _uploading
                    ? null
                    : (bool on) => setState(() {
                        final Set<TumblrContentWarning> next = {
                          ..._tumblr.contentWarnings,
                        };
                        on ? next.add(warning) : next.remove(warning);
                        _tumblr = _tumblr.copyWith(contentWarnings: next);
                      }),
              ),
          ],
        ),
        const SizedBox(height: 8),
        _singleChoiceDropdown<String>(
          label: 'Publish',
          value: _tumblr.publishOption,
          options: tumblrPublishOptions,
          labelFor: (o) => o,
          onChanged: (o) =>
              setState(() => _tumblr = _tumblr.copyWith(publishOption: o)),
        ),
        const SizedBox(height: 8),
        _panelField(_tbScheduleController, 'Schedule (if scheduled)'),
        _singleChoiceDropdown<String>(
          label: 'State',
          value: _tumblr.state,
          options: const ['published', 'draft', 'queue', 'private'],
          labelFor: (o) => o,
          onChanged: (o) =>
              setState(() => _tumblr = _tumblr.copyWith(state: o)),
        ),
        const SizedBox(height: 8),
        for (final String problem in details.problems)
          Text('• ${context.tr(problem)}'),
      ],
    );
  }

  /// §647 PawPalz 18+ social. Prepared only, HAR wires it.
  Widget _pawpalzPanel() {
    final PawpalzSubmissionDetails details = _currentPawpalz();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _singleChoiceDropdown<PawpalzPostType>(
          label: 'PawPalz type',
          value: _pawpalz.type,
          options: PawpalzPostType.values,
          labelFor: (type) => type.label,
          onChanged: (type) {
            setState(() => _pawpalz = _pawpalz.copyWith(type: type));
            final UploadContentType? ct = type.contentType;
            if (ct != null) _setContentType(ct);
          },
        ),
        const SizedBox(height: 8),
        _panelField(
          _ppTextController,
          "What's worth a good bark today?",
          maxLines: 4,
        ),
        _panelField(_ppLinkController, 'Link URL'),
        _panelField(
          _ppPollController,
          'Poll options (one per line)',
          maxLines: 4,
        ),
        _panelField(_ppGroupController, 'Group (optional)'),
        _panelField(_ppArtistController, 'Artist credit'),
        _panelField(_ppTagsController, 'Tags / hashtags'),
        _singleChoiceDropdown<String>(
          label: 'Scope',
          value: _pawpalz.scope,
          options: pawpalzFeedScopes,
          labelFor: (o) => o,
          onChanged: (o) =>
              setState(() => _pawpalz = _pawpalz.copyWith(scope: o)),
        ),
        _singleChoiceDropdown<String>(
          label: 'Sort',
          value: _pawpalz.sort,
          options: pawpalzFeedSorts,
          labelFor: (o) => o,
          onChanged: (o) =>
              setState(() => _pawpalz = _pawpalz.copyWith(sort: o)),
        ),
        _singleChoiceDropdown<String>(
          label: 'Visibility',
          value: _pawpalz.visibility,
          options: pawpalzVisibilities,
          labelFor: (o) => o,
          onChanged: (o) =>
              setState(() => _pawpalz = _pawpalz.copyWith(visibility: o)),
        ),
        SwitchListTile(
          title: Text(context.tr('Allow comments')),
          value: _pawpalz.allowComments,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () => _pawpalz = _pawpalz.copyWith(allowComments: v),
                ),
        ),
        SwitchListTile(
          title: Text(context.tr('Allow share')),
          value: _pawpalz.allowShare,
          onChanged: _uploading
              ? null
              : (bool v) =>
                    setState(() => _pawpalz = _pawpalz.copyWith(allowShare: v)),
        ),
        for (final String problem in details.problems)
          Text('• ${context.tr(problem)}'),
      ],
    );
  }

  /// §646 Telegram channel + Discord webhook destinations.
  /// Secrets typed only here, never stored in the draft.
  Widget _channelsPanel() {
    final ChannelDestinationDetails details = _currentChannels();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sourceDetailsSection(
          title: 'Telegram channel',
          host: 'telegram.org',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                title: Text(context.tr('Telegram channel')),
                value: _channels.telegramEnabled,
                onChanged: _uploading
                    ? null
                    : (bool v) => setState(
                        () =>
                            _channels = _channels.copyWith(telegramEnabled: v),
                      ),
              ),
              if (_channels.telegramEnabled) ...[
                _panelField(
                  _tgChannelController,
                  'Channel (@username or t.me)',
                ),
                _panelField(
                  _tgCaptionController,
                  'Caption (empty = global description)',
                  maxLines: 3,
                ),
                _panelField(
                  _tgTagsController,
                  'Hashtags (empty = global tags)',
                  hint: '#art #furry',
                ),
                _panelField(
                  _tgSecretController,
                  'Bot token (only in the app, never in chat)',
                  obscure: true,
                ),
              ],
            ],
          ),
        ),
        _sourceDetailsSection(
          title: 'Discord channel',
          host: 'discord.com',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                title: Text(context.tr('Discord channel (webhook)')),
                value: _channels.discordEnabled,
                onChanged: _uploading
                    ? null
                    : (bool v) => setState(
                        () => _channels = _channels.copyWith(discordEnabled: v),
                      ),
              ),
              if (_channels.discordEnabled) ...[
                _panelField(_dcChannelController, 'Server / channel label'),
                _panelField(
                  _dcMessageController,
                  'Message (empty = global description)',
                  maxLines: 3,
                ),
                _panelField(
                  _dcSecretController,
                  'Webhook URL (only in the app, never in chat)',
                  obscure: true,
                ),
                if (_dcSecretController.text.trim().isNotEmpty)
                  if (ChannelDestinationDetails.validateDiscordWebhookUrl(
                        _dcSecretController.text,
                      )
                      case final String webhookProblem)
                    Text('• ${context.tr(webhookProblem)}'),
              ],
              for (final String problem in details.problemsFor(
                telegramSecretTyped: _tgSecretController.text.trim().isNotEmpty,
                discordSecretTyped: _dcSecretController.text.trim().isNotEmpty,
              ))
                Text('• ${context.tr(problem)}'),
            ],
          ),
        ),
      ],
    );
  }

  /// §646 Newgrounds Game/Animation/Audio/Art/Dump/Blog,
  /// own work only. Route not wired (HAR): draft only.
  Widget _newgroundsPanel() {
    final NewgroundsSubmissionDetails details = _currentNewgrounds();
    Widget ngField(String key, String label, {int maxLines = 1}) =>
        _panelField(_ngControllers[key]!, label, maxLines: maxLines);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _singleChoiceDropdown<NewgroundsPostType>(
          label: 'Newgrounds type',
          value: _newgrounds.type,
          options: NewgroundsPostType.values,
          labelFor: (type) => type.label,
          onChanged: (type) {
            setState(() => _newgrounds = _newgrounds.copyWith(type: type));
            final UploadContentType? contentType = type.contentType;
            if (contentType != null) _setContentType(contentType);
          },
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          title: Text(context.tr('This is my own work')),
          value: _newgrounds.ownWork,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () => _newgrounds = _newgrounds.copyWith(ownWork: v),
                ),
        ),
        ngField('title', 'Title (required)'),
        if (_newgrounds.type == NewgroundsPostType.game) ...[
          ngField('icon', 'Icon (after title)'),
          ngField('short', 'Short description (required)', maxLines: 2),
        ],
        if (_newgrounds.type.extensions.isNotEmpty)
          ngField(
            'file',
            'Main file (${_newgrounds.type.extensions.join(', ')})',
          ),
        ngField('genre', 'Genre'),
        if (_newgrounds.type == NewgroundsPostType.art) ...[
          SwitchListTile(
            title: Text(
              context.tr('Finished work, not a sketch (Illustration)'),
            ),
            value: _newgrounds.finishedNotSketch,
            onChanged: _uploading
                ? null
                : (bool v) => setState(
                    () => _newgrounds = _newgrounds.copyWith(
                      finishedNotSketch: v,
                    ),
                  ),
          ),
          SwitchListTile(
            title: Text(context.tr('Scouted')),
            value: _newgrounds.scouted,
            onChanged: _uploading
                ? null
                : (bool v) => setState(
                    () => _newgrounds = _newgrounds.copyWith(scouted: v),
                  ),
          ),
        ],
        _singleChoiceDropdown<NewgroundsRatingAmount>(
          label: 'Nudity',
          value: _newgrounds.nudity,
          options: NewgroundsRatingAmount.values,
          labelFor: (a) => a.label,
          onChanged: (a) =>
              setState(() => _newgrounds = _newgrounds.copyWith(nudity: a)),
        ),
        _singleChoiceDropdown<NewgroundsRatingAmount>(
          label: 'Violence',
          value: _newgrounds.violence,
          options: NewgroundsRatingAmount.values,
          labelFor: (a) => a.label,
          onChanged: (a) =>
              setState(() => _newgrounds = _newgrounds.copyWith(violence: a)),
        ),
        SwitchListTile(
          title: Text(context.tr('Explicit audio/text')),
          value: _newgrounds.explicitAudioText,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () =>
                      _newgrounds = _newgrounds.copyWith(explicitAudioText: v),
                ),
        ),
        SwitchListTile(
          title: Text(context.tr('Adult commentary')),
          value: _newgrounds.adultCommentary,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () => _newgrounds = _newgrounds.copyWith(adultCommentary: v),
                ),
        ),
        ngField(
          'commentary',
          _newgrounds.type == NewgroundsPostType.blog
              ? 'Message (max $newgroundsBlogMessageMax)'
              : 'Commentary (max $newgroundsCommentaryMax)',
          maxLines: 3,
        ),
        if (_newgrounds.type == NewgroundsPostType.blog) ...[
          _singleChoiceDropdown<String>(
            label: 'Comments',
            value: _newgrounds.blogComments,
            options: newgroundsBlogCommentModes,
            labelFor: (o) => o,
            onChanged: (o) => setState(
              () => _newgrounds = _newgrounds.copyWith(blogComments: o),
            ),
          ),
          _singleChoiceDropdown<String>(
            label: 'Rating',
            value: _newgrounds.blogRating,
            options: newgroundsAudioRatings,
            labelFor: (o) => o,
            onChanged: (o) => setState(
              () => _newgrounds = _newgrounds.copyWith(blogRating: o),
            ),
          ),
          ngField('mood', 'Mood'),
        ],
        ngField('tags', 'Tags (max $newgroundsMaxTags)'),
        ngField('advanced', 'Advanced', maxLines: 2),
        SwitchListTile(
          title: Text(context.tr('Allow embedding')),
          value: _newgrounds.allowEmbedding,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () => _newgrounds = _newgrounds.copyWith(allowEmbedding: v),
                ),
        ),
        SwitchListTile(
          title: Text(context.tr('Require login')),
          value: _newgrounds.requireLogin,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () => _newgrounds = _newgrounds.copyWith(requireLogin: v),
                ),
        ),
        SwitchListTile(
          title: Text(context.tr('Allow fullscreen')),
          value: _newgrounds.allowFullscreen,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () => _newgrounds = _newgrounds.copyWith(allowFullscreen: v),
                ),
        ),
        ngField('awards', 'Awards'),
        ngField('vars', 'Project variables (projectVars)'),
        ngField('date', 'Schedule date'),
        ngField('tz', 'Schedule timezone'),
        ngField('template', 'Template'),
        ngField('credits', 'Credits', maxLines: 2),
        ngField('team', 'Team'),
        ngField('preview', 'Preview'),
        ngField('api', 'API'),
        ngField(
          'images',
          'Commentary images (max $newgroundsCommentaryMaxImages)',
        ),
        ngField(
          'embeds',
          'Commentary embeds (max $newgroundsCommentaryMaxEmbeds)',
        ),
        if (_newgrounds.type == NewgroundsPostType.audio) ...[
          ngField('origin', 'Original / scouted'),
          ngField('kbps', 'Bitrate kbps (max $newgroundsAudioMaxKbps)'),
          ngField('khz', 'Sample rate kHz (max $newgroundsAudioMaxKhz)'),
          _singleChoiceDropdown<String>(
            label: 'Rating',
            value: _newgrounds.audioRating,
            options: newgroundsAudioRatings,
            labelFor: (o) => o,
            onChanged: (o) => setState(
              () => _newgrounds = _newgrounds.copyWith(audioRating: o),
            ),
          ),
          SwitchListTile(
            title: Text(context.tr('Lossless (supporter)')),
            value: _newgrounds.losslessSupporter,
            onChanged: _uploading
                ? null
                : (bool v) => setState(
                    () => _newgrounds = _newgrounds.copyWith(
                      losslessSupporter: v,
                    ),
                  ),
          ),
          SwitchListTile(
            title: Text(context.tr('Allow downloads')),
            value: _newgrounds.allowDownloads,
            onChanged: _uploading
                ? null
                : (bool v) => setState(
                    () => _newgrounds = _newgrounds.copyWith(allowDownloads: v),
                  ),
          ),
          ngField('ownership', 'Ownership'),
          ngField('cc', 'Creative Commons'),
          ngField('usage', 'Usage'),
        ],
        for (final String problem in details.problemsFor(
          mainFileAttached: _file != null || _multiItems.isNotEmpty,
        ))
          Text('• ${context.tr(problem)}'),
      ],
    );
  }

  /// Route not wired (HAR): prepare + validate, draft only.
  Widget _fanboxPanel() {
    Widget field(
      TextEditingController controller,
      String label, {
      int? maxLength,
      int maxLines = 1,
      String? hint,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        maxLength: maxLength,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        enabled: !_uploading,
        onChanged: (_) => setState(() {}),
      ),
    );
    final FanboxSubmissionDetails details = _currentFanbox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _singleChoiceDropdown<FanboxPostType>(
          label: 'FANBOX type',
          value: _fanbox.type,
          options: FanboxPostType.values,
          labelFor: (type) => type == FanboxPostType.blog
              ? '${type.label} (Recommended)'
              : type.label,
          onChanged: (type) {
            setState(() => _fanbox = _fanbox.copyWith(type: type));
            final UploadContentType? contentType = type.contentType;
            if (contentType != null) _setContentType(contentType);
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(context.tr(_fanbox.type.description)),
        ),
        field(
          _fbCoverController,
          'Cover ${fanboxCoverWidth}x$fanboxCoverHeight (file/URL/post)',
        ),
        field(
          _fbTitleController,
          'Title (required)',
          maxLength: fanboxTitleMax,
        ),
        if (_fanbox.type == FanboxPostType.image)
          field(_fbImageController, 'Image (required; picked file counts)'),
        if (_fanbox.type == FanboxPostType.file)
          field(
            _fbFileNameController,
            'File (1 file, up to $fanboxFileMaxMb MB)',
          ),
        if (_fanbox.type == FanboxPostType.videoMusic)
          field(
            _fbEmbedUrlController,
            'URL (required, YouTube/Vimeo/SoundCloud)',
          ),
        if (_fanbox.type == FanboxPostType.blog)
          field(
            _fbBlogBlocksController,
            'Blog editor blocks',
            maxLines: 6,
            hint:
                'H: heading\nB: bold\nLink: https://…\n'
                'Image: …\nFile: …\nCode: …',
          ),
        field(_fbTextController, 'Text', maxLines: 4),
        field(_fbScheduleController, 'Schedule (empty = publish now)'),
        field(
          _fbHashtagsController,
          'Hashtags (max $fanboxMaxHashtags)',
          hint: '#furry #art',
        ),
        if (_fanbox.type == FanboxPostType.blog)
          field(_fbCustomUrlController, 'Custom URL'),
        _singleChoiceDropdown<FanboxCommentAccess>(
          label: 'Comments',
          value: _fanbox.comments,
          options: FanboxCommentAccess.values,
          labelFor: (a) => a.label,
          onChanged: (a) =>
              setState(() => _fanbox = _fanbox.copyWith(comments: a)),
        ),
        _singleChoiceDropdown<FanboxPostStatus>(
          label: 'Status',
          value: _fanbox.status,
          options: FanboxPostStatus.values,
          labelFor: (st) => st.label,
          onChanged: (st) =>
              setState(() => _fanbox = _fanbox.copyWith(status: st)),
        ),
        SwitchListTile(
          title: Text(context.tr('Publish to all')),
          value: _fanbox.publishToAll,
          onChanged: _uploading
              ? null
              : (bool v) =>
                    setState(() => _fanbox = _fanbox.copyWith(publishToAll: v)),
        ),
        SwitchListTile(
          title: Text(context.tr('Save as draft')),
          value: _fanbox.saveDraft,
          onChanged: _uploading
              ? null
              : (bool v) =>
                    setState(() => _fanbox = _fanbox.copyWith(saveDraft: v)),
        ),
        const SizedBox(height: 8),
        Text(
          context.tr('FANBOX Plan'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        field(_fbPlanNameController, 'Plan name', maxLength: fanboxPlanNameMax),
        field(
          _fbPlanAmountController,
          'Amount (JPY, cannot be changed after creation)',
        ),
        field(
          _fbPlanCoverController,
          'Plan cover ${fanboxPlanCoverWidth}x$fanboxPlanCoverHeight (file/URL/post)',
        ),
        field(_fbPlanDescriptionController, 'Plan description', maxLines: 3),
        field(_fbPlanDiscordController, 'Discord role'),
        field(
          _fbPlanFanCardController,
          'Fan card ${fanboxFanCardWidth}x$fanboxFanCardHeight (file/URL/post)',
        ),
        Text(context.tr(fanboxPostingProhibitions)),
        SwitchListTile(
          title: Text(context.tr('I read the FANBOX posting prohibitions')),
          value: _fanbox.prohibitionsAcknowledged,
          onChanged: _uploading
              ? null
              : (bool v) => setState(
                  () => _fanbox = _fanbox.copyWith(prohibitionsAcknowledged: v),
                ),
        ),
        for (final String problem in details.problemsFor(
          imageAttached: _file != null || _multiItems.isNotEmpty,
        ))
          Text('• ${context.tr(problem)}'),
      ],
    );
  }

  /// §644 WildDream Artwork/Collection Comic/Article/
  /// Video. Route not wired (HAR): prepare + draft only.
  Widget _wildDreamPanel() {
    Widget field(
      TextEditingController controller,
      String label, {
      int maxLines = 1,
      String? hint,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        enabled: !_uploading,
        onChanged: (_) => setState(() {}),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _singleChoiceDropdown<WildDreamSubmissionType>(
          label: 'WildDream type',
          value: _wilddream.type,
          options: WildDreamSubmissionType.values,
          labelFor: (type) => type.label,
          onChanged: (type) {
            setState(() => _wilddream = _wilddream.copyWith(type: type));
            _setContentType(type.contentType);
            if (type.isMulti && !_multiUpload) _setMultiUpload(true);
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(context.tr(_wilddream.type.description)),
        ),
        field(_wdTitleController, 'Title'),
        field(_wdCoverController, 'Cover (file/URL/post)'),
        if (_wilddream.type == WildDreamSubmissionType.collectionComic) ...[
          field(_wdCollectionTitleController, 'Collection title'),
          field(
            _wdPagesController,
            'Pages (one per line, reading order)',
            maxLines: 6,
          ),
          field(
            _wdCollectionDescriptionController,
            'Collection description (editor)',
            maxLines: 6,
          ),
          field(_wdDefaultSortController, 'Default sort (filename)'),
          field(_wdTranslationController, 'Translation'),
          for (final (String label, bool value, ValueChanged<bool> onChanged)
              in <(String, bool, ValueChanged<bool>)>[
                (
                  'Is comic',
                  _wilddream.isComic,
                  (bool v) => setState(
                    () => _wilddream = _wilddream.copyWith(isComic: v),
                  ),
                ),
                (
                  'First page/image is the cover',
                  _wilddream.firstAsCover,
                  (bool v) => setState(
                    () => _wilddream = _wilddream.copyWith(firstAsCover: v),
                  ),
                ),
                (
                  'Show navigation',
                  _wilddream.showNavigation,
                  (bool v) => setState(
                    () => _wilddream = _wilddream.copyWith(showNavigation: v),
                  ),
                ),
              ])
            SwitchListTile(
              title: Text(context.tr(label)),
              value: value,
              onChanged: _uploading ? null : onChanged,
            ),
        ],
        if (_wilddream.type == WildDreamSubmissionType.article) ...[
          _singleChoiceDropdown<String>(
            label: 'Article kind',
            value: _wilddream.articleKind,
            options: const ['original', 'reprint'],
            labelFor: (k) =>
                context.tr(k == 'original' ? 'Original' : 'Reprint'),
            onChanged: (k) => setState(
              () => _wilddream = _wilddream.copyWith(articleKind: k),
            ),
          ),
          const SizedBox(height: 8),
          field(_wdArticleController, 'Article content (editor)', maxLines: 8),
          if (_wilddream.isReprint) ...[
            field(_wdArticleSourceController, 'Source'),
            field(_wdArticleAuthorizationController, 'Authorization'),
          ],
          Text(
            context.tr(
              'Article: all ages, no R18; rating is not '
              'editable after posting.',
            ),
          ),
        ],
        if (_wilddream.type == WildDreamSubmissionType.video) ...[
          field(_wdVideoUrlController, 'Bilibili repost URL only'),
          field(_wdVideoUidController, 'Your Bilibili uid'),
          field(_wdVideoProfileController, 'Your Bilibili profile'),
          SwitchListTile(
            title: Text(context.tr('Animal')),
            value: _wilddream.animal,
            onChanged: _uploading
                ? null
                : (bool v) => setState(
                    () => _wilddream = _wilddream.copyWith(animal: v),
                  ),
          ),
          Text(
            context.tr(
              'Video: Bilibili repost only, your own '
              'uid/profile, original, animal, all ages.',
            ),
          ),
        ],
        field(_wdDescriptionController, 'Description', maxLines: 3),
        field(_wdSpeciesController, 'Species'),
        field(_wdCategoryController, 'Category'),
        field(_wdCopyrightController, 'Copyright (not editable after posting)'),
        field(
          _wdRatingController,
          _wilddream.type == WildDreamSubmissionType.article
              ? 'Rating (not editable after posting)'
              : 'Rating',
        ),
        field(_wdCollectionController, 'Collection'),
        field(_wdTagsController, 'Tags'),
        field(_wdRecentTagsController, 'Recent tags'),
        field(_wdTimestampController, 'Timestamp (default)'),
        Text(
          context.tr(
            'Artwork: multi up to 10 images, 16 MB each, '
            'JPG/PNG/GIF, all ages, no R18.',
          ),
        ),
        for (final (String label, bool value, ValueChanged<bool> onChanged)
            in <(String, bool, ValueChanged<bool>)>[
              (
                'Original',
                _wilddream.original,
                (bool v) => setState(
                  () => _wilddream = _wilddream.copyWith(original: v),
                ),
              ),
              (
                'AI-generated (explicit disclosure)',
                _wilddream.aiGenerated,
                (bool v) => setState(
                  () => _wilddream = _wilddream.copyWith(aiGenerated: v),
                ),
              ),
              (
                'All ages (no R18)',
                _wilddream.allAges,
                (bool v) => setState(
                  () => _wilddream = _wilddream.copyWith(allAges: v),
                ),
              ),
              (
                'Save forbidden',
                _wilddream.saveForbidden,
                (bool v) => setState(
                  () => _wilddream = _wilddream.copyWith(saveForbidden: v),
                ),
              ),
              (
                'Watermark',
                _wilddream.watermark,
                (bool v) => setState(
                  () => _wilddream = _wilddream.copyWith(watermark: v),
                ),
              ),
              (
                'Full download',
                _wilddream.fullDownload,
                (bool v) => setState(
                  () => _wilddream = _wilddream.copyWith(fullDownload: v),
                ),
              ),
              (
                'AI confusion',
                _wilddream.aiConfusion,
                (bool v) => setState(
                  () => _wilddream = _wilddream.copyWith(aiConfusion: v),
                ),
              ),
              (
                'Mist',
                _wilddream.mist,
                (bool v) =>
                    setState(() => _wilddream = _wilddream.copyWith(mist: v)),
              ),
            ])
          SwitchListTile(
            title: Text(context.tr(label)),
            value: value,
            onChanged: _uploading ? null : onChanged,
          ),
        for (final String problem in _currentWildDream().problems)
          Text('• ${context.tr(problem)}'),
      ],
    );
  }

  /// §645 F-List character. Adults-only; route not wired
  /// (HAR): prepare + validate, draft only. Under-18 ages
  /// and minor signals hard-block with no unlock.
  Widget _fListPanel() {
    Widget field(
      TextEditingController controller,
      String label, {
      int maxLines = 1,
      String? hint,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        enabled: !_uploading,
        onChanged: (_) => setState(() {}),
      ),
    );
    Widget section(String title, List<String> fields, String prefix) =>
        ExpansionTile(
          title: Text(context.tr(title)),
          children: [
            for (final String name in fields)
              field(_fListFieldController(prefix, name), name),
          ],
        );
    final FListSubmissionDetails details = _currentFList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text(
          context.tr('F-List character details (adults only)'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        field(_flNameController, 'Character name (required)'),
        field(
          _flDescriptionController,
          'Description (BBCode, preview on F-List)',
          maxLines: 6,
        ),
        field(
          _flAvatarController,
          'Avatar ${fListAvatarSize}x$fListAvatarSize (file/URL/post)',
        ),
        for (final (String, bool, ValueChanged<bool>) entry
            in <(String, bool, ValueChanged<bool>)>[
              (
                'Remove avatar',
                _flist.removeAvatar,
                (bool v) =>
                    setState(() => _flist = _flist.copyWith(removeAvatar: v)),
              ),
              (
                'Make this character public',
                _flist.isPublic,
                (bool v) =>
                    setState(() => _flist = _flist.copyWith(isPublic: v)),
              ),
              (
                'Display your timezone on this character',
                _flist.showTimezone,
                (bool v) =>
                    setState(() => _flist = _flist.copyWith(showTimezone: v)),
              ),
              (
                'Make this character unbookmarkable',
                _flist.unbookmarkable,
                (bool v) =>
                    setState(() => _flist = _flist.copyWith(unbookmarkable: v)),
              ),
              (
                'Display badges on this character',
                _flist.showBadges,
                (bool v) =>
                    setState(() => _flist = _flist.copyWith(showBadges: v)),
              ),
              (
                "Display this character's friends publicly",
                _flist.displayFriends,
                (bool v) =>
                    setState(() => _flist = _flist.copyWith(displayFriends: v)),
              ),
              (
                'Always display custom kinks at the top of kink lists',
                _flist.customKinksSortFirst,
                (bool v) => setState(
                  () => _flist = _flist.copyWith(customKinksSortFirst: v),
                ),
              ),
              (
                'Enable guestbook',
                _flist.guestbook,
                (bool v) =>
                    setState(() => _flist = _flist.copyWith(guestbook: v)),
              ),
              (
                'New guestbook posts require your approval',
                _flist.moderateGuestbook,
                (bool v) => setState(
                  () => _flist = _flist.copyWith(moderateGuestbook: v),
                ),
              ),
              (
                'Show this character in a character list',
                _flist.showInCharacterList,
                (bool v) => setState(
                  () => _flist = _flist.copyWith(showInCharacterList: v),
                ),
              ),
            ])
          SwitchListTile(
            title: Text(context.tr(entry.$1)),
            value: entry.$2,
            onChanged: _uploading ? null : entry.$3,
          ),
        field(_flCharacterListController, 'Character list'),
        field(
          _flImagesController,
          'Images (limit $fListImagesMax, PNG/JPG/GIF, '
          'under $fListImageMaxMb MB and $fListImageMaxSide px; '
          'one per line, line order = display order)',
          maxLines: 4,
        ),
        section('Contact details/Sites', fListContactSites, 'contact'),
        section('Sexual details', fListSexualDetailFields, 'sexual'),
        section('General details', fListGeneralDetailFields, 'general'),
        section('RPing preferences', fListRpingPreferenceFields, 'rping'),
        Text(context.tr('Kink categories: ${fListKinkCategories.join(', ')}.')),
        const SizedBox(height: 8),
        field(
          _flKinksController,
          'Kinks (one per line, Category: kink)',
          maxLines: 4,
        ),
        field(
          _flCustomKinksController,
          'Custom kinks (limit $fListCustomKinksMax, one per line)',
          maxLines: 4,
        ),
        for (final String problem in details.problems)
          Text('• ${context.tr(problem)}'),
      ],
    );
  }

  /// §643 Itaku: Post/Video/Images (multi)/Single Image/
  /// Commission/Tag. Route not wired (HAR), details prepare
  /// and validate like Weasyl/Inkbunny.
  Widget _itakuPanel() {
    Widget field(
      TextEditingController controller,
      String label, {
      int? maxLength,
      int maxLines = 1,
      String? hint,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        maxLength: maxLength,
        maxLines: maxLines,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        enabled: !_uploading,
        onChanged: (_) => setState(() {}),
      ),
    );
    final ItakuSubmissionDetails details = _currentItaku();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        _singleChoiceDropdown<ItakuSubmissionType>(
          label: 'Itaku type',
          value: _itaku.type,
          options: ItakuSubmissionType.values,
          labelFor: (type) => context.tr(type.label),
          onChanged: (type) {
            setState(() => _itaku = _itaku.copyWith(type: type));
            if (type.isMulti && !_multiUpload) _setMultiUpload(true);
            if (type == ItakuSubmissionType.video) {
              _setContentType(UploadContentType.video);
            }
          },
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(context.tr(_itaku.type.description)),
        ),
        field(_itTitleController, 'Title', maxLength: itakuPostTitleMax),
        field(
          _itDescriptionController,
          'Content',
          maxLength: itakuPostContentMax,
          maxLines: 4,
          hint: 'Formatting as on Itaku (kept verbatim)',
        ),
        field(_itTagsController, 'Tags'),
        field(_itSuggestedTagsController, 'Suggested tags'),
        field(_itTagSetsController, 'Tag sets'),
        field(
          _itImageSearchController,
          'Search existing images (folder / text / tags)',
        ),
        field(
          _itExistingImagesController,
          'Existing images (up to 20, one per line)',
          maxLines: 3,
        ),
        field(_itFoldersController, 'Folders'),
        field(
          _itContentWarningController,
          'Content warning',
          maxLength: itakuContentWarningMax,
        ),
        field(_itPollQuestionController, 'Poll question (optional)'),
        field(
          _itPollOptionsController,
          'Poll options (one per line)',
          maxLines: 3,
        ),
        _singleChoiceDropdown<ItakuRating>(
          label: 'Rating',
          value: _itaku.rating,
          options: ItakuRating.values,
          labelFor: (r) => r.label,
          onChanged: (r) => setState(() => _itaku = _itaku.copyWith(rating: r)),
        ),
        _singleChoiceDropdown<ItakuVisibility>(
          label: 'Visibility',
          value: _itaku.visibility,
          options: ItakuVisibility.values,
          labelFor: (v) => context.tr(v.label),
          onChanged: (v) =>
              setState(() => _itaku = _itaku.copyWith(visibility: v)),
        ),
        const SizedBox(height: 8),
        if (_itaku.type == ItakuSubmissionType.commission)
          field(_itCommissionController, 'Commission info'),
        if (_itaku.type == ItakuSubmissionType.tag)
          field(_itTagNameController, 'Tag name', maxLength: itakuTagNameMax),
        SwitchListTile(
          title: Text(context.tr('Supporter account (higher caps)')),
          value: _itaku.supporter,
          onChanged: _uploading
              ? null
              : (bool v) =>
                    setState(() => _itaku = _itaku.copyWith(supporter: v)),
        ),
        SwitchListTile(
          title: Text(context.tr('Share to feed')),
          value: _itaku.shareToFeed,
          onChanged: _uploading
              ? null
              : (bool v) =>
                    setState(() => _itaku = _itaku.copyWith(shareToFeed: v)),
        ),
        if (_itaku.type == ItakuSubmissionType.video)
          Text(
            context.tr(
              'Video: 250 MB (supporter 10 GB), title '
              'required, at least 5 tags, suggested tags / '
              'tag sets / folders / Public Gallery / CW / '
              'share to feed / rating above.',
            ),
          ),
        if (_itaku.type == ItakuSubmissionType.images) ...[
          Text(
            context.tr(
              'Images: 10 MB each (supporter 200 MB), '
              'combined 250 MB (supporter 1 GB).',
            ),
          ),
          field(_itHistoryController, 'History', maxLines: 2),
        ],
        if (_itaku.type == ItakuSubmissionType.singleImage)
          Text(
            context.tr(
              'Single Image: 10 MB (supporter 200 MB), same '
              'form as Video. The multi uploader shares '
              'to the feed.',
            ),
          ),
        if (_itaku.type == ItakuSubmissionType.commission) ...[
          _singleChoiceDropdown<ItakuCommissionKind>(
            label: 'Commission kind',
            value: _itaku.commissionKind,
            options: ItakuCommissionKind.values,
            labelFor: (k) => k.label,
            onChanged: (k) =>
                setState(() => _itaku = _itaku.copyWith(commissionKind: k)),
          ),
          _singleChoiceDropdown<ItakuPricing>(
            label: 'Pricing',
            value: _itaku.pricing,
            options: ItakuPricing.values,
            labelFor: (pr) => context.tr(pr.label),
            onChanged: (pr) =>
                setState(() => _itaku = _itaku.copyWith(pricing: pr)),
          ),
          const SizedBox(height: 8),
          field(_itCurrencyController, 'Currency'),
          field(_itPriceMinController, 'Min price'),
          field(_itPriceMaxController, 'Max price'),
          field(
            _itReferencesController,
            'Reference images (up to 8, one per line)',
            maxLines: 3,
          ),
          Text(
            context.tr(
              '1 thumbnail: use the shared thumbnail above. '
              'Payments and bids are never automated.',
            ),
          ),
          field(_itSlotsController, 'Slots'),
          field(_itHoursController, 'Hours'),
          field(_itExampleController, 'Example'),
        ],
        if (_itaku.type == ItakuSubmissionType.tag) ...[
          field(_itTagCategoryController, 'Category (e.g. General)'),
          field(_itTagParentController, 'Parent / root tag'),
          field(_itTagSynonymController, 'Synonym of'),
          field(_itTagWarningController, 'Warning', maxLines: 2),
          Text(
            context.tr(
              'Tag name up to 60, underscores not spaces; '
              'description up to 5000 above.',
            ),
          ),
        ],
        for (final String problem in details.problems)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('• ${context.tr(problem)}'),
          ),
      ],
    );
  }

  /// §642 DeviantArt submit menu: Deviation/DreamUp/Video/
  /// Publish/Sell. DreamUp (AI) only on explicit pick.
  /// Deviations: images/video/GIF or Studio; multi up to 10,
  /// title 90, Adult/No AI/Includes AI, recommended tags,
  /// description, gallery, group, sell, visibility,
  /// details/license/legal, comments, scraps, original
  /// download, save to Studio.
  Widget _deviantArtPanel() {
    Widget toggle(String label, bool value, void Function(bool) onChanged) =>
        SwitchListTile(
          title: Text(context.tr(label)),
          value: value,
          onChanged: _uploading
              ? null
              : (bool v) => setState(() => onChanged(v)),
        );
    Widget field(
      TextEditingController controller,
      String label, {
      int maxLines = 1,
      int? maxLength,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
        ),
        maxLines: maxLines,
        maxLength: maxLength,
        enabled: !_uploading,
        onChanged: (_) => setState(() {}),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        Text(
          context.tr('DeviantArt submit'),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: Text(
            context.tr(
              'Deviations: images, video or GIF, or made in '
              'Studio. Multi up to 10 files.',
            ),
          ),
        ),
        _singleChoiceDropdown<DeviantArtSubmitType>(
          label: 'DeviantArt type',
          value: _daSubmitType,
          options: DeviantArtSubmitType.values,
          labelFor: (type) => context.tr(type.label),
          onChanged: (type) => setState(() {
            _daSubmitType = type;
            if (type.isAi) {
              _daDetails = _daDetails.copyWith(
                aiMark: DeviantArtAiMark.includesAi,
              );
            }
          }),
        ),
        if (_daSubmitType.blockReason != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(context.tr(_daSubmitType.blockReason!)),
          ),
        const SizedBox(height: 8),
        field(
          _daTitleController,
          'Title (DeviantArt, max 90)',
          maxLength: deviantArtTitleMaxChars,
        ),
        toggle(
          'Adult',
          _daDetails.adult,
          (v) => _daDetails = _daDetails.copyWith(adult: v),
        ),
        _singleChoiceDropdown<DeviantArtAiMark>(
          label: 'AI mark',
          value: _daDetails.aiMark,
          options: DeviantArtAiMark.values,
          labelFor: (m) => context.tr(m.label),
          onChanged: (m) =>
              setState(() => _daDetails = _daDetails.copyWith(aiMark: m)),
        ),
        const SizedBox(height: 8),
        field(_daTagsController, 'Recommended tags'),
        field(
          _daDescriptionController,
          'Description (DeviantArt)',
          maxLines: 4,
        ),
        field(_daGalleryController, 'Gallery'),
        field(_daGroupController, 'Group'),
        _singleChoiceDropdown<DeviantArtSellKind>(
          label: 'Sell',
          value: _daDetails.sellKind,
          options: DeviantArtSellKind.values,
          labelFor: (k) => context.tr(k.label),
          onChanged: (k) =>
              setState(() => _daDetails = _daDetails.copyWith(sellKind: k)),
        ),
        const SizedBox(height: 8),
        _singleChoiceDropdown<DeviantArtVisibility>(
          label: 'Visibility',
          value: _daDetails.visibility,
          options: DeviantArtVisibility.values,
          labelFor: (v) => context.tr(v.label),
          onChanged: (v) =>
              setState(() => _daDetails = _daDetails.copyWith(visibility: v)),
        ),
        const SizedBox(height: 8),
        field(_daDetailsController, 'Details', maxLines: 3),
        field(_daLicenseController, 'License'),
        field(_daLegalController, 'Legal', maxLines: 3),
        toggle(
          'Comments',
          _daDetails.comments,
          (v) => _daDetails = _daDetails.copyWith(comments: v),
        ),
        toggle(
          'Scraps',
          _daDetails.scraps,
          (v) => _daDetails = _daDetails.copyWith(scraps: v),
        ),
        toggle(
          'Download original',
          _daDetails.downloadOriginal,
          (v) => _daDetails = _daDetails.copyWith(downloadOriginal: v),
        ),
        toggle(
          'Save to Studio',
          _daDetails.saveToStudio,
          (v) => _daDetails = _daDetails.copyWith(saveToStudio: v),
        ),
        toggle(
          'Made in Studio',
          _daDetails.fromStudio,
          (v) => _daDetails = _daDetails.copyWith(fromStudio: v),
        ),
      ],
    );
  }

  /// §642: the series editor — ordered files, each with its
  /// own title/description/tags/type/age/thumbnail, plus the
  /// publish-immediately and apply-rating-to-all options.
  Widget _multiCard(List<Identity> selected) {
    final ({List<String> errors, List<String> warnings})
    problems = soFurryMultiItemProblems(
      [
        for (final _MultiEntry e in _multiItems)
          e.toItem().copyWith(
            title: uploadFieldOrGlobal(e.titleController.text, _globalTitle),
            description: uploadFieldOrGlobal(
              e.descriptionController.text,
              _globalDescription,
            ),
            tags: uploadFieldOrGlobal(e.tagsController.text, _globalTags),
          ),
      ],
      fileSizes: [for (final _MultiEntry e in _multiItems) e.file?.size ?? 0],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (int i = 0; i < _multiItems.length; i++)
          _multiItemCard(i, _multiItems[i], selected),
        FilledButton.tonalIcon(
          onPressed: _uploading ? null : _pickMultiFiles,
          icon: const Icon(Icons.library_add),
          label: Text(
            context.tr(
              _multiItems.isEmpty
                  ? 'Pick files for the series'
                  : 'Add more files',
            ),
          ),
        ),
        SwitchListTile(
          title: Text(context.tr('Publish immediately')),
          subtitle: Text(
            context.tr(
              'Off keeps the series as a draft/slots where the '
              'source supports it (SoFurry); wired routes that '
              'publish on upload say so in their preview.',
            ),
          ),
          value: _publishImmediately,
          onChanged: _uploading
              ? null
              : (bool value) => setState(() => _publishImmediately = value),
        ),
        SwitchListTile(
          title: Text(context.tr('Apply rating to all files')),
          subtitle: Text(
            context.tr(
              'The Rating picker sets every file age '
              '(Safe=Clean, Suggestive/Questionable=Mature, '
              'Explicit=Adult).',
            ),
          ),
          value: _applyRatingAll,
          onChanged: _uploading
              ? null
              : (bool value) => setState(() {
                  _applyRatingAll = value;
                  if (value) {
                    for (final _MultiEntry e in _multiItems) {
                      e.age = UploadItemAge.fromRatingWord(_rating);
                    }
                  }
                }),
        ),
        if (selected.any((identity) => isSoFurryHost(identity.host)))
          _sourceDetailsSection(
            title: 'SoFurry multi-upload details',
            host: 'sofurry.com',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr(
                    'Per file title, description (required), '
                    'type Drawing/Comic/Animation/3D Model/Other, '
                    'age Clean/Mature/Adult, 5 tags recommended; '
                    'formats jpeg/jpg/png 50 MB, mp3/ogg 100 MB, '
                    'webm/mp4 500 MB, gif 100 MB, txt/html 20 MB, '
                    'glb/gltf 30 MB; slots and the daily limit '
                    'apply on the site. Its upload route is not '
                    'wired yet — a sanitized HAR of the multi '
                    'submit flow wires it.',
                  ),
                ),
                for (final String error in problems.errors)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '• $error',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                for (final String warning in problems.warnings)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('• $warning'),
                  ),
              ],
            ),
          ),
        if (selected.any((identity) => isBlueskyHost(identity.host)))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.tr('Bluesky sends up to 4 images as one post today.'),
            ),
          ),
        if (selected.any((identity) => isInkbunnyHost(identity.host)))
          _sourceDetailsSection(
            title: 'Inkbunny details',
            host: 'inkbunny.net',
            child: _inkbunnyCard(),
          ),
        if (selected.any((identity) => isWeasylHost(identity.host)))
          _sourceDetailsSection(
            title: 'Weasyl details',
            host: 'weasyl.com',
            child: _weasylCard(),
          ),
      ],
    );
  }

  /// §642 Weasyl: Visual/Literary/Multimedia/Character/
  /// Journal with the shared info/options block.
  Widget _weasylCard() {
    Widget toggle(String label, bool value, void Function(bool) onChanged) =>
        SwitchListTile(
          title: Text(context.tr(label)),
          value: value,
          onChanged: _uploading
              ? null
              : (bool v) => setState(() => onChanged(v)),
        );
    Widget field(
      TextEditingController controller,
      String label, {
      int maxLines = 1,
      String? hint,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        maxLines: maxLines,
        enabled: !_uploading,
        onChanged: (_) => setState(() {}),
      ),
    );
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text(
                context.tr(
                  'Visual JPEG/PNG/GIF/WebP 50 MB with thumbnail; '
                  'Literary MD/TXT 2 MB or PDF 10 MB, or Google '
                  'Docs embed, cover 10 MB; Multimedia MP3 '
                  '15 MB, SWF 50 MB or embed. '
                  'Weasyl upload route is not wired yet — a '
                  'sanitized HAR of its submit flow wires it.',
                ),
              ),
            ),
            _singleChoiceDropdown<WeasylSubmissionType>(
              label: 'Weasyl type',
              value: _weasyl.type,
              options: WeasylSubmissionType.values,
              labelFor: (type) => context.tr(type.label),
              onChanged: (type) =>
                  setState(() => _weasyl = _weasyl.copyWith(type: type)),
            ),
            if (_weasyl.type == WeasylSubmissionType.multimedia) ...[
              const SizedBox(height: 8),
              _singleChoiceDropdown<WeasylMultimediaKind>(
                label: 'Multimedia kind',
                value: _weasyl.multimediaKind,
                options: WeasylMultimediaKind.values,
                labelFor: (k) => context.tr(k.label),
                onChanged: (k) => setState(
                  () => _weasyl = _weasyl.copyWith(multimediaKind: k),
                ),
              ),
            ],
            if (_weasyl.type == WeasylSubmissionType.literary) ...[
              const SizedBox(height: 8),
              _singleChoiceDropdown<WeasylLiterarySource>(
                label: 'Literary source',
                value: _weasyl.literarySource,
                options: WeasylLiterarySource.values,
                labelFor: (src) => context.tr(src.label),
                onChanged: (src) => setState(
                  () => _weasyl = _weasyl.copyWith(literarySource: src),
                ),
              ),
              if (_weasyl.literarySource ==
                  WeasylLiterarySource.googleDocs) ...[
                const SizedBox(height: 8),
                field(
                  _wzEmbedController,
                  'Google Docs embed link',
                  hint: 'https://docs.google.com/document/d/…',
                ),
              ],
            ],
            if (_weasyl.type == WeasylSubmissionType.multimedia &&
                _weasyl.multimediaKind == WeasylMultimediaKind.embed) ...[
              const SizedBox(height: 8),
              field(
                _wzEmbedLinkController,
                'Embed link (Bandcamp/Sketchfab/SoundCloud/Vimeo/YouTube)',
              ),
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Embeds get no auto thumbnail on Weasyl — '
                  'set a custom thumbnail/cover.',
                ),
              ),
            ],
            if (_weasyl.type == WeasylSubmissionType.character) ...[
              const SizedBox(height: 8),
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text(
                  'Character picture 50 MB with thumbnail; '
                  'bio below, rating/description/tags/'
                  'friends-only in the shared block.',
                ),
              ),
              field(_wzCharNameController, 'Character name'),
              field(_wzCharAgeController, 'Age'),
              field(_wzCharGenderController, 'Gender'),
              field(_wzCharHeightController, 'Height'),
              field(_wzCharWeightController, 'Weight'),
              field(_wzCharSpeciesController, 'Species'),
            ],
            if (_weasyl.type == WeasylSubmissionType.journal) ...[
              const SizedBox(height: 8),
              field(_wzJournalController, 'Journal content', maxLines: 6),
            ],
            const SizedBox(height: 8),
            field(_wzTitleController, 'Title (Weasyl, empty = global)'),
            field(_wzSubcategoryController, 'Subcategory'),
            field(_wzFolderController, 'Folder'),
            _singleChoiceDropdown<WeasylRating>(
              label: 'Rating',
              value: _weasyl.rating,
              options: WeasylRating.values,
              labelFor: (r) => context.tr(r.label),
              onChanged: (r) =>
                  setState(() => _weasyl = _weasyl.copyWith(rating: r)),
            ),
            const SizedBox(height: 8),
            field(
              _wzDescriptionController,
              'Description (Weasyl, empty = global)',
              maxLines: 4,
            ),
            field(
              _wzTagsController,
              'Tags (empty = global; spaces, underscores inside)',
              hint: 'red_fox sunset',
            ),
            toggle(
              'Custom thumbnail',
              _weasyl.customThumbnail,
              (v) => _weasyl = _weasyl.copyWith(customThumbnail: v),
            ),
            toggle(
              'Critique welcome',
              _weasyl.critiqueWelcome,
              (v) => _weasyl = _weasyl.copyWith(critiqueWelcome: v),
            ),
            toggle(
              'Friends only',
              _weasyl.friendsOnly,
              (v) => _weasyl = _weasyl.copyWith(friendsOnly: v),
            ),
            toggle(
              'No notifications',
              _weasyl.noNotifications,
              (v) => _weasyl = _weasyl.copyWith(noNotifications: v),
            ),
            for (final String problem in _currentWeasyl().problems)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $problem'),
              ),
          ],
        ),
      ),
    );
  }

  /// §642 Inkbunny details: type/character sheet/scraps,
  /// required title, description 100k, keywords min 4
  /// (commas, underscores; sex/species/themes/other groups),
  /// rating checkboxes, pools, friends/block guests/keyword
  /// suggestions/lock comments, visibility + notify.
  Widget _inkbunnyCard() {
    final InkbunnySubmissionDetails details = _currentInkbunny();
    Widget toggle(String label, bool value, void Function(bool) onChanged) =>
        SwitchListTile(
          title: Text(context.tr(label)),
          value: value,
          onChanged: _uploading
              ? null
              : (bool v) => setState(() => onChanged(v)),
        );
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            _singleChoiceDropdown<InkbunnySubmissionType>(
              label: 'Inkbunny type',
              value: _inkbunny.type,
              options: InkbunnySubmissionType.values,
              labelFor: (type) => context.tr(type.label),
              onChanged: (type) =>
                  setState(() => _inkbunny = _inkbunny.copyWith(type: type)),
            ),
            toggle(
              'Character sheet',
              _inkbunny.characterSheet,
              (v) => _inkbunny = _inkbunny.copyWith(characterSheet: v),
            ),
            toggle(
              'Scraps',
              _inkbunny.scraps,
              (v) => _inkbunny = _inkbunny.copyWith(scraps: v),
            ),
            TextField(
              controller: _ibTitleController,
              decoration: const InputDecoration(
                labelText: 'Title (required on Inkbunny)',
                border: OutlineInputBorder(),
              ),
              enabled: !_uploading,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _ibDescriptionController,
              decoration: InputDecoration(
                labelText: 'Description (Inkbunny)',
                helperText:
                    '${_ibDescriptionController.text.length} / '
                    '$inkbunnyDescriptionMaxChars',
                border: const OutlineInputBorder(),
              ),
              maxLines: 4,
              enabled: !_uploading,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _ibKeywordsController,
              decoration: const InputDecoration(
                labelText: 'Keywords (min 4, commas, underscores)',
                hintText: 'male, canine, romance, solo',
                border: OutlineInputBorder(),
              ),
              enabled: !_uploading,
              onChanged: (_) => setState(() {}),
            ),
            for (final MapEntry<String, List<String>> group
                in inkbunnyKeywordGroups.entries) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Text(
                  context.tr(group.key),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final String keyword in group.value)
                    FilterChip(
                      label: Text(keyword),
                      selected: details.keywordList.contains(keyword),
                      onSelected: _uploading
                          ? null
                          : (_) => setState(() {
                              final List<String> list = [
                                ...details.keywordList,
                              ];
                              if (list.contains(keyword)) {
                                list.remove(keyword);
                              } else {
                                list.add(keyword);
                              }
                              _ibKeywordsController.text = list.join(', ');
                            }),
                    ),
                ],
              ),
            ],
            const Padding(
              padding: EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                'Rating',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            for (final InkbunnyRatingFlag flag in InkbunnyRatingFlag.values)
              CheckboxListTile(
                title: Text(context.tr(flag.label)),
                value: _inkbunny.ratingFlags.contains(flag),
                onChanged: _uploading
                    ? null
                    : (bool? v) => setState(() {
                        final Set<InkbunnyRatingFlag> flags = {
                          ..._inkbunny.ratingFlags,
                        };
                        if (v == true) {
                          flags.add(flag);
                        } else {
                          flags.remove(flag);
                        }
                        _inkbunny = _inkbunny.copyWith(ratingFlags: flags);
                      }),
              ),
            TextField(
              controller: _ibPoolsController,
              decoration: const InputDecoration(
                labelText: 'Pools (names/ids, comma-separated)',
                border: OutlineInputBorder(),
              ),
              enabled: !_uploading,
            ),
            toggle(
              'Friends only',
              _inkbunny.friendsOnly,
              (v) => _inkbunny = _inkbunny.copyWith(friendsOnly: v),
            ),
            toggle(
              'Block guests',
              _inkbunny.blockGuests,
              (v) => _inkbunny = _inkbunny.copyWith(blockGuests: v),
            ),
            toggle(
              'Keyword suggestions',
              _inkbunny.keywordSuggestions,
              (v) => _inkbunny = _inkbunny.copyWith(keywordSuggestions: v),
            ),
            toggle(
              'Lock comments',
              _inkbunny.lockComments,
              (v) => _inkbunny = _inkbunny.copyWith(lockComments: v),
            ),
            _singleChoiceDropdown<InkbunnyVisibility>(
              label: 'Visibility',
              value: _inkbunny.visibility,
              options: InkbunnyVisibility.values,
              labelFor: (v) => context.tr(v.label),
              onChanged: (v) =>
                  setState(() => _inkbunny = _inkbunny.copyWith(visibility: v)),
            ),
            toggle(
              'Notify watchers',
              _inkbunny.notifyWatchers,
              (v) => _inkbunny = _inkbunny.copyWith(notifyWatchers: v),
            ),
            for (final String problem in details.problems)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('• $problem'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _multiItemCard(int index, _MultiEntry entry, List<Identity> selected) {
    final bool soFurrySelected = selected.any(
      (identity) => isSoFurryHost(identity.host),
    );
    final PlatformFile? file = entry.file;
    final String extension = entry.displayName.split('.').last.toLowerCase();
    final bool previewable =
        file != null &&
        {'jpg', 'jpeg', 'png', 'gif', 'webp'}.contains(extension) &&
        (file.path != null || file.bytes != null);
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 64,
                  height: 64,
                  child: previewable
                      ? (file.path != null
                            ? Image.file(File(file.path!), fit: BoxFit.contain)
                            : Image.memory(file.bytes!, fit: BoxFit.contain))
                      : ColoredBox(
                          color: Theme.of(
                            context,
                          ).colorScheme.surfaceContainerHighest,
                          child: Icon(
                            file == null
                                ? Icons.broken_image_outlined
                                : Icons.insert_drive_file_outlined,
                          ),
                        ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${index + 1}. ${entry.displayName}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      Text(
                        file == null
                            ? 'Missing — re-pick or remove this slot'
                            : _formatBytes(file.size),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: context.tr('Move up'),
                  onPressed: _uploading || index == 0
                      ? null
                      : () => setState(() {
                          _multiItems.removeAt(index);
                          _multiItems.insert(index - 1, entry);
                        }),
                ),
                IconButton(
                  icon: const Icon(Icons.arrow_downward),
                  tooltip: context.tr('Move down'),
                  onPressed: _uploading || index == _multiItems.length - 1
                      ? null
                      : () => setState(() {
                          _multiItems.removeAt(index);
                          _multiItems.insert(index + 1, entry);
                        }),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: context.tr('Remove file'),
                  onPressed: _uploading
                      ? null
                      : () => setState(() {
                          _multiItems.removeAt(index);
                          entry.dispose();
                        }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: entry.titleController,
              decoration: const InputDecoration(
                labelText: 'Title (empty = global)',
                border: OutlineInputBorder(),
              ),
              enabled: !_uploading,
            ),
            const SizedBox(height: 8),
            TextField(
              controller: entry.descriptionController,
              decoration: InputDecoration(
                labelText: soFurrySelected
                    ? 'Description (required on SoFurry, empty = global)'
                    : 'Description (empty = global)',
                border: OutlineInputBorder(),
              ),
              maxLines: 3,
              enabled: !_uploading,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: entry.tagsController,
              decoration: InputDecoration(
                labelText: soFurrySelected
                    ? 'Tags (5+ on SoFurry, empty = global)'
                    : 'Tags (empty = global)',
                hintText: 'Commas, Enter or spaces; empty inherits series tags',
                border: OutlineInputBorder(),
              ),
              enabled: !_uploading,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: DropdownMenu<UploadItemType>(
                    initialSelection: entry.type,
                    label: Text(context.tr('Type')),
                    expandedInsets: EdgeInsets.zero,
                    enabled: !_uploading,
                    onSelected: (UploadItemType? value) {
                      if (value == null) return;
                      setState(() => entry.type = value);
                    },
                    dropdownMenuEntries: [
                      for (final UploadItemType type in UploadItemType.values)
                        DropdownMenuEntry<UploadItemType>(
                          value: type,
                          label: type.label,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownMenu<UploadItemAge>(
                    initialSelection: entry.age,
                    label: Text(context.tr('Age')),
                    expandedInsets: EdgeInsets.zero,
                    enabled: !_uploading && !_applyRatingAll,
                    onSelected: (UploadItemAge? value) {
                      if (value == null) return;
                      setState(() => entry.age = value);
                    },
                    dropdownMenuEntries: [
                      for (final UploadItemAge age in UploadItemAge.values)
                        DropdownMenuEntry<UploadItemAge>(
                          value: age,
                          label: age.label,
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            CoverImageField(
              cover: entry.thumbnail,
              label: 'Thumbnail',
              fit: BoxFit.contain,
              enabled: !_uploading,
              onChanged: (NoteImage? value) =>
                  setState(() => entry.thumbnail = value),
            ),
            if (soFurrySelected) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _uploading || entry.thumbnail == null
                      ? null
                      : () => setState(() => entry.thumbnail = null),
                  icon: const Icon(Icons.refresh),
                  label: Text(context.tr('Regenerate thumbnail')),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: DropdownMenu<UploadItemCategory>(
                      initialSelection: entry.category,
                      label: Text(context.tr('Category')),
                      expandedInsets: EdgeInsets.zero,
                      enabled: !_uploading,
                      onSelected: (UploadItemCategory? value) {
                        if (value == null) return;
                        setState(() => entry.category = value);
                      },
                      dropdownMenuEntries: [
                        for (final UploadItemCategory category
                            in UploadItemCategory.values)
                          DropdownMenuEntry<UploadItemCategory>(
                            value: category,
                            label: category.label,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownMenu<UploadItemPrivacy>(
                      initialSelection: entry.privacy,
                      label: Text(context.tr('Privacy')),
                      expandedInsets: EdgeInsets.zero,
                      enabled: !_uploading,
                      onSelected: (UploadItemPrivacy? value) {
                        if (value == null) return;
                        setState(() => entry.privacy = value);
                      },
                      dropdownMenuEntries: [
                        for (final UploadItemPrivacy privacy
                            in UploadItemPrivacy.values)
                          DropdownMenuEntry<UploadItemPrivacy>(
                            value: privacy,
                            label: privacy.label,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: entry.purchaseLinkController,
                decoration: const InputDecoration(
                  labelText: 'Purchase link (optional)',
                  border: OutlineInputBorder(),
                ),
                enabled: !_uploading,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: entry.foldersController,
                decoration: const InputDecoration(
                  labelText: 'Folders (comma-separated)',
                  border: OutlineInputBorder(),
                ),
                enabled: !_uploading,
              ),
              for (final (String, bool, ValueChanged<bool>) option in [
                ('Optimize', entry.optimize, (bool v) => entry.optimize = v),
                (
                  'Pixel-perfect',
                  entry.pixelPerfect,
                  (bool v) => entry.pixelPerfect = v,
                ),
                (
                  'Allow downloads',
                  entry.allowDownloads,
                  (bool v) => entry.allowDownloads = v,
                ),
                (
                  'Allow comments',
                  entry.allowComments,
                  (bool v) => entry.allowComments = v,
                ),
                (
                  'Work in progress',
                  entry.workInProgress,
                  (bool v) => entry.workInProgress = v,
                ),
                (
                  'Advertisement',
                  entry.advertisement,
                  (bool v) => entry.advertisement = v,
                ),
              ])
                SwitchListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr(option.$1)),
                  value: option.$2,
                  onChanged: _uploading
                      ? null
                      : (bool value) => setState(() => option.$3(value)),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _targetTile(Identity identity, bool isCurrent) {
    final bool selected = _selectedTargets.contains(identity.id);
    final _TargetUpload? state = _targets[identity.id];
    // Every listed account shows here (§651): selecting one
    // reveals only its fields/panel/equivalents. One that
    // cannot upload still shows the reason and receives no
    // upload, but a source with a preparation panel stays
    // selectable. Yerf, anthro.art and Pixiv R-18 never reach this tile.
    final UploadTargetGuard guard = uploadTargetGuard(
      identity,
      contentType: _contentType,
      multiUpload: _multiUpload,
      rating: _rating,
    );
    return Column(
      children: [
        CheckboxListTile(
          value: selected,
          onChanged:
              _uploading ||
                  !isUploadTargetSelectable(
                    identity,
                    contentType: _contentType,
                    multiUpload: _multiUpload,
                    rating: _rating,
                  )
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
        if (selected && uploadTagReminder(identity.host) != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              context.tr(uploadTagReminder(identity.host)!),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        // §641: what will be sent here, already adapted to
        // this destination's equivalents (Explicit = R-18…).
        if (selected)
          _sourceDetailsSection(
            title: '${identity.username ?? identity.host} equivalents',
            host: identity.host,
            child: _adaptationPreview(identity),
          ),
        if (state != null) _targetProgress(identity, state),
      ],
    );
  }

  Widget _adaptationPreview(Identity identity) {
    final UploadAdaptation adapted = _adaptationFor(identity);
    final TextStyle? small = Theme.of(context).textTheme.bodySmall;
    String line(String label, String value) => '$label: $value';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.tr(
              adapted.wired
                  ? 'Will be sent as:'
                  : 'Equivalents here (not sent):',
            ),
            style: small?.copyWith(fontWeight: FontWeight.bold),
          ),
          if (_multiUpload)
            Text(
              line(
                'Multi-upload',
                '${_multiItems.length} files as one post/series'
                    '${_publishImmediately ? ', publish immediately' : ', not immediately'}',
              ),
              style: small,
            ),
          Text(line('Rating', adapted.ratingLabel), style: small),
          Text(line('Type', adapted.categoryLabel), style: small),
          if (adapted.title != null)
            Text(line('Title', adapted.title!), style: small),
          if (adapted.tags.isNotEmpty)
            Text(line('Tags', adapted.tags.join(', ')), style: small),
          if (adapted.description.isNotEmpty)
            Text(
              line('Description', adapted.description),
              style: small,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          if (adapted.sources.isNotEmpty)
            Text(line('Sources', adapted.sources.join(', ')), style: small),
          Text(adapted.anonymousLabel, style: small),
          Text(adapted.thumbnailLabel, style: small),
          for (final String note in adapted.notes)
            Text('• ${context.tr(note)}', style: small),
        ],
      ),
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
                  child: Text(context.tr('Cancel')),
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
                  child: Text(context.tr('View')),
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
                    child: Text(context.tr('View original')),
                  ),
                TextButton(
                  onPressed: _uploading ? null : () => _upload([identity]),
                  child: Text(context.tr('Retry')),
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
                  child: Text(context.tr('Retry')),
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Expanded(child: Text('Waiting to upload to $host…')),
                TextButton(
                  onPressed: () => _cancelTarget(identity),
                  child: Text(context.tr('Cancel')),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// §652 step cards: one clear tappable choice with icon,
  /// title and what it means. Disabled cards (the itch.io
  /// future slot, a type with no available source) say why.
  Widget _flowChoiceCard({
    required Widget leading,
    required String title,
    required String subtitle,
    required VoidCallback? onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: ListTile(
          leading: leading,
          title: Text(
            context.tr(title),
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          subtitle: Text(context.tr(subtitle)),
          trailing: const Icon(Icons.chevron_right),
          enabled: onTap != null,
          onTap: onTap,
        ),
      ),
    );
  }

  /// §652 step 1: Single, Multi, or an extra category that
  /// fits neither. Extras show per matching account family;
  /// itch.io shows disabled as the future slot. Custom Host
  /// uploads get their own category here later (Okami) and
  /// are not mixed into Single/Multi.
  List<Widget> _chooseStep(List<Identity>? identities) {
    return [
      Text(
        context.tr('What are you submitting?'),
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 16),
      _flowChoiceCard(
        leading: const Icon(Icons.upload_file, size: 32),
        title: 'Single upload',
        subtitle: 'One file or post to the sources that take it.',
        onTap: _uploading ? null : () => _chooseFlow(false),
      ),
      _flowChoiceCard(
        leading: const Icon(Icons.collections, size: 32),
        title: 'Multi upload',
        subtitle:
            'Several ordered files as one post/series, to the '
            'sources that take multi-upload.',
        onTap: _uploading ? null : () => _chooseFlow(true),
      ),
      const SizedBox(height: 8),
      Text(
        context.tr('Extra categories'),
        style: Theme.of(
          context,
        ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
      ),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        child: Text(
          context.tr(
            'Submission kinds that are neither a single upload '
            'nor a multi-upload.',
          ),
        ),
      ),
      if (identities == null)
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(child: HexagonalLoadingIndicator()),
        )
      else
        for (final SubmitExtraCategory category in submitExtraCategoriesFor(
          identities,
        ))
          _flowChoiceCard(
            leading: SiteFavicon(url: 'https://${category.host}', size: 32),
            title: category.label,
            subtitle: category.description,
            onTap: _uploading || !category.enabled
                ? null
                : () => _chooseExtra(category, identities),
          ),
      _draftsSection(identities ?? []),
    ];
  }

  /// §652 step 2: the content type. A type with no available
  /// source for the chosen single/multi shows disabled with
  /// that reason instead of opening an empty form.
  List<Widget> _typeStep(List<Identity>? identities) {
    IconData iconFor(UploadContentType type) => switch (type) {
      UploadContentType.artwork => Icons.image,
      UploadContentType.animation => Icons.animation,
      UploadContentType.video => Icons.videocam,
      UploadContentType.music => Icons.music_note,
      UploadContentType.writing => Icons.menu_book,
      UploadContentType.comic => Icons.auto_stories,
    };
    return [
      _flowHeader(
        _multiUpload ? 'Multi upload' : 'Single upload',
        onChange: () => setState(() => _step = 0),
      ),
      Text(
        context.tr('What type of content?'),
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 16),
      for (final UploadContentType type in UploadContentType.values)
        Builder(
          builder: (context) {
            final int count = identities == null
                ? -1
                : submitAvailableSources(
                    identities,
                    contentType: type,
                    multiUpload: _multiUpload,
                    rating: _rating,
                  ).length;
            return _flowChoiceCard(
              leading: Icon(iconFor(type), size: 32),
              title: type.label,
              subtitle: count < 0
                  ? 'Loading sources…'
                  : count == 0
                  ? 'No source available for this type'
                  : count == 1
                  ? '1 source available'
                  : '$count sources available',
              onTap: _uploading || count == 0 ? null : () => _chooseType(type),
            );
          },
        ),
    ];
  }

  /// §652: the chosen flow at the top of the type/form steps,
  /// with Change going back without losing any field.
  Widget _flowHeader(String title, {required VoidCallback onChange}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        child: ListTile(
          leading: _extra != null
              ? SiteFavicon(url: 'https://${_extra!.host}', size: 32)
              : Icon(
                  _multiUpload ? Icons.collections : Icons.upload_file,
                  size: 32,
                ),
          title: Text(
            context.tr(title),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          trailing: TextButton(
            onPressed: _uploading ? null : onChange,
            child: Text(context.tr('Change')),
          ),
        ),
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
            title: Text(context.tr('Upload')),
            actions: [
              IconButton(
                icon: const Icon(Icons.save),
                tooltip: context.tr('Save draft'),
                onPressed: _uploading ? null : () => _saveDraft(),
              ),
              IconButton(
                icon: const Icon(Icons.schedule),
                tooltip: context.tr('Schedule upload'),
                onPressed: _uploading ? null : _scheduleDraft,
              ),
            ],
          ),
        ),
        // Sections keep the menu button: the drawer lives on this page.
        // (The leading stays the custom back button: Upload is a
        // multi-step form and _goBack walks its steps.)
        drawer: routerDrawerFor(context),
        body: LimitedWidthLayout.builder(
          builder: (context) {
            final List<Identity>? identities = snapshot.data == null
                ? null
                : uploadTargetIdentities(snapshot.data!);
            if (identities != null) _lastIdentities = identities;
            final Identity? current = identities == null
                ? null
                : context.watch<IdentityClient>().identity;
            final List<Identity> eligible = identities == null
                ? []
                : _eligibleTargets(identities);
            // §651: selected = listed sources chosen for
            // details; only their fields/panels/equivalents
            // show. eligibleSelected is the subset an upload
            // actually sends to.
            final List<Identity> selected = identities == null
                ? []
                : uploadSelectedIdentities(identities, _selectedTargets);
            final List<Identity> eligibleSelected = eligible
                .where((identity) => _selectedTargets.contains(identity.id))
                .toList();
            final bool showFurAffinityPanel = _hasFurAffinityTarget(selected);
            // §652: step 3 lists only sources available for
            // the chosen single/multi + type (or the extra
            // category's family).
            final List<Identity> available = identities == null
                ? []
                : submitAvailableSources(
                    identities,
                    contentType: _contentType,
                    multiUpload: _multiUpload,
                    rating: _rating,
                    extra: _extra,
                  );
            final String? faFileError = _file == null
                ? null
                : validateFurAffinityUploadFile(
                    fileName: _file!.name,
                    fileSize: _file!.size,
                    type: _faType,
                  );
            final String? faUtf8Error = _file == null
                ? null
                : furAffinityUtf8Problem(
                    fileName: _file!.name,
                    bytes: _file!.bytes,
                  );
            final String? faThumbError = validateFurAffinityUploadThumbnail(
              _thumbnail?.value,
            );
            // §651: every field has a clear outlined start
            // and end; source sections are outlined cards.
            return Theme(
              data: Theme.of(context).copyWith(
                inputDecorationTheme: const InputDecorationTheme(
                  border: OutlineInputBorder(),
                  enabledBorder: OutlineInputBorder(),
                  focusedBorder: OutlineInputBorder(),
                ),
              ),
              child: ListView(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                children: [
                  if (widget.work != null) _workBanner(),
                  _dueDraftsCard(identities ?? []),
                  if (_step == 0) ..._chooseStep(identities),
                  if (_step == 1) ..._typeStep(identities),
                  if (_step == 2) ...[
                    _flowHeader(
                      _extra?.label ??
                          '${_multiUpload ? 'Multi upload' : 'Single upload'}'
                              ' · ${_contentType.label}',
                      onChange: () => setState(() => _step = 0),
                    ),
                    if (_multiUpload) _multiCard(selected) else _fileCard(),
                    if (!_multiUpload && _showPhilomenaPanel(selected))
                      _sourceDetailsSection(
                        title: 'Derpibooru / Philomena Fetch link',
                        host: _selectedHost(
                          selected,
                          isPhilomenaHost,
                          'derpibooru.org',
                        ),
                        child: _fetchCard(),
                      ),
                    const SizedBox(height: 16),
                    CoverImageField(
                      cover: _thumbnail,
                      label: 'Thumbnail',
                      fit: BoxFit.contain,
                      enabled: !_uploading,
                      onChanged: (NoteImage? value) =>
                          setState(() => _thumbnail = value),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        context.tr(
                          'Optional: pick a thumbnail file, image URL '
                          'or post link. Without one, the file image '
                          'or a video frame previews here; sites '
                          'generate their own thumbnail on upload.',
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _singleChoiceDropdown<String>(
                      label: 'Rating',
                      value: _rating,
                      options: philomenaUploadRatings,
                      labelFor: (rating) =>
                          rating[0].toUpperCase() + rating.substring(1),
                      optionEnabled: (rating) =>
                          rating == 'safe' ||
                          !selected.any(
                            (identity) => isE926Host(identity.host),
                          ),
                      onChanged: (rating) => setState(() {
                        _rating = rating;
                        if (_rating != 'safe') {
                          final bool hadE926 = _selectedTargets.any(
                            (id) => _lastIdentities.any(
                              (identity) =>
                                  identity.id == id &&
                                  isE926Host(identity.host),
                            ),
                          );
                          _deselectIncompatible();
                          if (hadE926) {
                            _formErrors = [
                              'e926 was deselected: it only '
                                  'allows Safe uploads, and '
                                  'the rating was not changed '
                                  'for you.',
                            ];
                          }
                        }
                        if (_applyRatingAll) {
                          for (final _MultiEntry e in _multiItems) {
                            e.age = UploadItemAge.fromRatingWord(_rating);
                          }
                        }
                      }),
                    ),
                    if (selected.any((identity) => isE926Host(identity.host)))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          context.tr(
                            'e926 is Safe-only: Suggestive, '
                            'Questionable and Explicit are not '
                            'selectable while e926 is selected. '
                            'Deselect e926 to use them; Safe is '
                            'never forced silently.',
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _titleController,
                      decoration: InputDecoration(
                        labelText: 'Title (global)',
                        hintText: context.tr(
                          'Applies to every selected source that '
                          'takes a title; a per-source title left '
                          'empty uses this, writing there '
                          'customizes only that source.',
                        ),
                        border: const OutlineInputBorder(),
                      ),
                      enabled: !_uploading,
                      onChanged: (_) => setState(() {}),
                    ),
                    // FurAffinity details, shown while an FA account
                    // exists (§643, so Story/Poetry/Music keep their
                    // selector): FA has a title (required, max 60
                    // chars) and a submit-form metadata set the other
                    // sites do not. The description is sent as plain
                    // text in the `message` field — FA's field takes
                    // BBCode, and plain text is valid BBCode.
                    if (showFurAffinityPanel)
                      _sourceDetailsSection(
                        title: 'FurAffinity details',
                        host: 'furaffinity.net',
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // §643 Submission Type (Okami captures):
                            // Artwork/Story/Poetry/Music with each type's
                            // formats, 10 MB cap and optional thumbnail.
                            _singleChoiceDropdown<FurAffinitySubmissionType>(
                              label: 'FurAffinity type',
                              value: _faType,
                              options: FurAffinitySubmissionType.values,
                              labelFor: (type) => context.tr(type.label),
                              onChanged: _setFurAffinityType,
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                context.tr(
                                  '${_faType.description} '
                                  'Formats: ${_faType.formatsLabel}. '
                                  'Max file size: 10 MB. '
                                  'Optional custom thumbnail: JPG, PNG '
                                  'or GIF.'
                                  '${_faType == FurAffinitySubmissionType.artwork ? ' Images over 3.7 MPix (QHD/WQHD/1440p/2K) are resized down by FurAffinity (FA+ members get a higher limit) — resize first to control the result.' : ''}'
                                  '${_faType.isWriting ? ' Plain-text (.txt) files must be UTF-8 or punctuation corrupts.' : ''}'
                                  '${_faType.routeWired ? '' : ' This type is not wired in the app yet — FurAffinity receives no upload until a sanitized HAR of its submit+finalize flow wires it; the draft keeps the type, file and thumbnail.'}',
                                ),
                              ),
                            ),
                            if (faFileError != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(context.tr(faFileError)),
                              ),
                            if (faUtf8Error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(context.tr(faUtf8Error)),
                              ),
                            if (faThumbError != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(context.tr(faThumbError)),
                              ),
                            if (furAffinityResizeWarning(
                                  width: _fileDimensions?.width,
                                  height: _fileDimensions?.height,
                                )
                                case final String faResizeWarning)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(context.tr(faResizeWarning)),
                              ),
                            Text(
                              context.tr(
                                'FurAffinity uses the global title above '
                                '(max 60 chars there).',
                              ),
                            ),
                            const SizedBox(height: 8),
                            DropdownMenu<String>(
                              initialSelection: _faCategory,
                              onSelected: (String? value) {
                                if (value == null || _uploading) return;
                                setState(() => _faCategory = value);
                              },
                              label: Text(context.tr('Category')),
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
                              label: Text(context.tr('Theme')),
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
                              label: Text(context.tr('Species')),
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
                              label: Text(context.tr('Gender')),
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
                              title: Text(context.tr('Upload to scraps')),
                              value: _faScrap,
                              onChanged: _uploading
                                  ? null
                                  : (bool value) =>
                                        setState(() => _faScrap = value),
                            ),
                            SwitchListTile(
                              title: Text(context.tr('Lock comments')),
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
                                  valueMapper: (FurAffinityFolder folder) =>
                                      folder.value,
                                  titleMapper: (FurAffinityFolder folder) =>
                                      folder.label,
                                  value: _faFolders
                                      .where(
                                        (FurAffinityFolder folder) =>
                                            _faFolderIds.contains(folder.value),
                                      )
                                      .toSet(),
                                  onChanged:
                                      (
                                        Set<FurAffinityFolder> selectedFolders,
                                      ) => setState(
                                        () => _faFolderIds
                                          ..clear()
                                          ..addAll(
                                            selectedFolders.map(
                                              (FurAffinityFolder folder) =>
                                                  folder.value,
                                            ),
                                          ),
                                      ),
                                  decoration: const InputDecoration(
                                    labelText: 'Folders',
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _faNewFolderController,
                              decoration: InputDecoration(
                                labelText: context.tr('New folder (optional)'),
                                hintText: context.tr(
                                  'Existing folders above; a new one is '
                                  'not created by the app yet (needs a HAR)',
                                ),
                                border: const OutlineInputBorder(),
                              ),
                              enabled: !_uploading,
                              onChanged: (_) => setState(() {}),
                            ),
                            const SizedBox(height: 8),
                            // §643 finalize preview: exactly what the
                            // finalize step sends, with its problems.
                            Builder(
                              builder: (context) {
                                final FurAffinityFinalizePreview preview =
                                    _faFinalizePreview(selected);
                                return Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          context.tr(
                                            'FurAffinity finalize preview',
                                          ),
                                          style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        for (final String line in preview.lines)
                                          Text(context.tr(line)),
                                        for (final String problem
                                            in preview.problems)
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              top: 4,
                                            ),
                                            child: Text(context.tr(problem)),
                                          ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 16),
                    _singleChoiceDropdown<UploadTagMode>(
                      label: 'Tags',
                      value: _tagMode,
                      options: UploadTagMode.values,
                      labelFor: (mode) => context.tr(mode.label),
                      onChanged: (mode) => setState(() => _tagMode = mode),
                    ),
                    const SizedBox(height: 8),
                    if (_tagMode == UploadTagMode.all) ...[
                      TagInput(
                        controller: _tagsController,
                        // §650: never autofocus in the long
                        // Submit scroll — scrolling past tags
                        // opened the keyboard untouched. Tap only.
                        autofocus: false,
                        labelText: 'Tags',
                        // Autocomplete like Gallery search, against
                        // the first selected source/account.
                        client: selected.isEmpty
                            ? null
                            : _tagClientFor(selected.first),
                      ),
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          context.tr(
                            'Shared by every selected source. Switch '
                            'to Per source for different tags on each '
                            'one — typed tags are kept either way.',
                          ),
                        ),
                      ),
                    ] else if (selected.isEmpty)
                      Text(
                        context.tr(
                          'Select a source below to write its tags. '
                          'An empty per-source field uses the shared '
                          'tags.',
                        ),
                      )
                    else
                      for (final Identity identity in selected) ...[
                        TagInput(
                          controller: _perSourceController(identity),
                          autofocus: false,
                          labelText:
                              'Tags — ${identity.username ?? identity.host} '
                              '(${identity.host})',
                          client: _tagClientFor(identity),
                        ),
                        if (uploadTagReminder(identity.host)
                            case final String reminder)
                          Padding(
                            padding: const EdgeInsets.only(top: 4, bottom: 12),
                            child: Text(context.tr(reminder)),
                          ),
                      ],
                    if (_showPhilomenaPanel(selected))
                      _sourceDetailsSection(
                        title: 'Derpibooru / Philomena details',
                        host: _selectedHost(
                          selected,
                          isPhilomenaHost,
                          'derpibooru.org',
                        ),
                        child: _derpibooruPanel(selected),
                      ),
                    if (_showE621Panel(selected))
                      _sourceDetailsSection(
                        title: 'e621 / blep.art details',
                        host: _selectedHost(
                          selected,
                          isDanbooruUploadHost,
                          'e621.net',
                        ),
                        child: _e621Panel(selected),
                      ),
                    if (selected.any(
                      (identity) => isDeviantArtHost(identity.host),
                    ))
                      _sourceDetailsSection(
                        title: 'DeviantArt details',
                        host: 'deviantart.com',
                        child: _deviantArtPanel(),
                      ),
                    if (selected.any(
                      (identity) => isBlueskyHost(identity.host),
                    ))
                      _sourceDetailsSection(
                        title: 'Bluesky details',
                        host: 'bsky.app',
                        child: _blueskyPanel(selected),
                      ),
                    if (selected.any((identity) => isPixivHost(identity.host)))
                      _sourceDetailsSection(
                        title: 'Pixiv details',
                        host: 'pixiv.net',
                        child: _pixivPanel(),
                      ),
                    if (selected.any((identity) => isItakuHost(identity.host)))
                      _sourceDetailsSection(
                        title: 'Itaku details',
                        host: _selectedHost(selected, isItakuHost, 'itaku.ee'),
                        child: _itakuPanel(),
                      ),
                    if (selected.any((identity) => isFanboxHost(identity.host)))
                      _sourceDetailsSection(
                        title: 'FANBOX details',
                        host: 'fanbox.cc',
                        child: _fanboxPanel(),
                      ),
                    if (selected.any(
                      (identity) => isWildDreamHost(identity.host),
                    ))
                      _sourceDetailsSection(
                        title: 'WildDream details',
                        host: 'wilddream.net',
                        child: _wildDreamPanel(),
                      ),
                    if (selected.any((identity) => isFListHost(identity.host)))
                      _sourceDetailsSection(
                        title: 'F-List details',
                        host: 'f-list.net',
                        child: _fListPanel(),
                      ),
                    if (selected.any((identity) => isSheezyHost(identity.host)))
                      _sourceDetailsSection(
                        title: 'Sheezy.Art details',
                        host: 'sheezy.art',
                        child: _sheezyPanel(),
                      ),
                    if (selected.any((identity) => isTumblrHost(identity.host)))
                      _sourceDetailsSection(
                        title: 'Tumblr details',
                        host: 'tumblr.com',
                        child: _tumblrPanel(),
                      ),
                    if (selected.any(
                      (identity) => isNewgroundsHost(identity.host),
                    ))
                      _sourceDetailsSection(
                        title: 'Newgrounds details',
                        host: 'newgrounds.com',
                        child: _newgroundsPanel(),
                      ),
                    if (selected.any(
                      (identity) => isPawpalzHost(identity.host),
                    ))
                      _sourceDetailsSection(
                        title: 'PawPalz details (18+)',
                        host: 'pawpalz.us',
                        child: _pawpalzPanel(),
                      ),
                    _channelsPanel(),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _descriptionController,
                      decoration: const InputDecoration(
                        labelText: 'Description (global)',
                        hintText:
                            'Applies where possible; a per-source description left empty uses this.',
                        border: OutlineInputBorder(),
                      ),
                      maxLines: 4,
                      enabled: !_uploading,
                    ),
                    if (_showPhilomenaPanel(selected)) ...[
                      SwitchListTile(
                        title: Text(context.tr('Description preview')),
                        subtitle: Text(
                          context.tr(
                            'Markdown as Derpibooru renders it; the '
                            'upload sends your markdown as written.',
                          ),
                        ),
                        value: _showDescriptionPreview,
                        onChanged: (bool value) =>
                            setState(() => _showDescriptionPreview = value),
                      ),
                      if (_showDescriptionPreview)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: _descriptionController.text.trim().isEmpty
                                ? Text(context.tr('Nothing to preview yet.'))
                                : DText(
                                    philomenaDescriptionPreviewText(
                                      _descriptionController.text,
                                    ),
                                  ),
                          ),
                        ),
                    ],
                    const SizedBox(height: 16),
                    TextField(
                      controller: _sourcesController,
                      decoration: InputDecoration(
                        labelText: 'Sources (optional)',
                        hintText: context.tr(
                          'One URL per line, up to 15 (10 on e621/blep.art; Bluesky appends them to the post text)',
                        ),
                        helperText:
                            '${parsePhilomenaUploadSources(_sourcesController.text).length}'
                            ' / $philomenaUploadMaxSources',
                        border: OutlineInputBorder(),
                      ),
                      maxLines: 3,
                      enabled: !_uploading,
                    ),
                    const SizedBox(height: 8),
                    // Anonymous posting only exists on Philomena sites;
                    // e621 and blep.art always post under the account.
                    if (selected.any(
                      (identity) => isPhilomenaHost(identity.host),
                    ))
                      SwitchListTile(
                        title: Text(context.tr('Post anonymously')),
                        subtitle: Text(
                          context.tr(
                            'Philomena sites only — e621, blep.art and Bluesky always post under your account.',
                          ),
                        ),
                        value: _anonymous,
                        onChanged: _uploading
                            ? null
                            : (bool value) =>
                                  setState(() => _anonymous = value),
                      ),
                    if (_hasBlueskyTarget(selected))
                      Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          context.tr(
                            'Bluesky: JPG/PNG/WebP up to 1 MB, post text (description + sources + hashtags) up to 300 characters. The rating picker becomes a content label (suggestive / nudity / sexual).',
                          ),
                        ),
                      ),
                    const Divider(),
                    Text(
                      context.tr('Upload to'),
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    if (identities == null)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Center(child: HexagonalLoadingIndicator()),
                      )
                    else if (snapshot.hasError)
                      IconMessage(
                        icon: Icon(Icons.warning_amber),
                        title: Text(context.tr('Failed to load accounts')),
                      )
                    else if (identities.isEmpty)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                context.tr(
                                  'No accounts yet. Add a Derpibooru, Tantabus, Furbooru, e621, e926 or blep.art account with an API key, a FurAffinity account with a website session, or a Bluesky account signed in with an app password.',
                                ),
                              ),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        const IdentitiesPage(),
                                  ),
                                ),
                                child: Text(context.tr('Manage accounts')),
                              ),
                            ],
                          ),
                        ),
                      )
                    else ...[
                      // §652: only sources available for the
                      // chosen filter (or extra family). Yerf,
                      // anthro.art and Pixiv R-18 never appear
                      // (§651); account-level reasons still show
                      // on each tile.
                      if (available.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            context.tr(
                              'No source available for this choice. '
                              'Go back and pick another type, or add '
                              'an account.',
                            ),
                          ),
                        ),
                      for (final Identity identity in available)
                        _targetTile(identity, identity == current),
                      if (available.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: FilledButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const IdentitiesPage(),
                              ),
                            ),
                            child: Text(context.tr('Manage accounts')),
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
                        label: Text(context.tr('Cancel all')),
                      )
                    else
                      FilledButton.icon(
                        onPressed: eligibleSelected.isEmpty
                            ? null
                            : () => _upload(eligibleSelected),
                        icon: const Icon(Icons.cloud_upload),
                        label: Text(
                          context.tr(_multiUpload ? 'Upload All' : 'Upload'),
                        ),
                      ),
                    const SizedBox(height: 16),
                    Text(
                      context.tr(
                        'Uploads are manual, one file at a time — review everything before you post. Philomena asks that automated tools never use the upload endpoint, and e621/blep.art/Bluesky uploads go through their official APIs the same way.',
                      ),
                      style: TextStyle(fontStyle: FontStyle.italic),
                    ),
                    const SizedBox(height: 16),
                    _draftsSection(identities ?? []),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
