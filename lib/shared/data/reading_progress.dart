import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §1085 (Okami 2026-12-26, propuesta B): marca de
/// progreso de lectura manga/cómic. Local primero, para
/// todas las fuentes (también guest/guest-only); nunca se
/// finge sincronización con la cuenta. Solo se registra en
/// modo lectura vertical/lateral — en grid no se crea ni
/// se mueve la marca.
const String readingProgressPrefsKey = 'readingProgress1085.v1';
const int readingProgressCap = 200;

class ReadingProgressEntry {
  const ReadingProgressEntry({
    required this.key,
    required this.host,
    required this.title,
    this.cover,
    this.poolId,
    this.poolTag,
    required this.pageId,
    required this.pageIndex,
    required this.furthestIndex,
    required this.total,
    this.fraction = 0,
    this.finished = false,
    this.nsfw = false,
    required this.updatedAt,
  });

  final String key;
  final String host;
  final String title;
  final String? cover;
  final int? poolId;
  final String? poolTag;

  /// Id de la página (no solo el número): si la fuente
  /// agrega/quita páginas, el regreso cae en la misma.
  final int pageId;

  /// Última posición (la del regreso).
  final int pageIndex;

  /// Punto más lejos (la barra de la tarjeta); releer no
  /// lo retrocede ni "destermina".
  final int furthestIndex;
  final int total;

  /// Fracción de scroll vertical 0..1 para regreso exacto.
  final double fraction;
  final bool finished;
  final bool nsfw;
  final DateTime updatedAt;

  double get percent =>
      total <= 0 ? 0 : ((furthestIndex + 1) / total).clamp(0.0, 1.0);

  String get label =>
      'pág. ${pageIndex + 1}/$total · ${(percent * 100).round()} %';

  ReadingProgressEntry copyWith({
    int? pageId,
    int? pageIndex,
    int? furthestIndex,
    int? total,
    double? fraction,
    bool? finished,
    String? title,
    String? cover,
    DateTime? updatedAt,
  }) => ReadingProgressEntry(
    key: key,
    host: host,
    title: title ?? this.title,
    cover: cover ?? this.cover,
    poolId: poolId,
    poolTag: poolTag,
    pageId: pageId ?? this.pageId,
    pageIndex: pageIndex ?? this.pageIndex,
    furthestIndex: furthestIndex ?? this.furthestIndex,
    total: total ?? this.total,
    fraction: fraction ?? this.fraction,
    finished: finished ?? this.finished,
    nsfw: nsfw,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, Object?> toJson() => {
    'key': key,
    'host': host,
    'title': title,
    'cover': cover,
    'poolId': poolId,
    'poolTag': poolTag,
    'pageId': pageId,
    'pageIndex': pageIndex,
    'furthestIndex': furthestIndex,
    'total': total,
    'fraction': fraction,
    'finished': finished,
    'nsfw': nsfw,
    'updatedAt': updatedAt.toIso8601String(),
  };

  static ReadingProgressEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final Map<dynamic, dynamic> json = raw;
    final String? key = json['key'] as String?;
    final int? total = (json['total'] as num?)?.toInt();
    if (key == null || key.isEmpty || total == null || total <= 0) {
      return null;
    }
    return ReadingProgressEntry(
      key: key,
      host: json['host'] as String? ?? '',
      title: json['title'] as String? ?? '',
      cover: json['cover'] as String?,
      poolId: (json['poolId'] as num?)?.toInt(),
      poolTag: json['poolTag'] as String?,
      pageId: (json['pageId'] as num?)?.toInt() ?? 0,
      pageIndex: (json['pageIndex'] as num?)?.toInt() ?? 0,
      furthestIndex: (json['furthestIndex'] as num?)?.toInt() ?? 0,
      total: total,
      fraction: (json['fraction'] as num?)?.toDouble() ?? 0,
      finished: json['finished'] as bool? ?? false,
      nsfw: json['nsfw'] as bool? ?? false,
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// Identidad de la obra que se está leyendo, puesta por la
/// superficie (pool, pool sintético) para el lector
/// compartido. [autoResume] = viene de History/Continuar:
/// regreso directo; si no, aviso con botón.
class ReadingProgressScope extends InheritedWidget {
  const ReadingProgressScope({
    super.key,
    required this.progressKey,
    required this.host,
    required this.title,
    this.cover,
    this.poolId,
    this.poolTag,
    this.autoResume = false,
    required super.child,
  });

  final String progressKey;
  final String host;
  final String title;
  final String? cover;
  final int? poolId;
  final String? poolTag;
  final bool autoResume;

  static ReadingProgressScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReadingProgressScope>();

  @override
  bool updateShouldNotify(ReadingProgressScope oldWidget) =>
      progressKey != oldWidget.progressKey ||
      autoResume != oldWidget.autoResume;
}

class ReadingProgressStore {
  static List<ReadingProgressEntry>? _cache;

  static Future<List<ReadingProgressEntry>> load() async {
    if (_cache != null) return _cache!;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(readingProgressPrefsKey);
      final Object? decoded = raw == null ? null : jsonDecode(raw);
      _cache = [
        if (decoded is List)
          for (final Object? item in decoded)
            ?ReadingProgressEntry.fromJson(item),
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    } on Object {
      _cache = [];
    }
    return _cache!;
  }

  static Future<ReadingProgressEntry?> get(String key) async {
    for (final ReadingProgressEntry entry in await load()) {
      if (entry.key == key) return entry;
    }
    return null;
  }

  static Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        readingProgressPrefsKey,
        jsonEncode([for (final e in _cache ?? const []) e.toJson()]),
      );
    } on Object {
      // Best-effort local; la marca en memoria sigue.
    }
  }

