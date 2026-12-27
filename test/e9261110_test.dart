import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1110 e926 mirror is the first fallback, same tier', () {
    // Okami 2026-12-27 02:45 CST, new-tab search
    // «beastars» on e926: «Salio asi al usar la barra
    // de busqueda del new tab» — titles/artists loaded,
    // every tile hexagon/warning. The §658 e621 mirror
    // sat last behind the e926 sample/file tiers.
    final String image = File(
      'lib/post/widget/shared/image.dart',
    ).readAsStringSync();
    final int mirror = image.indexOf(
      '..._e926MirrorUrls(widget.post, widget.size),',
    );
    final int tiers = image.indexOf('...switch (widget.size) {');
    expect(mirror, greaterThan(-1));
    expect(tiers, greaterThan(mirror));
    // Requested tier mirrors first.
    expect(
      image,
      contains(
        'PostImageSize.preview => [post.preview, post.sample, post.file],',
      ),
    );
    expect(
      image,
      contains(
        "yield uri.replace(host: 'static1.e621.net').toString();",
      ),
    );
    // New-tab search itself stays the shared PostsPage.
    final String newTab = File(
      'lib/app/widget/new_tab.dart',
    ).readAsStringSync();
    expect(newTab, contains('PostsPage(params: PostParams(tags: query))'));
  });
}
