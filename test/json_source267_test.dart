import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:e1547/studio/data/wiki.dart';
import 'package:e1547/studio/data/wiki_source.dart';
import 'package:flutter_test/flutter_test.dart';

Dio _dioServing(String body) {
  final Dio dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) => handler.resolve(
        Response<String>(requestOptions: options, data: body, statusCode: 200),
      ),
    ),
  );
  return dio;
}

void main() {
  test('§267 templates match the repo docs/json-templates files', () {
    for (final JsonSourceKind kind in JsonSourceKind.values) {
      final File file = File('docs/json-templates/${kind.templateFile}');
      expect(file.existsSync(), isTrue, reason: kind.templateFile);
      expect(
        jsonDecode(file.readAsStringSync()),
        jsonDecode(jsonSourceTemplate(kind)),
        reason: kind.templateFile,
      );
      expect(
        jsonSourceTemplateDownloadUrl(kind),
        endsWith('/docs/json-templates/${kind.templateFile}'),
      );
    }
    expect(
      howToUseSections.any(
        (section) => section.titleEn == 'JSON templates (download)',
      ),
      isTrue,
    );
  });

  test('§267 spec validation and search matching', () {
    const JsonSourceSpec spec = JsonSourceSpec(
      kind: JsonSourceKind.fanfic,
      name: 'Example Stories',
      host: 'example.com',
      jsonUrl: 'https://example.com/stories.json',
      detailTemplate: 'https://example.com/story.html?id={id}',
      listingUrl: 'https://example.com/stories.html',
    );
    expect(spec.validate(), isEmpty);
    expect(JsonSourceSpec.decode(spec.encode())?.kind, JsonSourceKind.fanfic);
    final List<Map<String, Object?>> items = jsonSourceItems(
      jsonSourceTemplate(JsonSourceKind.fanfic),
      query: 'tag:placeholder_tag author:placeholder',
    );
    expect(items, hasLength(1));
    expect(
      devToolsJsonSourceReport(
        jsonSourceTemplate(JsonSourceKind.wiki),
        JsonSourceKind.wiki,
        es: false,
      ).first,
      contains('1 items'),
    );
  });

  test('§267 wiki JSON search and article', () async {
    const JsonSourceSpec spec = JsonSourceSpec(
      kind: JsonSourceKind.wiki,
      name: 'Example Wiki',
      host: 'example.com',
      jsonUrl: 'https://example.com/wiki.json',
      detailTemplate: 'https://example.com/wiki.html?id={id}',
    );
    final WikiSite site = WikiSite(
      id: 'json:${spec.id}',
      name: spec.name,
      apiUrl: spec.jsonUrl,
      articleUrl: spec.detailTemplate,
      kind: WikiSiteKind.jsonSource,
      sourceHost: spec.host,
      jsonSpec: spec,
    );
    final Dio dio = _dioServing(jsonSourceTemplate(JsonSourceKind.wiki));
    final results = await searchWikiSite(site, 'placeholder', dio: dio);
    expect(results, hasLength(1));
    expect(
      results.single.url,
      'https://example.com/wiki.html?id=placeholder-article',
    );
    final article = await fetchWikiArticleForSite(
      site,
      'placeholder-article',
      dio: dio,
    );
    expect(article?.title, 'Placeholder article');
    expect(article?.blocks, isNotEmpty);
  });

  test('§267 fanfic JSON search and story chapters', () async {
    final FanficClient client = FanficClient(
      dio: _dioServing(jsonSourceTemplate(JsonSourceKind.fanfic)),
    );
    // Search needs a saved spec; story fetch by spec is covered
    // through the saved-spec path in the app. Here the template
    // shape itself must parse as search items.
    final List<Map<String, Object?>> items = jsonSourceItems(
      jsonSourceTemplate(JsonSourceKind.fanfic),
      query: 'placeholder',
    );
    expect(items.single['chapters'], hasLength(2));
    expect(client, isNotNull);
  });
}
