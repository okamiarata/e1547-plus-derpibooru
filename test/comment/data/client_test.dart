import 'package:e1547/comment/comment.dart';
import 'package:e1547/identity/identity.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/client.dart';
import '../../_support/fake_e621.dart';
import '../../_support/fixtures.dart';
import '../../_support/harness.dart';

void main() {
  late FakeE621 fake;
  late CommentClient client;

  setUpAll(initializeTestApp);

  setUp(() async {
    fake = await FakeE621.start();
    client = CommentClient(
      dio: dioFor(fake),
      identity: Identity(id: 1, host: fake.url, username: null, headers: null),
    );
  });

  tearDown(() => fake.stop());

  test('maps a recorded comment onto the model', () async {
    final comment = (await client.page()).first;
    final recorded = loadFixtureList(
      'comments.json',
    ).firstWhere((e) => e['id'] == comment.id);

    expect(comment.id, recorded['id']);
    expect(comment.body, recorded['body']);
    expect(comment.postId, recorded['post_id']);
    expect(comment.creatorId, recorded['creator_id']);
    expect(comment.creatorName, recorded['creator_name']);
    expect(comment.score, recorded['score']);
    expect(comment.hidden, recorded['is_hidden']);
  });

  test('creates a comment with only the permitted params', () async {
    final postId = loadFixtureList('posts.json').first['id']! as int;

    await client.create(postId: postId, content: 'hello');

    expect(fake.requests.last.body, {
      'comment[body]': 'hello',
      'comment[post_id]': '$postId',
    });
  });

  test('updates a comment body', () async {
    final id = loadFixtureList('comments.json').first['id']! as int;

    await client.update(id: id, postId: 0, content: 'edited');

    expect((await client.get(id: id)).body, 'edited');
  });

  test('maps a Philomena comment onto the model', () {
    // Recorded live from Derpibooru, image 3942193.
    final comment = PhilomenaComment.fromJson({
      'id': 11648139,
      'author': 'Scarlet Havoc',
      'body': 'Bunny suit, cute edition^^',
      'updated_at': '2026-12-03T07:18:29Z',
      'user_id': 407266,
      'avatar':
          'https://derpicdn.net/avatars/2025/7/4/ad981ad8-5908-11f0-828f-0acb55a19cd7.png',
      'created_at': '2026-12-03T07:18:29Z',
      'image_id': 3942193,
      'edit_reason': null,
      'edited_at': null,
    });

    expect(comment.id, 11648139);
    expect(comment.postId, 3942193);
    expect(comment.body, 'Bunny suit, cute edition^^');
    expect(comment.creatorId, 407266);
    expect(comment.creatorName, 'Scarlet Havoc');
    expect(comment.avatarUrl, startsWith('https://derpicdn.net/avatars/'));
    expect(comment.score, 0);
    expect(comment.vote, isNull);
    expect(comment.hidden, isFalse);
  });

  test('maps an anonymous, hidden Philomena comment', () {
    final comment = PhilomenaComment.fromJson({
      'id': 1,
      'author': 'Background Pony #45D9',
      'body': null,
      'updated_at': '2026-12-03T07:18:29Z',
      'user_id': null,
      'avatar': null,
      'created_at': '2026-12-03T07:18:29Z',
      'image_id': 2,
      'edit_reason': null,
      'edited_at': null,
    });

    expect(comment.creatorId, 0);
    expect(comment.creatorName, 'Background Pony #45D9');
    expect(comment.body, '');
    expect(comment.avatarUrl, isNull);
    expect(comment.hidden, isTrue);
  });
}
