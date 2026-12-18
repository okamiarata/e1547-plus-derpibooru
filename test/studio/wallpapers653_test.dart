import 'dart:convert';

import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §653 Wallpapers: folders/current/history state,
/// sequential + shuffle rotation, and item identity from
/// posts, Downloads and manual files. Android live/Muzei
/// and desktop application are phone/desktop checks.
void main() {
  WallpaperItem item(
    String id, {
    WallpaperMediaKind kind = WallpaperMediaKind.image,
  }) => WallpaperItem(
    id: id,
    title: id,
    kind: kind,
    sourceKind: WallpaperSourceKind.manual,
    filePath:
        '/tmp/$id.${kind == WallpaperMediaKind.video
            ? 'mp4'
            : kind == WallpaperMediaKind.gif
            ? 'gif'
            : 'jpg'}',
    ext: kind == WallpaperMediaKind.video
        ? 'mp4'
        : kind == WallpaperMediaKind.gif
        ? 'gif'
        : 'jpg',
  );

  WallpapersState state({
    WallpaperOrder order = WallpaperOrder.sequential,
    String? current = 'a',
    int history = 0,
  }) => WallpapersState(
    items: [item('a'), item('b'), item('c')],
    folders: const [
      WallpaperFolder(id: 'fav', name: 'Favorites', itemIds: ['a', 'b', 'c']),
    ],
    history: [
      for (int i = 0; i < history; i++)
        WallpaperHistoryEntry(
          itemId: 'a',
          appliedAt: DateTime(2026, 12, 17),
          target: WallpaperTarget.both,
          live: false,
        ),
    ],
    currentItemId: current,
    activeFolderId: 'fav',
    autoplay: true,
    intervalSeconds: 1800,
    order: order,
    target: WallpaperTarget.lock,
    fit: WallpaperFit.contain,
    blur: 0.4,
    dim: 0.2,
    muzeiEnabled: true,
  );

  test('§653 state JSON round-trips folders/current/history/settings', () {
    final WallpapersState restored = WallpapersState.fromJson(
      jsonDecode(jsonEncode(state(history: 2).toJson())),
    );
    expect(restored.items.map((e) => e.id), ['a', 'b', 'c']);
    expect(restored.activeFolder?.itemIds, ['a', 'b', 'c']);
    expect(restored.current?.id, 'a');
    expect(restored.history, hasLength(2));
    expect(restored.autoplay, isTrue);
    expect(restored.intervalSeconds, 1800);
    expect(restored.target, WallpaperTarget.lock);
    expect(restored.fit, WallpaperFit.contain);
    expect(restored.blur, 0.4);
    expect(restored.dim, 0.2);
    expect(restored.muzeiEnabled, isTrue);
  });

  test('§653 sequential rotation wraps in folder order', () {
    expect(nextWallpaperItem(state())?.id, 'b');
    expect(nextWallpaperItem(state(current: 'c'))?.id, 'a');
    expect(nextWallpaperItem(state(current: null))?.id, 'a');
    expect(nextWallpaperItem(const WallpapersState()), isNull);
  });

  test('§653 shuffle never immediately repeats current', () {
    for (int history = 0; history < 20; history++) {
      final WallpaperItem? next = nextWallpaperItem(
        state(order: WallpaperOrder.shuffle, history: history),
      );
      expect(next, isNotNull);
      expect(next!.id, isNot('a'));
    }
  });

  test('§653 post item keeps origin host/post/artist and kind', () {
    final Post post = Post(
      id: 3949870,
      file: 'https://derpicdn.net/img/3949870.webm',
      sample: 'https://derpicdn.net/img/thumb.jpg',
      preview: 'https://derpicdn.net/img/preview.jpg',
      width: 1280,
      height: 720,
      ext: 'webm',
      size: 123,
      variants: null,
      tags: const {
        'artist': ['pyropk'],
      },
      uploaderId: 1,
      uploaderName: 'PonyPowered',
      createdAt: DateTime(2026, 12, 17),
      updatedAt: null,
      score: 1,
      vote: null,
      isDeleted: false,
      rating: Rating.s,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: '',
      sources: const [],
      pools: null,
      relationships: const Relationships(
        parentId: null,
        hasChildren: false,
        hasActiveChildren: null,
        children: [],
      ),
    );
    final WallpaperItem? wallpaper = wallpaperItemFromPost(
      post,
      host: 'derpibooru.org',
      postUrl: 'https://derpibooru.org/images/3949870',
    );
    expect(wallpaper?.id, 'post:derpibooru.org:3949870');
    expect(wallpaper?.kind, WallpaperMediaKind.video);
    expect(wallpaper?.artist, 'pyropk');
    expect(wallpaper?.host, 'derpibooru.org');
    expect(wallpaper?.postUrl, 'https://derpibooru.org/images/3949870');
  });

  test('§653 download/manual items classify image GIF video only', () {
    final WallpaperItem? download = wallpaperItemFromDownload(
      const StudioDownload(
        id: 7,
        category: DownloadCategory.posts,
        title: 'loop.gif',
        source: 'derpibooru.org',
        filePath: '/tmp/loop.gif',
        metadata: {'ext': 'gif', 'artist': 'pyropk', 'post_id': 42},
      ),
    );
    expect(download?.id, 'download:7');
    expect(download?.kind, WallpaperMediaKind.gif);
    expect(download?.artist, 'pyropk');
    expect(download?.postId, 42);

    expect(
      wallpaperItemFromManual(
        title: 'clip.mp4',
        filePath: '/tmp/clip.mp4',
      )?.kind,
      WallpaperMediaKind.video,
    );
    expect(
      wallpaperItemFromManual(title: 'song.mp3', filePath: '/tmp/song.mp3'),
      isNull,
    );
    expect(wallpaperKindForExt('.WEBP'), WallpaperMediaKind.image);
    expect(wallpaperExtOf('https://example.test/a.JPG?x=1'), 'jpg');
  });

  test('§653 Spanish Wallpapers strings are catalogued', () {
    for (final String key in const [
      'Wallpapers',
      'Add to Wallpapers',
      'Add from Downloads',
      'Autoplay rotation',
      'Muzei provider (optional)',
      'Apply live wallpaper',
    ]) {
      expect(spanishUiStrings[key], isNotNull, reason: key);
    }
  });
}