  /// Registra avance. [prohibited] = bloqueo duro de
  /// menores: nunca se registra ni se muestra, sin
  /// desbloqueo. Devuelve la entrada guardada o null.
  static Future<ReadingProgressEntry?> record({
    required String key,
    required String host,
    required String title,
    String? cover,
    int? poolId,
    String? poolTag,
    required int pageId,
    required int pageIndex,
    required int total,
    double fraction = 0,
    bool nsfw = false,
    bool prohibited = false,
    DateTime? now,
  }) async {
    if (prohibited || total <= 0 || pageIndex < 0) return null;
    final int index = pageIndex.clamp(0, total - 1);
    final List<ReadingProgressEntry> entries = await load();
    final ReadingProgressEntry? old = await get(key);
    final bool finished =
        (old?.finished ?? false) || index >= total - 1 || fraction >= 0.995;
    final ReadingProgressEntry entry = ReadingProgressEntry(
      key: key,
      host: host,
      title: title.isEmpty ? (old?.title ?? '') : title,
      cover: cover ?? old?.cover,
      poolId: poolId ?? old?.poolId,
      poolTag: poolTag ?? old?.poolTag,
      pageId: pageId,
      pageIndex: index,
      furthestIndex: [
        old?.furthestIndex ?? 0,
        index,
      ].reduce((a, b) => a > b ? a : b),
      total: total,
      fraction: fraction.clamp(0.0, 1.0),
      finished: finished,
      nsfw: nsfw || (old?.nsfw ?? false),
      updatedAt: now ?? DateTime.now(),
    );
    _cache = [
      entry,
      for (final ReadingProgressEntry e in entries)
        if (e.key != key) e,
    ].take(readingProgressCap).toList();
    await _save();
    return entry;
  }

  static Future<void> markFinished(String key) async {
    final ReadingProgressEntry? old = await get(key);
    if (old == null) return;
    _cache = [
      old.copyWith(
        finished: true,
        furthestIndex: old.total - 1,
        updatedAt: DateTime.now(),
      ),
      for (final ReadingProgressEntry e in await load())
        if (e.key != key) e,
    ];
    await _save();
  }

  static Future<void> remove(String key) async {
    _cache = [
      for (final ReadingProgressEntry e in await load())
        if (e.key != key) e,
    ];
    await _save();
  }

  static Future<void> clear() async {
    _cache = [];
    await _save();
  }

  /// Solo para tests.
  static void resetCacheForTest() => _cache = null;
}

/// Índice de regreso: por id de página si sigue existiendo;
/// si no, el número guardado acotado (la más cercana).
int readingResumeIndex(ReadingProgressEntry entry, List<int> pageIds) {
  final int byId = pageIds.indexOf(entry.pageId);
  if (byId >= 0) return byId;
  if (pageIds.isEmpty) return 0;
  return entry.pageIndex.clamp(0, pageIds.length - 1);
}

/// Barra fina + pastilla `pág. X/Y · Z %` del lector
/// (vertical/lateral, nunca grid), tono de acento.
class ReadingProgressOverlay extends StatelessWidget {
  const ReadingProgressOverlay({
    super.key,
    required this.index,
    required this.total,
    this.finished = false,
  });

  final int index;
  final int total;
  final bool finished;

  @override
  Widget build(BuildContext context) {
    if (total <= 0) return const SizedBox.shrink();
    final double value = ((index + 1) / total).clamp(0.0, 1.0);
    final Color accent = Theme.of(context).colorScheme.primary;
    return IgnorePointer(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 12, bottom: 6),
              child: Chip(
                visualDensity: VisualDensity.compact,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surface.withValues(alpha: 0.75),
                label: Text(
                  finished && index >= total - 1
                      ? 'Terminado ✓'
                      : 'pág. ${index + 1}/$total · '
                            '${(value * 100).round()} %',
                ),
              ),
            ),
          ),
          LinearProgressIndicator(
            value: value,
            minHeight: 3,
            color: accent,
            backgroundColor: accent.withValues(alpha: 0.25),
          ),
        ],
      ),
    );
  }
}
