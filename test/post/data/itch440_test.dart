import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §440 itch.io in Commissions / Shop next to BOOTH.
void main() {
  test('preset and Shops category', () {
    final SourcePreset preset = sourcePresets.firstWhere(
      (p) => p.name == 'itch.io',
    );
    expect(preset.host, 'https://itch.io');
    expect(preset.isItch, isTrue);
    expect(
      sourceCategoryForHost('https://itch.io'),
      SourceCategory.commissionsShop,
    );
    expect(sourceHasAudioVideoContent('https://itch.io'), isFalse);
    expect(sourceHasProfileSection('https://itch.io'), isFalse);
    expect(sourceHasFavouritesSection('https://itch.io'), isFalse);
  });

  test('query translation', () {
    expect(
      itchListingUrl(itchSearchQuery(''), page: 1),
      'https://itch.io/games',
    );
    expect(
      itchListingUrl(itchSearchQuery('dragon'), page: 2),
      'https://itch.io/search?q=dragon&page=2',
    );
    expect(
      itchListingUrl(itchSearchQuery('user:Some_Creator'), page: 1),
      'https://some-creator.itch.io/',
    );
    expect(
      itchListingUrl(itchSearchQuery('category:comics'), page: 1),
      'https://itch.io/comics',
    );
    expect(
      itchListingUrl(itchSearchQuery('tag:furry'), page: 1),
      'https://itch.io/games/tag-furry',
    );
  });

  test('link parser project and creator', () {
    const parser = ItchLinkParser();
    final Link? project = parser.parse('https://dev.itch.io/my-game');
    expect(project?.host, 'https://itch.io');
    expect(itchGameRefUrl(project!.id! as int), 'https://dev.itch.io/my-game');
    expect(parser.parse('https://itch.io/profile/dev')?.id, 'dev');
    expect(parser.parse('https://example.com/x'), isNull);
  });

  test('listing cards', () {
    final List<Post> posts = itchPostsFromHtml('''
<div class="game_cell" data-game_id="123">
  <a class="title game_link" href="https://dev.itch.io/my-game">My Game</a>
  <div class="game_text" title="A blurb">A blurb</div>
  <div class="game_author"><a href="https://dev.itch.io">Dev Name</a></div>
  <div class="game_genre">Adventure</div>
  <div class="price_tag"><span class="price_value">\$5</span></div>
  <img data-lazy_src="https://img.itch.zone/cover.png">
</div>''');
    expect(posts, hasLength(1));
    expect(posts.single.id, 123);
    expect(posts.single.uploaderName, 'dev');
    expect(posts.single.preview, 'https://img.itch.zone/cover.png');
    expect(posts.single.description, contains(r'Price: $5'));
    expect(isItchPartialPost(posts.single), isTrue);
  });

  test('detail with screenshots as children', () {
    final Post post = itchPostFromDetailHtml('''
<html><head>
<script type="application/ld+json">{"@type":"Product","name":"My Game",
"image":"https://img.itch.zone/cover.png","description":"Blurb",
"author":{"name":"Dev Name"},
"offers":{"price":"5.00","priceCurrency":"USD"}}</script>
</head><body>
<div data-game_id="123"></div>
<h1 class="game_title">My Game</h1>
<div class="screenshot_list">
<a href="https://img.itch.zone/shot1.png"><img></a>
<a href="https://img.itch.zone/shot2.png"><img></a>
</div>
<div class="formatted_description">Long text</div>
<a href="https://itch.io/games/tag-furry">furry</a>
</body></html>''', url: 'https://dev.itch.io/my-game');
    expect(post.id, 123);
    expect(post.relationships.children, hasLength(2));
    expect(post.description, contains('Long text'));
    expect(post.allTags, contains('furry'));
    expect(isItchPartialPost(post), isFalse);
  });
}
