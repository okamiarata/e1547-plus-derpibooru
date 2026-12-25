import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§999 page images: lazy, picture, script JSON, extensionless', () {
    final List<String> images = parseHentaiDbPageImages('''
      <img src="https://hentaidb.xyz/covers/book.jpg">
      <img data-original="https://cdn.example.test/pages/2">
      <picture><source srcset="https://cdn.example.test/pages/3.webp 800w">
      <img src="data:image/gif;base64,x"></picture>
      <a href="https://cdn.example.test/pages/4.png">4</a>
      <div style="background-image:url('https://cdn.example.test/pages/5.jpg')"></div>
      <script>window.__data={"pages":["https:\\/\\/cdn.example.test\\/pages\\/6.jpg"]}</script>
      <img src="https://hentaidb.xyz/logo.png">
      <img src="https://hentaidb.xyz/covers/book.jpg">
    ''');
    expect(images, hasLength(6));
    expect(images[1], 'https://cdn.example.test/pages/2');
    expect(images.last, 'https://cdn.example.test/pages/6.jpg');
  });

  test('§999 detail pool pages from reader-shaped detail', () {
    final detail = parseHentaiDbDetail('''
      <h1>Stellar Dreams</h1>
      <img src="https://hentaidb.xyz/covers/book.jpg">
      <img data-src="https://cdn.example.test/pages/1">
      <img data-src="https://cdn.example.test/pages/2">
    ''', '/comics/abc123');
    expect(detail.pages, hasLength(3));
    expect(detail.post.relationships.children, hasLength(3));
    expect(detail.post.pools, [detail.post.id]);
  });

  test('§999 reader path discovered from detail anchors only', () {
    expect(
      parseHentaiDbReaderPath(
        '<a href="/comics/abc123/read">Read</a>'
            '<a href="/comics/other/read">Other</a>',
        '/comics/abc123',
      ),
      '/comics/abc123/read',
    );
    expect(
      parseHentaiDbReaderPath('<a href="/login">Login</a>', '/comics/abc123'),
      isNull,
    );
  });
}
