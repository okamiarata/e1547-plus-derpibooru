import 'dart:io';

import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

Post _post(int id, Rating rating, List<String> tags, DateTime at) => Post(
  id: id,
  file: 'https://img.example/$id.jpg',
  sample: 'https://img.example/$id-sample.jpg',
  preview: null,
  width: 100,
  height: 100,
  ext: 'jpg',
  size: 1,
  variants: null,
  tags: {'general': tags},
  uploaderId: 1,
  uploaderName: 'artist',
  createdAt: at,
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: rating,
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
    // ignore: avoid_redundant_argument_values
    children: [],
  ),
);

void main() {
  test('§379 newest allowed post image; NSFW/prohibited gate', () {
    final posts = [
      _post(1, Rating.s, ['safe'], DateTime(2026, 12, 1)),
      _post(2, Rating.e, ['explicit'], DateTime(2026, 12, 3)),
      _post(3, Rating.e, ['cub', 'explicit'], DateTime(2026, 12, 4)),
    ];
    // NSFW off: falls back to newest safe, never prohibited.
    expect(
      notificationImageForPosts(
        posts,
        host: 'inkbunny.net',
        hideNsfw: true,
      )?.url,
      'https://img.example/1-sample.jpg',
    );
    // NSFW on: newest non-prohibited (cub+explicit still out).
    expect(
      notificationImageForPosts(
        posts,
        host: 'inkbunny.net',
        hideNsfw: false,
      )?.url,
      'https://img.example/2-sample.jpg',
    );
    expect(
      gatedNotificationImage(
        const NotificationContentImage(url: 'x', nsfw: true),
        large: true,
        hideNsfw: true,
      ),
      isNull,
    );
    expect(
      gatedNotificationImage(
        const NotificationContentImage(url: 'x'),
        large: false,
        hideNsfw: false,
      ),
      isNull,
    );
  });

  test('§379 feed item image and task hover; fallback none', () async {
    const item = FeedItem(
      title: 'Post',
      link: 'https://example.com/1',
      imageUrl: 'https://img.example/feed.jpg',
      nsfw: true,
      feedTitle: 'Feed',
      feedUrl: 'https://example.com/feed',
    );
    expect(notificationImageForFeedItem(item)?.url, contains('feed.jpg'));
    expect(notificationImageForFeedItem(item)?.nsfw, isTrue);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = StudioRepository(database: db);
    final task = StudioTask(
      title: 'Con',
      cover: NoteImage.url('https://img.example/hover.jpg'),
    );
    expect(
      (await notificationImageForTask(task, repository: repo))?.url,
      'https://img.example/hover.jpg',
    );
    expect(
      await notificationImageForTask(
        StudioTask(title: 'No cover'),
        repository: repo,
      ),
      isNull,
    );
    expect(await materializeNotificationImage(null), '');
  });

  test('§379 selector; §380 order; §381 sync shortcut', () {
    final settings = File(
      'lib/settings/widget/settings.dart',
    ).readAsStringSync();
    expect(settings, isNot(contains('Large notification image')));
    expect(settings, contains("Text('Large Notification')"));
    expect(
      settings.indexOf("title: 'Notifications'"),
      lessThan(settings.indexOf("title: 'Security'")),
    );
    expect(settings, contains('Sync / Import / Export Data'));
    expect(settings, contains('DatabaseManagementPage()'));
    expect(
      settings.indexOf('Sync / Import / Export Data'),
      greaterThan(settings.indexOf("title: 'Dev Tools'")),
    );
    final database = File(
      'lib/settings/widget/database.dart',
    ).readAsStringSync();
    expect(database, contains('DatabaseExportTile()'));
    expect(database, contains('DatabaseImportTile()'));
    expect(database, contains('WebDavSyncSection()'));
    expect(database, contains('Google Drive'));
    final data = File('lib/settings/data/settings.dart').readAsStringSync();
    expect(data, isNot(contains('notificationImagePath')));
  });
}
