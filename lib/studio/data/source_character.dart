import 'dart:io';

import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:flutter/foundation.dart';

/// Where a source character comes from: the two tag sources the
/// works editor searches — Derpibooru (Philomena) and e621.
/// Both map their character tags to e621 category 4 (Philomena
/// `oc` / `character` categories map to 4, see
/// [philomenaCategoryId]).
enum SourceCharacterHost {
  derpibooru('derpibooru', 'Derpibooru', 'https://derpibooru.org'),
  e621('e621', 'e621', 'https://e621.net');

  const SourceCharacterHost(this.key, this.label, this.baseUrl);

  /// The key stored on the work (`character_source` column).
  final String key;

  final String label;

  final String baseUrl;

  static SourceCharacterHost? fromKey(String? key) =>
      SourceCharacterHost.values.firstWhereOrNull((host) => host.key == key);
}

/// A character from one of the app's sources, stored on a work as
/// a lightweight reference: the canonical tag name + the source it
/// was picked from — NOT a full gallery character (no gallery row,
/// no images, no tags of its own). The work holds it as two
/// columns (the character tag + the character source); this is
/// the in-memory shape.
@immutable
class SourceCharacterRef {
  const SourceCharacterRef({required this.tag, required this.host});

  factory SourceCharacterRef.fromJson(Map<String, dynamic> json) =>
      SourceCharacterRef(
        tag: json['tag'] as String? ?? '',
        host:
            SourceCharacterHost.fromKey(json['source'] as String?) ??
            SourceCharacterHost.derpibooru,
      );

  final String tag;

  final SourceCharacterHost host;

  Map<String, dynamic> toJson() => {'tag': tag, 'source': host.key};

  @override
  bool operator ==(Object other) =>
      other is SourceCharacterRef && other.tag == tag && other.host == host;

  @override
  int get hashCode => Object.hash(tag, host);
}

class SourceCharacterSearchException implements Exception {
  const SourceCharacterSearchException(this.message);

  final String message;

  @override
  String toString() => message;
}

const String _browserUserAgent =
    'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

/// Searches one source's character tags for [query] — the
/// canonical character/tag the user picks for a work.
///
/// Derpibooru: `GET /api/v1/json/search/tags?q=...`, keeping only
/// the `oc` / `character` categories (both map to e621 category 4).
/// e621: `GET /tags.json?search[name_matches]=...*&search[category]=4`,
/// so the server already returns characters only, ordered by
/// post count. Both are public, read-only endpoints — no login,
/// plain browser-like Dio, same pattern as the character tag sync.
///
/// Returns an empty list for a query under 3 characters (same
/// floor as the app's tag autocomplete) and throws
/// [SourceCharacterSearchException] when the source cannot be
/// reached, so the picker can show the error instead of an empty
/// list that looks like "no such character".
Future<List<Tag>> searchSourceCharacters({
  required String query,
  required SourceCharacterHost host,
  Dio? dio,
}) async {
  final String name = query.trim();
  if (name.length < 3) return [];
  final Dio client =
      dio ??
      Dio(
        BaseOptions(
          baseUrl: host.baseUrl,
          headers: {HttpHeaders.userAgentHeader: _browserUserAgent},
          connectTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );
  try {
    switch (host) {
      case SourceCharacterHost.derpibooru:
        final Response response = await client.get(
          '/api/v1/json/search/tags',
          queryParameters: {'q': name, 'per_page': 10},
        );
        final List<dynamic> tags =
            (response.data as Map<String, dynamic>)['tags'] as List? ?? [];
        return tags
            .map<Tag>(PhilomenaTag.fromJson)
            .where((tag) => tag.category == 4)
            .toList();
      case SourceCharacterHost.e621:
        final Response raw = await client.get(
          '/tags.json',
          queryParameters: {
            'search[name_matches]': '$name*',
            'search[category]': 4,
            'search[order]': 'count',
            'limit': 10,
          },
        );
        final Response response = unwrapRailsArray(raw);
        final List<dynamic> tags = response.data as List? ?? [];
        return tags.map<Tag>(E621Tag.fromJson).toList();
    }
  } on DioException catch (e) {
    throw SourceCharacterSearchException(
      'Could not search ${host.label}: ${e.message ?? e.error ?? e.type}',
    );
  }
}
