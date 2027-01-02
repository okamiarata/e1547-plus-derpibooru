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

  double get percent => percentFor(total);

  /// §1397: porcentaje contra el total ACTUAL del pool:
  /// si se agregaron páginas, la barra baja sola; si se
  /// quitaron, se acota a 1.
  double percentFor(int currentTotal) => currentTotal <= 0
      ? 0
      : ((furthestIndex + 1) / currentTotal).clamp(0.0, 1.0);

  /// §1397: terminado contra el total actual — páginas
  /// nuevas tras el punto más lejos desterminan.
  bool finishedFor(int currentTotal) =>
      currentTotal > 0 && furthestIndex >= currentTotal - 1;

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
// ignore: must_be_immutable
class ReadingProgressScope extends InheritedWidget {
  ReadingProgressScope({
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

  /// §1396: página visible del lector vertical (pastilla)
  /// y llaves por página para regreso exacto con
  /// ensureVisible; posición para el salto por fracción.
  final ValueNotifier<int?> visibleIndex = ValueNotifier(null);
  final Map<int, GlobalKey> pageKeys = {};
  ScrollPosition? scrollPosition;

  static ReadingProgressScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReadingProgressScope>();

  @override
  bool updateShouldNotify(ReadingProgressScope oldWidget) =>
      progressKey != oldWidget.progressKey ||
      autoResume != oldWidget.autoResume;
}

/// §1461 (Okami 2027-01-02 10:29 CST): en Manga los
/// botones superiores no son tipos de archivo; son All /
/// Continue Reading / Readed sobre los pools ya empezados
/// o leídos al 100 % en este dispositivo.
enum MangaReadingFilter { all, continueReading, readed }

class MangaReadingFilterController extends ValueNotifier<MangaReadingFilter> {
  MangaReadingFilterController() : super(MangaReadingFilter.all);
}

/// Pools de [host] según progreso: Continue = empezado y
/// no terminado contra el total guardado (páginas nuevas
/// desterminan, §1397); Readed = 100 %. All no filtra
/// aquí (la lista normal de la fuente manda).
List<ReadingProgressEntry> mangaReadingEntries(
  List<ReadingProgressEntry> entries,
  MangaReadingFilter filter, {
  required String host,
  bool hideNsfw = false,
}) => [
  for (final ReadingProgressEntry e in entries)
    if (e.host == host &&
        (!hideNsfw || !e.nsfw) &&
        switch (filter) {
          MangaReadingFilter.all => true,
          MangaReadingFilter.continueReading => !e.finishedFor(e.total),
          MangaReadingFilter.readed => e.finishedFor(e.total),
        })
      e,
];

class ReadingProgressStore {
  static List<ReadingProgressEntry>? _cache;

  /// §1397: las portadas de Pools escuchan esto para
  /// pintar/actualizar su barra al volver de leer.
  static final ValueNotifier<int> version = ValueNotifier(0);

  static void _bump() => version.value++;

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
    // §1397: releer no destermina (§1085), pero páginas
    // nuevas más allá del punto más lejos sí: hay lectura
    // pendiente otra vez.
    final bool grewBeyond =
        old != null && total > old.total && total - 1 > old.furthestIndex;
    final bool finished =
        (!grewBeyond && (old?.finished ?? false)) ||
        index >= total - 1 ||
        fraction >= 0.995;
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
    _bump();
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
    _bump();
  }

  static Future<void> remove(String key) async {
    _cache = [
      for (final ReadingProgressEntry e in await load())
        if (e.key != key) e,
    ];
    await _save();
    _bump();
  }

  static Future<void> clear() async {
    _cache = [];
    await _save();
    _bump();
  }

  /// §1397: el pool creció/encogió desde la marca (la
  /// portada conoce el conteo actual): actualiza total y
  /// terminado sin mover página ni reordenar Continuar.
  static Future<void> refreshTotal(String key, int currentTotal) async {
    if (currentTotal <= 0) return;
    final ReadingProgressEntry? old = await get(key);
    if (old == null || old.total == currentTotal) return;
    _cache = [
      for (final ReadingProgressEntry e in await load())
        if (e.key == key)
          e.copyWith(total: currentTotal, finished: e.finishedFor(currentTotal))
        else
          e,
    ];
    await _save();
    _bump();
  }

  /// Solo para tests.
  static void resetCacheForTest() => _cache = null;
}

/// §1396 (Okami 2027-01-01): al reabrir un pool en modo
/// lectura se regresa directo a la página guardada, sin
/// banner intermedio; terminado conserva aviso Releer.
/// En grid nunca (la marca es de lectura, §1085).
bool readingAutoResume(ReadingProgressEntry? entry) =>
    entry != null && !entry.finished && entry.pageIndex > 0;

/// La página guardada aún no cargó (paginación): pedir la
/// siguiente página hasta alcanzarla, no saltar a medias.
bool readingResumeNeedsFetch(
  ReadingProgressEntry? entry,
  int loaded,
  bool hasNextPage,
) => readingAutoResume(entry) && entry!.pageIndex >= loaded && hasNextPage;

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
    this.fraction,
  });

  final int index;
  final int total;
  final bool finished;

  /// §1396: fracción real de scroll vertical para la barra
  /// (la pastilla sigue nombrando página/total).
  final double? fraction;

  @override
  Widget build(BuildContext context) {
    if (total <= 0) return const SizedBox.shrink();
    final double value = (fraction ?? (index + 1) / total).clamp(0.0, 1.0);
    final double pageValue = ((index + 1) / total).clamp(0.0, 1.0);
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
                            '${(pageValue * 100).round()} %',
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

/// §1397 (Okami 2027-01-01): fracción para la barra de la
/// portada en Pools, o null si aún no se empieza (sin
/// marca, o solo se abrió la primera página). Denominador
/// = total actual: páginas nuevas bajan la barra.
double? readingCoverProgress(ReadingProgressEntry? entry, int currentTotal) {
  if (entry == null || currentTotal <= 0) return null;
  if (entry.furthestIndex <= 0 && !entry.finishedFor(currentTotal)) {
    return null;
  }
  return entry.percentFor(currentTotal);
}

/// §1397: la misma barra del lector (§1396) abajo de la
/// portada del pool, solo en pools ya empezados. Al ver
/// un conteo distinto al guardado refresca la marca
/// (total/terminado) sin mover la página.
class ReadingProgressCoverBar extends StatelessWidget {
  const ReadingProgressCoverBar({
    super.key,
    required this.progressKey,
    required this.currentTotal,
  });

  final String progressKey;
  final int currentTotal;

  @override
  Widget build(BuildContext context) {
    if (currentTotal <= 0) return const SizedBox.shrink();
    return ValueListenableBuilder<int>(
      valueListenable: ReadingProgressStore.version,
      builder: (context, _, _) => FutureBuilder<ReadingProgressEntry?>(
        future: ReadingProgressStore.get(progressKey),
        builder: (context, snapshot) {
          final ReadingProgressEntry? entry = snapshot.data;
          final double? value = readingCoverProgress(entry, currentTotal);
          if (entry != null && entry.total != currentTotal) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) =>
                  ReadingProgressStore.refreshTotal(progressKey, currentTotal),
            );
          }
          if (value == null) return const SizedBox.shrink();
          final Color accent = Theme.of(context).colorScheme.primary;
          return IgnorePointer(
            child: LinearProgressIndicator(
              value: value,
              minHeight: 4,
              color: accent,
              backgroundColor: accent.withValues(alpha: 0.25),
            ),
          );
        },
      ),
    );
  }
}
