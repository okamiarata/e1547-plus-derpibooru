import 'dart:convert';

import 'package:e1547/upload/data/content_type.dart';

export 'package:e1547/shared/data/hosts.dart' show isNewgroundsHost;

/// §646 Newgrounds Submit (Okami captures, 2026-12-16):
/// Game, Animation, Audio, Art, Dump and Blog, own work
/// only. The route is not wired and no route is invented:
/// prepare + validate, draft only, until a sanitized HAR
/// of each submit flow wires it. Gallery Movies/Video
/// stays the planned preset; this is the Submit half.
enum NewgroundsPostType {
  game('Game', {'swf', 'zip', 'html'}),
  animation('Animation', {'swf', 'mp4', 'mov', 'wmv', 'zip'}),
  audio('Audio', {'mp3', 'm4a', 'ogg', 'opus', 'oga'}),
  art('Art', {'webp', 'gif', 'jpg', 'jpeg', 'png'}),
  dump('Dump', {}),
  blog('Blog', {});

  const NewgroundsPostType(this.label, this.extensions);
  final String label;

  /// Main-file extensions; Game is SWF or HTML5 (zip),
  /// Dump/Blog take no main file here.
  final Set<String> extensions;

  UploadContentType? get contentType => switch (this) {
    NewgroundsPostType.animation => UploadContentType.animation,
    NewgroundsPostType.audio => UploadContentType.music,
    NewgroundsPostType.art => UploadContentType.artwork,
    NewgroundsPostType.blog => UploadContentType.writing,
    NewgroundsPostType.game || NewgroundsPostType.dump => null,
  };

  static NewgroundsPostType fromName(String? name) => NewgroundsPostType.values
      .firstWhere((t) => t.name == name, orElse: () => NewgroundsPostType.art);
}

/// Game file caps: SWF 250 MB, HTML5 zip 3 GB.
const int newgroundsGameSwfMaxMb = 250;
const int newgroundsGameZipMaxGb = 3;

/// At most 12 tags.
const int newgroundsMaxTags = 12;

/// Movie (Animation): SWF 250 MB, video formats 10 GB,
/// zip 2.5 GB, commentary 12,288, 10 images / 3 embeds.
const int newgroundsMovieSwfMaxMb = 250;
const int newgroundsMovieVideoMaxGb = 10;
const double newgroundsMovieZipMaxGb = 2.5;
const int newgroundsCommentaryMax = 12288;
const int newgroundsCommentaryMaxImages = 10;
const int newgroundsCommentaryMaxEmbeds = 3;

/// Audio: 250 MB, 320 kbps / 48 kHz, lossless supporter.
const int newgroundsAudioMaxMb = 250;
const int newgroundsAudioMaxKbps = 320;
const int newgroundsAudioMaxKhz = 48;

/// Audio rating letters E/T/M/A.
const List<String> newgroundsAudioRatings = ['E', 'T', 'M', 'A'];

/// Art images cap 150 MB; category Illustration.
const int newgroundsArtMaxMb = 150;
const String newgroundsArtCategory = 'Illustration';

/// Blog: message 32,768, comments realtime/approved/
/// none, rating E/T/M/A, mood.
const int newgroundsBlogMessageMax = 32768;
const List<String> newgroundsBlogCommentModes = [
  'Realtime',
  'Approved',
  'None',
];

/// Rating amount per axis: none / some / lots, plus the
/// explicit audio/text and adult commentary marks.
enum NewgroundsRatingAmount {
  none('None'),
  some('Some'),
  lots('Lots');

  const NewgroundsRatingAmount(this.label);
  final String label;

  static NewgroundsRatingAmount fromName(String? name) =>
      NewgroundsRatingAmount.values.firstWhere(
        (a) => a.name == name,
        orElse: () => NewgroundsRatingAmount.none,
      );
}

