import 'package:e1547/identity/identity.dart';
import 'package:e1547/pool/pool.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('tailspace card maps to pool, artist and pages', () {
    final post = Post(
      id: 42,
      file: 'https://pics.tailspace.com/comics/42/thumbnail-3x.jpg',
      sample: null,
      preview: null,
      width: 400,
      height: 400,
      ext: 'jpg',
      size: 0,
      variants: null,
      tags: const {
        'artist': ['some_artist'],
      },
      uploaderId: 0,
      uploaderName: 'some_artist',
      createdAt: DateTime.fromMillisecondsSinceEpoch(0),
      updatedAt: null,
      score: 0,
      vote: null,
      isDeleted: false,
      rating: Rating.e,
      favCount: 0,
      isFavorited: false,
      commentCount: 0,
      description: 'My Comic\n\n12 pages',
      sources: const [],
      pools: const [],
      relationships: const Relationships(
        parentId: null,
        hasChildren: true,
        hasActiveChildren: true,
        children: [],
      ),
    );
    final pool = tailspacePoolFromPost(post);
    expect(pool.name, 'My Comic');
    expect(pool.description, 'some_artist');
    expect(pool.postCount, 12);
  });

  test('custom host detection by link, never preset', () {
    expect(
      customHostSignInMethod('https://www.vgen.co/someone'),
      contains('Website session'),
    );
    expect(
      customHostSignInMethod('tailspace.com'),
      contains('Website session'),
    );
    expect(isCustomHostWebsiteSessionHost('tailspace.com'), isTrue);
    for (final host in customHostSignInMethods.keys) {
      expect(
        sourcePresets.any((p) => p.host.contains(host)),
        isFalse,
        reason: host,
      );
    }
  });
}
