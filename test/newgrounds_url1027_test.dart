import 'package:e1547/post/post.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:flutter_test/flutter_test.dart';

Post _post(List<String> sources) => Post(
  id: 216920763,
  file: null,
  sample: null,
  preview: null,
  width: 1000,
  height: 1000,
  ext: 'webp',
  size: 0,
  variants: null,
  tags: const {},
  uploaderId: 0,
  uploaderName: 'Derpixion',
  createdAt: DateTime.utc(2026),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: Rating.q,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: 'BACKSTAGE',
  sources: sources,
  pools: null,
  relationships: const Relationships(
    parentId: null,
    hasChildren: false,
    hasActiveChildren: null,
    children: [],
  ),
);

void main() {
  // §1027: Copy URL/Browse copied the Newgrounds root
  // while Sources held the exact art/view page.
  test('Newgrounds art page wins over the site root', () {
    expect(
      postPageUrl(
        post: _post([
          'https://www.newgrounds.com/art/view/derpixion/backstage',
        ]),
        host: 'https://www.newgrounds.com',
      ),
      'https://www.newgrounds.com/art/view/derpixion/backstage',
    );
  });

  test('portal and audio shapes and sister slug hosts', () {
    expect(
      postPageUrl(
        post: _post(['https://www.newgrounds.com/portal/view/123']),
        host: 'newgrounds.com',
      ),
      'https://www.newgrounds.com/portal/view/123',
    );
    expect(
      postPageUrl(
        post: _post(['https://artist.itch.io/game']),
        host: 'https://itch.io',
      ),
      'https://artist.itch.io/game',
    );
  });

  test('external source never wins, root stays honest', () {
    expect(
      postPageUrl(
        post: _post(['https://example.com/art/1']),
        host: 'https://www.newgrounds.com',
      ),
      'https://newgrounds.com/',
    );
    expect(
      postPageUrl(post: _post(const []), host: 'derpibooru.org'),
      'https://derpibooru.org/images/216920763',
    );
  });
}