String? validateNewgroundsFile({
  required NewgroundsPostType type,
  required String fileName,
  int? fileSizeBytes,
}) {
  final String name = fileName.trim();
  if (name.isEmpty || type.extensions.isEmpty) return null;
  final String ext = name.contains('.')
      ? name.split('.').last.toLowerCase()
      : '';
  if (!type.extensions.contains(ext)) {
    return 'Newgrounds ${type.label} takes '
        '${type.extensions.join(', ')} — not .$ext.';
  }
  if (type == NewgroundsPostType.animation && fileSizeBytes != null) {
    if (ext == 'swf' && fileSizeBytes > newgroundsMovieSwfMaxMb * 1024 * 1024) {
      return 'Newgrounds Movie SWF caps at '
          '$newgroundsMovieSwfMaxMb MB.';
    }
    if (ext == 'zip' &&
        fileSizeBytes >
            (newgroundsMovieZipMaxGb * 1024 * 1024 * 1024).round()) {
      return 'Newgrounds Movie zip caps at '
          '$newgroundsMovieZipMaxGb GB.';
    }
    if (ext != 'swf' &&
        ext != 'zip' &&
        fileSizeBytes > newgroundsMovieVideoMaxGb * 1024 * 1024 * 1024) {
      return 'Newgrounds Movie video caps at '
          '$newgroundsMovieVideoMaxGb GB.';
    }
  }
  if (type == NewgroundsPostType.art &&
      fileSizeBytes != null &&
      fileSizeBytes > newgroundsArtMaxMb * 1024 * 1024) {
    return 'Newgrounds Art images cap at $newgroundsArtMaxMb MB.';
  }
  if (type == NewgroundsPostType.audio &&
      fileSizeBytes != null &&
      fileSizeBytes > newgroundsAudioMaxMb * 1024 * 1024) {
    return 'Newgrounds Audio caps at $newgroundsAudioMaxMb MB.';
  }
  if (type == NewgroundsPostType.game && fileSizeBytes != null) {
    if (ext == 'swf' && fileSizeBytes > newgroundsGameSwfMaxMb * 1024 * 1024) {
      return 'Newgrounds Game SWF caps at '
          '$newgroundsGameSwfMaxMb MB.';
    }
    if (ext == 'zip' &&
        fileSizeBytes > newgroundsGameZipMaxGb * 1024 * 1024 * 1024) {
      return 'Newgrounds Game HTML5 zip caps at '
          '$newgroundsGameZipMaxGb GB.';
    }
  }
  return null;
}

class NewgroundsSubmissionDetails {
  const NewgroundsSubmissionDetails({
    this.type = NewgroundsPostType.art,
    this.title = '',
    this.shortDescription = '',
    this.mainFile = '',
    this.fileSizeBytes,
    this.icon = '',
    this.genre = '',
    this.nudity = NewgroundsRatingAmount.none,
    this.violence = NewgroundsRatingAmount.none,
    this.explicitAudioText = false,
    this.adultCommentary = false,
    this.commentary = '',
    this.tags = '',
    this.ownWork = false,
    this.advanced = '',
    this.allowEmbedding = false,
    this.requireLogin = false,
    this.allowFullscreen = true,
    this.awards = '',
    this.projectVars = '',
    this.scheduleDate = '',
    this.scheduleTimezone = '',
    this.template = '',
    this.credits = '',
    this.team = '',
    this.preview = '',
    this.api = '',
    this.commentaryImages = 0,
    this.commentaryEmbeds = 0,
    this.originalOrScouted = '',
    this.bitrateKbps,
    this.sampleRateKhz,
    this.losslessSupporter = false,
    this.audioRating = 'E',
    this.allowDownloads = true,
    this.ownership = '',
    this.creativeCommons = '',
    this.usage = '',
    this.category = newgroundsArtCategory,
    this.finishedNotSketch = false,
    this.scouted = false,
    this.blogComments = 'Realtime',
    this.blogRating = 'E',
    this.mood = '',
  });

  final NewgroundsPostType type;

  /// Required (Game form: title, then icon after it).
  final String title;

  /// Required short description (Game).
  final String shortDescription;
  final String mainFile;
  final int? fileSizeBytes;

  /// Icon, asked right after the title on Game.
  final String icon;
  final String genre;
  final NewgroundsRatingAmount nudity;
  final NewgroundsRatingAmount violence;
  final bool explicitAudioText;
  final bool adultCommentary;
  final String commentary;
  final String tags;

  /// Own work only — required to prepare any type.
  final bool ownWork;

  /// Advanced options text, embedding/login/fullscreen
  /// switches, awards and project variables as written.
  final String advanced;
  final bool allowEmbedding;
  final bool requireLogin;
  final bool allowFullscreen;
  final String awards;
  final String projectVars;

