import 'package:e1547/reply/reply.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/feed.dart';
import 'package:e1547/studio/data/playlist.dart';
import 'package:e1547/studio/data/streaming_sources.dart';
import 'package:e1547/studio/data/useful_page.dart';
import 'package:e1547/topic/topic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§495 html body converts whole, sanitized, images in place', () {
    final String md = htmlToMarkdown(
      '<h2>Sección</h2><p>Hola <strong>mundo</strong>, '
      '<a href="/nota?token=secreto">enlace</a>.</p>'
      '<ul><li>uno</li><li>dos</li></ul>'
      '<blockquote><p>cita</p></blockquote>'
      '<p><img src="img/foto.png" alt="Foto"></p>'
      '<script>alert(1)</script>',
      baseUrl: 'https://example.com/blog/post',
    );
    expect(md, contains('## Sección'));
    expect(md, contains('Hola **mundo**'));
    expect(md, contains('[enlace](https://example.com/nota)'));
    expect(md, isNot(contains('secreto')));
    expect(md, contains('- uno'));
    expect(md, contains('> cita'));
    expect(md, contains('![Foto](https://example.com/blog/img/foto.png)'));
    expect(md, isNot(contains('alert')));
    expect(
      htmlImageUrls(
        '<img src="a.png"><img src="data:image/png;base64,xx">'
        '<img src="a.png">',
        baseUrl: 'https://example.com/x/',
      ),
      ['https://example.com/x/a.png'],
    );
  });

  test('§495 feed item exports full content, not only summary', () {
    final FeedItem item = FeedItem(
      title: 'Nota completa',
      link: 'https://example.com/nota',
      summary: 'Resumen corto.',
      content:
          '<p>Primer párrafo completo.</p>'
          '<p>Segundo párrafo con <img src="/b.png" alt="B">.</p>',
      mediaUrl: 'https://example.com/audio.mp3?api_key=secreto',
      imageUrl: 'https://example.com/cover.png',
      published: DateTime(2026, 12, 15),
      tags: const ['arte'],
      feedTitle: 'Mi feed',
      feedUrl: 'https://example.com/feed.xml',
      authorName: 'Okami',
      authorAvatarUrl: 'https://example.com/avatar.png',
      authorUrl: 'https://example.com/@okami?token=secreto',
    );
    expect(item.exportBody, contains('Primer párrafo completo.'));
    expect(item.exportBody, contains('Segundo párrafo'));
    expect(item.exportBody, isNot(contains('Resumen corto.')));
    expect(item.exportBody, contains('Author: Okami'));
    expect(item.exportBody, contains('https://example.com/audio.mp3'));
    expect(item.exportBody, isNot(contains('secreto')));
    expect(item.exportImages, [
      'https://example.com/cover.png',
      'https://example.com/avatar.png',
      'https://example.com/b.png',
    ]);
    final String md = Share.markdown(
      title: item.title,
      body: item.exportBody,
      tags: item.tags,
      imageUrls: item.exportImages,
      url: item.link,
    );
    expect(md, contains('Primer párrafo completo.'));
    expect(md, contains('cover.png'));
    expect(md, isNot(contains('secreto')));

    final FeedItem summaryOnly = FeedItem(
      title: 'Solo resumen',
      link: 'https://example.com/2',
      summary: '<p>Texto del resumen.</p>',
      feedTitle: 'Mi feed',
      feedUrl: 'https://example.com/feed.xml',
    );
    expect(summaryOnly.exportBody, contains('Texto del resumen.'));
  });

  test('§495 useful page exports favicon and shelf subtitle', () {
    final UsefulPage page = UsefulPage(
      title: 'Ejemplo',
      url: 'https://example.com/guia',
      description: 'Una guía.',
      tags: const ['guia'],
      sectionKind: UsefulSectionKind.resources,
      sectionName: 'Dibujo',
      audience: UsefulAudience.furry,
    );
    expect(page.exportImages, ['https://example.com/favicon.ico']);
    expect(page.exportSubtitle, 'Resources · Dibujo · Furry');
    final UsefulPage local = UsefulPage(title: 'Local', url: 'furaffinity://x');
    expect(local.exportImages, isEmpty);
  });

  test('§495 playlist item exports body details and keeps tags', () {
    final PlaylistItem item = PlaylistItem(
      title: 'Canción',
      mediaKind: PlaylistMediaKind.audio,
      sourceKind: PlaylistSourceKind.gallery,
      artist: 'Artista',
      sourceHost: 'example.com',
      sourcePostId: 42,
      url: 'https://example.com/post/42',
      filePath: '/home/user/secret/path.mp3',
      tags: const ['rock', 'latino'],
      createdAt: DateTime(2026, 12, 1),
    );
    expect(item.exportBody, contains('Type: Audio'));
    expect(item.exportBody, contains('Artist: Artista'));
    expect(item.exportBody, contains('Source post: #42'));
    expect(item.exportBody, isNot(contains('/home/user')));
    expect(item.tags, ['rock', 'latino']);
  });

  test('§495 streaming entry exports source body, never secrets', () {
    final StreamingSource source = StreamingSource(
      name: 'Mi servidor',
      kind: StreamingSourceKind.jellyfin,
      baseUrl: 'https://user:clave@media.example.com:8096',
      username: 'okami',
      secret: 'secreto',
    );
    const StreamingEntry entry = StreamingEntry(
      title: 'Película',
      url: 'https://media.example.com/v?api_key=secreto',
      secretUrl: true,
    );
    final String body = entry.exportBody(source: source);
    expect(body, contains('Source: Mi servidor'));
    expect(body, contains('Service: Jellyfin'));
    expect(body, contains('Host: media.example.com'));
    expect(body, isNot(contains('secreto')));
    expect(body, isNot(contains('clave')));
    expect(body, isNot(contains('okami')));
  });

  test('§495 topic exports every post and its images', () {
    final Topic topic = Topic(
      id: 7,
      creatorId: 1,
      creator: 'okami',
      createdAt: DateTime(2026, 12, 1),
      updaterId: 2,
      updater: 'jack',
      updatedAt: DateTime(2026, 12, 2),
      title: 'tema_de_prueba',
      responseCount: 1,
      sticky: true,
      locked: false,
      hidden: false,
      categoryId: 1,
    );
    final List<Reply> posts = [
      Reply(
        id: 2,
        creatorId: 2,
        creator: 'jack',
        createdAt: DateTime(2026, 12, 2),
        updaterId: null,
        updater: null,
        updatedAt: DateTime(2026, 12, 2),
        body: 'Respuesta con !https://example.com/foto.png?token=secreto!',
        topicId: 7,
        warning: null,
        hidden: false,
      ),
      Reply(
        id: 1,
        creatorId: 1,
        creator: 'okami',
        createdAt: DateTime(2026, 12, 1),
        updaterId: null,
        updater: null,
        updatedAt: DateTime(2026, 12, 1),
        body: 'Primer mensaje completo.',
        topicId: 7,
        warning: null,
        hidden: false,
      ),
    ];
    final String body = topicExportBody(topic, posts, truncated: true);
    expect(body, contains('Created by: okami'));
    expect(body, contains('Primer mensaje completo.'));
    expect(body, contains('Respuesta con'));
    expect(
      body.indexOf('Primer mensaje'),
      lessThan(body.indexOf('Respuesta con')),
    );
    expect(body, contains('Only the first 2 posts'));
    expect(topicExportImages(posts), ['https://example.com/foto.png']);
    expect(
      topicExportBody(topic, const [], postsLoaded: false),
      contains('could not be loaded'),
    );
  });
}
