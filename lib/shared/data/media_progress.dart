import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §1398 (Okami 2027-01-01): lo mismo que pools (§1396/
/// §1397) para videos y música — barra de progreso,
/// guardado local y reabrir donde iba, barra abajo de la
/// portada en los ya empezados. Solo reproductor nativo
/// (video/audio comparten VideoPlayer): embeds web y
/// lives no exponen posición/seek fiables, no se finge.
/// Local primero, nunca sincronización inventada.
const String mediaProgressPrefsKey = 'mediaProgress1398.v1';
const int mediaProgressCap = 300;

/// Empezado de verdad: unos segundos de preview no crean
/// marca ni barra en la portada.
const Duration mediaProgressStartedAfter = Duration(seconds: 10);

/// Terminado: al final o a un suspiro; reabrir empieza
/// de cero (no resume al último segundo).
bool mediaProgressFinished(Duration position, Duration duration) =>
    duration > Duration.zero &&
    (position >= duration - const Duration(seconds: 5) ||
        position.inMilliseconds >= duration.inMilliseconds * 0.95);

class MediaProgressEntry {
  const MediaProgressEntry({
    required this.key,
    required this.host,
    required this.kind,
    required this.position,
    required this.furthest,
    required this.duration,
    this.finished = false,
    required this.updatedAt,
  });

  final String key;
  final String host;

  /// 'video' | 'audio' (música).
  final String kind;

  /// Última posición (la del regreso).
  final Duration position;

  /// Punto más lejos (la barra de la portada).
  final Duration furthest;
  final Duration duration;
  final bool finished;
  final DateTime updatedAt;

  double get percent => duration <= Duration.zero
      ? 0
      : (furthest.inMilliseconds / duration.inMilliseconds).clamp(0.0, 1.0);

  /// Regreso solo si empezado y no terminado.
  bool get resumable =>
      !finished && position > mediaProgressStartedAfter && duration > position;

  Map<String, Object?> toJson() => {
    'key': key,
    'host': host,
    'kind': kind,
    'positionMs': position.inMilliseconds,
    'furthestMs': furthest.inMilliseconds,
    'durationMs': duration.inMilliseconds,
    'finished': finished,
    'updatedAt': updatedAt.toIso8601String(),
  };

  static MediaProgressEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final String? key = raw['key'] as String?;
    final int? durationMs = (raw['durationMs'] as num?)?.toInt();
    if (key == null || key.isEmpty || durationMs == null || durationMs <= 0) {
      return null;
    }
    return MediaProgressEntry(
      key: key,
      host: raw['host'] as String? ?? '',
      kind: raw['kind'] as String? ?? 'video',
      position: Duration(
        milliseconds: (raw['positionMs'] as num?)?.toInt() ?? 0,
      ),
      furthest: Duration(
        milliseconds: (raw['furthestMs'] as num?)?.toInt() ?? 0,
      ),
      duration: Duration(milliseconds: durationMs),
      finished: raw['finished'] as bool? ?? false,
      updatedAt:
          DateTime.tryParse(raw['updatedAt'] as String? ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

String mediaProgressKey(String host, int postId) => '$host|post:$postId';

/// Fracción para la barra de portada, o null si no
/// empezado. Terminado = barra llena (como pool §1397).
double? mediaCoverProgress(MediaProgressEntry? entry) {
  if (entry == null) return null;
  if (entry.furthest <= mediaProgressStartedAfter && !entry.finished) {
    return null;
  }
  return entry.finished ? 1.0 : entry.percent;
}

class MediaProgressStore {
  static List<MediaProgressEntry>? _cache;
  static final ValueNotifier<int> version = ValueNotifier(0);

  static Future<List<MediaProgressEntry>> load() async {
    if (_cache != null) return _cache!;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(mediaProgressPrefsKey);
      final Object? decoded = raw == null ? null : jsonDecode(raw);
      _cache = [
        if (decoded is List)
          for (final Object? item in decoded)
            ?MediaProgressEntry.fromJson(item),
      ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    } on Object {
      _cache = [];
    }
    return _cache!;
  }

  static Future<MediaProgressEntry?> get(String key) async {
    for (final MediaProgressEntry e in await load()) {
      if (e.key == key) return e;
    }
    return null;
  }

  static Future<void> _save() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        mediaProgressPrefsKey,
        jsonEncode([for (final e in _cache ?? const []) e.toJson()]),
      );
    } on Object {
      // Best-effort local.
    }
  }

  /// [prohibited] = bloqueo duro de menores: nunca se
  /// registra ni se muestra, sin desbloqueo.
  static Future<MediaProgressEntry?> record({
    required String key,
    required String host,
    required String kind,
    required Duration position,
    required Duration duration,
    bool prohibited = false,
    DateTime? now,
  }) async {
    if (prohibited || duration <= Duration.zero || position < Duration.zero) {
      return null;
    }
    final MediaProgressEntry? old = await get(key);
    if (old == null && position <= mediaProgressStartedAfter) return null;
    final Duration clamped = position > duration ? duration : position;
    final MediaProgressEntry entry = MediaProgressEntry(
      key: key,
      host: host,
      kind: kind,
      position: clamped,
      furthest: old != null && old.furthest > clamped ? old.furthest : clamped,
      duration: duration,
      finished: mediaProgressFinished(clamped, duration),
      updatedAt: now ?? DateTime.now(),
    );
    _cache = [
      entry,
      for (final MediaProgressEntry e in await load())
        if (e.key != key) e,
    ].take(mediaProgressCap).toList();
    await _save();
    version.value++;
    return entry;
  }

  static void resetCacheForTest() => _cache = null;
}

/// §1398: la misma barra fina abajo de la portada del
/// tile de video/música ya empezado.
class MediaProgressCoverBar extends StatelessWidget {
  const MediaProgressCoverBar({super.key, required this.progressKey});

  final String progressKey;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: MediaProgressStore.version,
      builder: (context, _, _) => FutureBuilder<MediaProgressEntry?>(
        future: MediaProgressStore.get(progressKey),
        builder: (context, snapshot) {
          final double? value = mediaCoverProgress(snapshot.data);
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