  /// Scheduled publish date + timezone as written.
  final String scheduleDate;
  final String scheduleTimezone;

  /// Template, credits, team, preview and API fields.
  final String template;
  final String credits;
  final String team;
  final String preview;
  final String api;

  /// Movie commentary media counts (10 images/3 embeds).
  final int commentaryImages;
  final int commentaryEmbeds;

  /// Audio: original/scouted, bitrate/sample rate,
  /// lossless supporter, rating E/T/M/A, downloads,
  /// ownership, Creative Commons and usage.
  final String originalOrScouted;
  final int? bitrateKbps;
  final int? sampleRateKhz;
  final bool losslessSupporter;
  final String audioRating;
  final bool allowDownloads;
  final String ownership;
  final String creativeCommons;
  final String usage;

  /// Art: category (Illustration), finished work not a
  /// sketch, and scouted mark.
  final String category;
  final bool finishedNotSketch;
  final bool scouted;

  /// Blog subject is the title; message is commentary.
  final String blogComments;
  final String blogRating;
  final String mood;

  List<String> get tagList => [
    for (final String raw in tags.split(RegExp(r'[\s,]+')))
      if (raw.trim().isNotEmpty) raw.trim(),
  ];

  List<String> problemsFor({bool mainFileAttached = false}) => [
    if (!ownWork)
      'Newgrounds submissions must be your own work — '
          'confirm it before preparing this post.',
    if (title.trim().isEmpty) 'Newgrounds ${type.label} requires a title.',
    if (type == NewgroundsPostType.game && shortDescription.trim().isEmpty)
      'Newgrounds Game requires a short description.',
    if (type.extensions.isNotEmpty &&
        mainFile.trim().isEmpty &&
        !mainFileAttached)
      'Newgrounds ${type.label} requires a main file '
          '(${type.extensions.join(', ')}).',
    if (validateNewgroundsFile(
          type: type,
          fileName: mainFile,
          fileSizeBytes: fileSizeBytes,
        )
        case final String fileProblem)
      fileProblem,
    if (tagList.length > newgroundsMaxTags)
      'Newgrounds takes at most $newgroundsMaxTags tags '
          '(this has ${tagList.length}).',
    if (scheduleDate.trim().isNotEmpty && scheduleTimezone.trim().isEmpty)
      'Newgrounds scheduled publish needs a timezone '
          'with its date.',
    if (commentary.length > newgroundsCommentaryMax)
      'Newgrounds commentary is at most '
          '$newgroundsCommentaryMax characters '
          '(${commentary.length} written).',
    if (commentaryImages > newgroundsCommentaryMaxImages)
      'Newgrounds commentary takes at most '
          '$newgroundsCommentaryMaxImages images.',
    if (commentaryEmbeds > newgroundsCommentaryMaxEmbeds)
      'Newgrounds commentary takes at most '
          '$newgroundsCommentaryMaxEmbeds embeds.',
    if (type == NewgroundsPostType.audio &&
        bitrateKbps != null &&
        bitrateKbps! > newgroundsAudioMaxKbps)
      'Newgrounds Audio caps at $newgroundsAudioMaxKbps kbps.',
    if (type == NewgroundsPostType.audio &&
        sampleRateKhz != null &&
        sampleRateKhz! > newgroundsAudioMaxKhz)
      'Newgrounds Audio caps at $newgroundsAudioMaxKhz kHz.',
    if (type == NewgroundsPostType.audio &&
        !newgroundsAudioRatings.contains(audioRating))
      'Newgrounds Audio rating is E, T, M or A.',
    if (type == NewgroundsPostType.art && !finishedNotSketch)
      'Newgrounds Art must be finished work, not a sketch.',
    if (type == NewgroundsPostType.blog &&
        commentary.length > newgroundsBlogMessageMax)
      'Newgrounds Blog message is at most '
          '$newgroundsBlogMessageMax characters '
          '(${commentary.length} written).',
    if (type == NewgroundsPostType.blog &&
        !newgroundsBlogCommentModes.contains(blogComments))
      'Newgrounds Blog comments are Realtime, Approved '
          'or None.',
    if (type == NewgroundsPostType.blog &&
        !newgroundsAudioRatings.contains(blogRating))
      'Newgrounds Blog rating is E, T, M or A.',
    'Newgrounds upload is not wired in the app yet — a '
        'sanitized HAR of the ${type.label} submit flow '
        'wires it. The draft keeps these details for '
        'posting manually on Newgrounds; nothing is sent.',
  ];

