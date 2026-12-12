import 'dart:collection';

import 'package:collection/collection.dart';
import 'package:e1547/tag/tag.dart';
import 'package:petitparser/petitparser.dart';

/// Splits a tag query / denylist line into tokens on
/// whitespace, keeping parenthesized values together: an
/// F-List kink tag `custom_fetish:(Underage, Characters)`
/// is ONE tag, comma and space inside the parentheses
/// included (Okami 2026-12-12: the tag About split it into
/// `custom fetish:(Underage` + `Characters)`). Quoted
/// stretches stay together too; an unbalanced parenthesis
/// keeps the rest of the line in the last token.
List<String> splitTagTokens(String input) {
  final List<String> tokens = [];
  final StringBuffer current = StringBuffer();
  int depth = 0;
  bool quoted = false;
  void flush() {
    final String token = current.toString().trim();
    if (token.isNotEmpty) tokens.add(token);
    current.clear();
  }

  for (int i = 0; i < input.length; i++) {
    final String char = input[i];
    if (char == '"') quoted = !quoted;
    if (!quoted) {
      if (char == '(') depth++;
      if (char == ')' && depth > 0) depth--;
      if (depth == 0 && (char == ' ' || char == '\t')) {
        flush();
        continue;
      }
    }
    current.write(char);
  }
  flush();
  return tokens;
}

class TagMap extends MapBase<String, String> {
  factory TagMap([String? tags]) => TagMap._(_parser.parse(tags ?? '').value);

  factory TagMap.from([Map<String, Object?>? other]) =>
      TagMap.fromIterable(other?.entries ?? []);

  factory TagMap.fromIterable(Iterable<MapEntry<String, Object?>> other) =>
      TagMap(
        other
            .map((entry) {
              final buffer = StringBuffer();
              buffer.write(entry.key);
              final value = entry.value?.toString();
              if (value != null && value.isNotEmpty) {
                buffer.write(':$value');
              }
              return buffer.toString();
            })
            .join(' '),
      );

  TagMap._([List<TagNode>? entries]) : _entries = entries ?? [];

  static final Parser<List<TagNode>> _parser = TagMapParserDefinition().build();

  final List<TagNode> _entries;

  List<String> get tags => _entries.map((tag) => tag.toString()).toList();

  @override
  String? operator [](Object? key) =>
      _entries.firstWhereOrNull((tag) => tag.name == key)?.value;

  @override
  void operator []=(String key, String? value) {
    final index = _entries.indexWhere((tag) => tag.name == key);
    if (index >= 0) {
      if (value == null || value.isEmpty) {
        _entries.removeAt(index);
      } else {
        _entries[index] = TagValue(key, value);
      }
    } else {
      _entries.add(TagValue(key, value));
    }
  }

  void add(String key, [String? value]) => this[key] = value;

  @override
  String? remove(Object? key) {
    for (final tag in _entries) {
      if (tag.name == key) {
        _entries.remove(tag);
        return tag.value;
      }
    }
    return null;
  }

  @override
  void clear() => _entries.clear();

  @override
  Iterable<MapEntry<String, String>> get entries =>
      _entries.map((tag) => MapEntry(tag.name, tag.value));

  @override
  Iterable<String> get keys => _entries.map((tag) => tag.name);

  @override
  Iterable<String> get values => _entries.map((tag) => tag.value);

  @override
  String toString() => _entries.map((tag) => tag.toString()).join(' ');
}
