import 'dart:convert';
import 'dart:io';

import 'package:e1547/studio/data/fanfic.dart';
import 'package:flutter_test/flutter_test.dart';

// §1452: Linpx search served only the official-notice
// placeholder card (Okami Android build §1433–§1445,
// "nick wilde"); §1438 hidden leg accepted it as ok.
void main() {
  test('official notice row is filtered and flagged', () {
    final page = linpxSearchPageFromJson({
      'total': 1,
      'novels': [
        {
          'id': '0',
          'title': '请前往官网 linpx.ink 阅读',
          'userName': 'Linpx',
          'tags': ['官方提示', 'linpx.ink'],
        },
      ],
    });
    expect(page.notice, isTrue);
    expect(page.results, isEmpty);
  });

  test('base64 search body decodes like HAR alternates', () {
    final String body = base64Encode(
      utf8.encode(
        jsonEncode({
          'total': 1,
          'novels': [
            {
              'id': '42',
              'title': 'T',
              'userName': 'A',
              'tags': ['furry'],
            },
          ],
        }),
      ),
    );
    final page = linpxSearchPageFromJson(linpxDecodeBody(body));
    expect(page.notice, isFalse);
    expect(page.results.single.externalId, '42');
  });

  test('hidden script rejects notice, Dio notice falls through', () {
    final String script = linpxHiddenSearchScript('nick wilde', 1);
    expect(script, contains('请前往官网'));
    expect(script, contains("body.startsWith('eyJ')"));
    final String src = File('lib/studio/data/fanfic.dart').readAsStringSync();
    expect(src, contains('outcome=notice'));
    expect(src, contains('linpxDecodeBody(response.data'));
  });
}