  List<String> get problems => problemsFor();

  NewgroundsSubmissionDetails copyWith({
    NewgroundsPostType? type,
    String? title,
    String? shortDescription,
    String? mainFile,
    int? fileSizeBytes,
    String? icon,
    String? genre,
    NewgroundsRatingAmount? nudity,
    NewgroundsRatingAmount? violence,
    bool? explicitAudioText,
    bool? adultCommentary,
    String? commentary,
    String? tags,
    bool? ownWork,
    String? advanced,
    bool? allowEmbedding,
    bool? requireLogin,
    bool? allowFullscreen,
    String? awards,
    String? projectVars,
    String? scheduleDate,
    String? scheduleTimezone,
    String? template,
    String? credits,
    String? team,
    String? preview,
    String? api,
    int? commentaryImages,
    int? commentaryEmbeds,
    String? originalOrScouted,
    int? bitrateKbps,
    int? sampleRateKhz,
    bool? losslessSupporter,
    String? audioRating,
    bool? allowDownloads,
    String? ownership,
    String? creativeCommons,
    String? usage,
    String? category,
    bool? finishedNotSketch,
    bool? scouted,
    String? blogComments,
    String? blogRating,
    String? mood,
  }) => NewgroundsSubmissionDetails(
    type: type ?? this.type,
    title: title ?? this.title,
    shortDescription: shortDescription ?? this.shortDescription,
    mainFile: mainFile ?? this.mainFile,
    fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
    icon: icon ?? this.icon,
    genre: genre ?? this.genre,
    nudity: nudity ?? this.nudity,
    violence: violence ?? this.violence,
    explicitAudioText: explicitAudioText ?? this.explicitAudioText,
    adultCommentary: adultCommentary ?? this.adultCommentary,
    commentary: commentary ?? this.commentary,
    tags: tags ?? this.tags,
    ownWork: ownWork ?? this.ownWork,
    advanced: advanced ?? this.advanced,
    allowEmbedding: allowEmbedding ?? this.allowEmbedding,
    requireLogin: requireLogin ?? this.requireLogin,
    allowFullscreen: allowFullscreen ?? this.allowFullscreen,
    awards: awards ?? this.awards,
    projectVars: projectVars ?? this.projectVars,
    scheduleDate: scheduleDate ?? this.scheduleDate,
    scheduleTimezone: scheduleTimezone ?? this.scheduleTimezone,
    template: template ?? this.template,
    credits: credits ?? this.credits,
    team: team ?? this.team,
    preview: preview ?? this.preview,
    api: api ?? this.api,
    commentaryImages: commentaryImages ?? this.commentaryImages,
    commentaryEmbeds: commentaryEmbeds ?? this.commentaryEmbeds,
    originalOrScouted: originalOrScouted ?? this.originalOrScouted,
    bitrateKbps: bitrateKbps ?? this.bitrateKbps,
    sampleRateKhz: sampleRateKhz ?? this.sampleRateKhz,
    losslessSupporter: losslessSupporter ?? this.losslessSupporter,
    audioRating: audioRating ?? this.audioRating,
    allowDownloads: allowDownloads ?? this.allowDownloads,
    ownership: ownership ?? this.ownership,
    creativeCommons: creativeCommons ?? this.creativeCommons,
    usage: usage ?? this.usage,
    category: category ?? this.category,
    finishedNotSketch: finishedNotSketch ?? this.finishedNotSketch,
    scouted: scouted ?? this.scouted,
    blogComments: blogComments ?? this.blogComments,
    blogRating: blogRating ?? this.blogRating,
    mood: mood ?? this.mood,
  );

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'title': title,
    'short_description': shortDescription,
    'main_file': mainFile,
    'file_size_bytes': fileSizeBytes,
    'icon': icon,
    'genre': genre,
    'nudity': nudity.name,
    'violence': violence.name,
    'explicit_audio_text': explicitAudioText,
    'adult_commentary': adultCommentary,
    'commentary': commentary,
    'tags': tags,
    'own_work': ownWork,
    'advanced': advanced,
    'allow_embedding': allowEmbedding,
    'require_login': requireLogin,
    'allow_fullscreen': allowFullscreen,
    'awards': awards,
    'project_vars': projectVars,
    'schedule_date': scheduleDate,
    'schedule_timezone': scheduleTimezone,
    'template': template,
    'credits': credits,
    'team': team,
    'preview': preview,
    'api': api,
    'commentary_images': commentaryImages,
    'commentary_embeds': commentaryEmbeds,
    'original_or_scouted': originalOrScouted,
    'bitrate_kbps': bitrateKbps,
    'sample_rate_khz': sampleRateKhz,
    'lossless_supporter': losslessSupporter,
    'audio_rating': audioRating,
    'allow_downloads': allowDownloads,
    'ownership': ownership,
    'creative_commons': creativeCommons,
    'usage': usage,
    'category': category,
    'finished_not_sketch': finishedNotSketch,
    'scouted': scouted,
    'blog_comments': blogComments,
    'blog_rating': blogRating,
    'mood': mood,
  };

  factory NewgroundsSubmissionDetails.fromJson(Map<String, dynamic> json) =>
      NewgroundsSubmissionDetails(
        type: NewgroundsPostType.fromName(json['type'] as String?),
        title: json['title'] as String? ?? '',
        shortDescription: json['short_description'] as String? ?? '',
        mainFile: json['main_file'] as String? ?? '',
        fileSizeBytes: json['file_size_bytes'] as int?,
        icon: json['icon'] as String? ?? '',
        genre: json['genre'] as String? ?? '',
        nudity: NewgroundsRatingAmount.fromName(json['nudity'] as String?),
        violence: NewgroundsRatingAmount.fromName(json['violence'] as String?),
        explicitAudioText: json['explicit_audio_text'] as bool? ?? false,
        adultCommentary: json['adult_commentary'] as bool? ?? false,
        commentary: json['commentary'] as String? ?? '',
        tags: json['tags'] as String? ?? '',
        ownWork: json['own_work'] as bool? ?? false,
        advanced: json['advanced'] as String? ?? '',
        allowEmbedding: json['allow_embedding'] as bool? ?? false,
        requireLogin: json['require_login'] as bool? ?? false,
        allowFullscreen: json['allow_fullscreen'] as bool? ?? true,
        awards: json['awards'] as String? ?? '',
        projectVars: json['project_vars'] as String? ?? '',
        scheduleDate: json['schedule_date'] as String? ?? '',
        scheduleTimezone: json['schedule_timezone'] as String? ?? '',
        template: json['template'] as String? ?? '',
        credits: json['credits'] as String? ?? '',
        team: json['team'] as String? ?? '',
        preview: json['preview'] as String? ?? '',
        api: json['api'] as String? ?? '',
        commentaryImages: json['commentary_images'] as int? ?? 0,
        commentaryEmbeds: json['commentary_embeds'] as int? ?? 0,
        originalOrScouted: json['original_or_scouted'] as String? ?? '',
        bitrateKbps: json['bitrate_kbps'] as int?,
        sampleRateKhz: json['sample_rate_khz'] as int?,
        losslessSupporter: json['lossless_supporter'] as bool? ?? false,
        audioRating: json['audio_rating'] as String? ?? 'E',
        allowDownloads: json['allow_downloads'] as bool? ?? true,
        ownership: json['ownership'] as String? ?? '',
        creativeCommons: json['creative_commons'] as String? ?? '',
        usage: json['usage'] as String? ?? '',
        category: json['category'] as String? ?? newgroundsArtCategory,
        finishedNotSketch: json['finished_not_sketch'] as bool? ?? false,
        scouted: json['scouted'] as bool? ?? false,
        blogComments: json['blog_comments'] as String? ?? 'Realtime',
        blogRating: json['blog_rating'] as String? ?? 'E',
        mood: json['mood'] as String? ?? '',
      );

  String toJsonString() => jsonEncode(toJson());

  static NewgroundsSubmissionDetails? fromJsonString(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final Object? decoded = jsonDecode(raw);
      if (decoded is Map) {
        return NewgroundsSubmissionDetails.fromJson(
          decoded.cast<String, dynamic>(),
        );
      }
    } on FormatException {
      return null;
    }
    return null;
  }
}
