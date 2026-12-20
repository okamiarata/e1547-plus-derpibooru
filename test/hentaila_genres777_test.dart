import 'dart:convert';

import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:flutter_test/flutter_test.dart';

/// §777 (Okami 2026-12-20 00:53 CST): HentaiLa
/// Categories skipped genres the site shows (Ecchi,
/// Enfermeras, Futanari, Gore, Incesto, Juegos
/// Sexuales, Suspenso, Milfs, Maids, Netorare,
/// Ninfomania, Ninjas, Orgias…). The full list rides
/// catalogue __data.json; minor-implying genres stay
/// hard-blocked.
void main() {
  test('§777 full genre list from catalogue data, minors blocked', () {
    // Devalue flat shape from HAR hentaila-alphabetical.
    final List<Object?> flat = [null];
    void genre(String name, String slug) {
      final int nameIndex = flat.length;
      flat.add(name);
      final int slugIndex = flat.length;
      flat.add(slug);
      flat.add({'name': nameIndex, 'type': 0, 'slug': slugIndex});
    }

    for (final (String, String) g in const [
      ('Ecchi', 'ecchi'),
      ('Enfermeras', 'enfermeras'),
      ('Escolares', 'escolares'),
      ('Futanari', 'futanari'),
      ('Gore', 'gore'),
      ('Incesto', 'incesto'),
      ('Juegos Sexuales', 'juegos-sexuales'),
      ('Suspenso', 'suspenso'),
      ('Milfs', 'milfs'),
      ('Maids', 'maids'),
      ('Netorare', 'netorare'),
      ('Ninfomania', 'ninfomania'),
      ('Ninjas', 'ninjas'),
      ('Orgias', 'orgias'),
      ('Shota', 'shota'),
    ]) {
      genre(g.$1, g.$2);
    }
    final String body = jsonEncode({
      'type': 'data',
      'nodes': [
        {'data': flat},
      ],
    });
    final entries = parseHentaiLaGenres(body);
    final titles = entries.map((e) => e.title).toSet();
    expect(
      titles,
      containsAll([
        'Ecchi',
        'Enfermeras',
        'Futanari',
        'Gore',
        'Incesto',
        'Juegos Sexuales',
        'Suspenso',
        'Milfs',
        'Maids',
        'Netorare',
        'Ninfomania',
        'Ninjas',
        'Orgias',
      ]),
    );
    expect(titles, isNot(contains('Escolares')));
    expect(titles, isNot(contains('Shota')));
    expect(
      entries.firstWhere((e) => e.title == 'Juegos Sexuales').url,
      'https://hentaila.com/catalogo?genre=juegos-sexuales',
    );
    expect(entries.every((e) => e.isFolder), isTrue);
  });
}
