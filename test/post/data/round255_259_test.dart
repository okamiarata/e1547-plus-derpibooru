import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/currency.dart';
import 'package:e1547/studio/data/links.dart';
import 'package:e1547/studio/data/product_link.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../_support/harness.dart';

/// §255 Itaku/Gumroad, §256 Inkbunny, §257 Weasyl search,
/// §258 EH exact URL, §259 EH fail-closed + cursor +
/// block uploader. Synthetic fixtures only.
void main() {
  setUpAll(initializeTestApp);

  group('§255 Itaku', () {
    test('links parse image/post/user/search', () {
      expect(parseItakuLink('https://itaku.ee/images/42')?.kind, 'image');
      expect(parseItakuLink('https://itaku.ee/posts/7')?.postId, 7);
      expect(
        parseItakuLink('https://itaku.ee/profile/fox/posts/7')?.kind,
        'post',
      );
      expect(
        parseItakuLink('https://itaku.ee/profile/fox/gallery')?.username,
        'fox',
      );
      expect(
        parseItakuLink('https://itaku.ee/home/images?tags=wolf')?.kind,
        'search',
      );
      expect(parseItakuLink('https://example.com/images/1'), isNull);
    });

    test('§287 website session detection', () {
      expect(hasItakuSession(null), isFalse);
      expect(hasItakuSession({'Cookie': 'csrftoken=abc'}), isFalse);
      expect(
        hasItakuSession({'Cookie': 'csrftoken=abc; sessionid=xyz'}),
        isTrue,
      );
    });

    test('preset is Furry and guest info exists', () {
      expect(
        sourcePresets.any((p) => p.name == 'Itaku' && isItakuHost(p.host)),
        isTrue,
      );
      expect(sourceCategoryForHost('itaku.ee'), SourceCategory.furry);
    });

    test('image detail maps rating/tags/sections/uploader', () {
      final Post? post = itakuPostFromImage({
        'id': 42,
        'owner': 9,
        'owner_username': 'fox',
        'title': 'Hi',
        'maturity_rating': 'Questionable',
        'date_added': '2026-12-13T00:00:00Z',
        'image_xl': 'https://itaku.ee/full.jpg',
        'image_sm': 'https://itaku.ee/sm.jpg',
        'num_likes': 3,
        'tags': [
          {'name': 'red fox'},
        ],
        'categorized_tags': {
          'artist': [
            {'name': 'fox'},
          ],
        },
        'sections': [
          {'id': 5, 'title': 'Comics'},
        ],
      });
      expect(post, isNotNull);
      expect(post!.rating, Rating.q);
      expect(post.uploaderName, 'fox');
      expect(post.pools, [5]);
      expect(post.allTags, contains('red_fox'));
      expect(post.sources, ['https://itaku.ee/images/42']);
    });

    test('text post negates id and keeps children', () {
      final Post? post = itakuPostFromPost({
        'id': 7,
        'owner_username': 'fox',
        'title': 'Story',
        'content': 'Once…',
        'maturity_rating': 'SFW',
        'gallery_images': [
          {'id': 42, 'image': 'https://itaku.ee/a.jpg'},
        ],
      });
      expect(post!.id, -7);
      expect(post.ext, 'txt');
      expect(post.relationships.children, [42]);
    });

    test('query translation tags/user/pool/fav/rating', () {
      final ItakuSearchQuery q = itakuSearchQuery(
        'red_fox -wolf ~dog user:fox rating:s',
      );
      expect(q.requiredTags, ['red fox']);
      expect(q.negativeTags, ['wolf']);
      expect(q.optionalTags, ['dog']);
      expect(q.username, 'fox');
      expect(q.rating, 's');
      expect(itakuSearchQuery('pool:5').poolId, 5);
      expect(itakuSearchQuery('fav:fox').favUsername, 'fox');
      expect(itakuSearchQuery('type:reading').textPosts, isTrue);
    });

    test('§658 guest page enriches details in parallel', () async {
      int running = 0;
      int peak = 0;
      final Dio dio = Dio()
        ..httpClientAdapter = _ItakuAdapter((options) async {
          final String path = options.uri.path;
          if (path == '/api/galleries/images/') {
            return {
              'results': [
                for (int i = 1; i <= 10; i++) {'id': i},
              ],
              'links': {'next': null},
            };
          }
          running++;
          peak = peak > running ? peak : running;
          await Future<void>.delayed(const Duration(milliseconds: 30));
          running--;
          final int id = int.parse(path.split('/')[4]);
          return {
            'id': id,
            'owner_username': 'fox',
            'maturity_rating': 'SFW',
            'date_added': '2026-12-13T00:00:00Z',
            'image': 'https://itaku.ee/$id.jpg',
            'image_sm': 'https://itaku.ee/${id}_sm.jpg',
            'tags': [
              {'name': 'fox'},
            ],
          };
        });
      final page = await itakuSearchPage(dio, itakuSearchQuery(''));
      expect(page.posts.map((p) => p.id), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]);
      expect(peak, greaterThan(1));
      expect(peak, lessThanOrEqualTo(8));
    });

    test('prohibited rule covers Itaku', () {
      final Post post = itakuPostFromImage({
        'id': 1,
        'title': 'x',
        'maturity_rating': 'NSFW',
        'image': 'https://itaku.ee/a.jpg',
        'tags': [
          {'name': 'lolicon'},
        ],
      })!;
      expect(postIsProhibited(host: 'https://itaku.ee', post: post), isTrue);
    });
  });

  group('§255 Gumroad', () {
    test('detects product links and json uri', () {
      expect(
        isGumroadProductLink(Uri.parse('https://gumroad.com/l/abc?x=1')),
        isTrue,
      );
      expect(
        isGumroadProductLink(Uri.parse('https://fox.gumroad.com/l/abc')),
        isTrue,
      );
      expect(
        isGumroadProductLink(Uri.parse('https://fox.example.com/l/abc')),
        isFalse,
      );
      expect(
        gumroadProductJsonUri(
          Uri.parse('https://gumroad.com/l/abc?x=1'),
        ).toString(),
        'https://gumroad.com/l/abc.json',
      );
    });

    test('parses public json incl pay-what-you-want', () {
      final ImportedProduct p = parseGumroadProductJson({
        'name': 'Brush pack',
        'url': 'https://fox.gumroad.com/l/brush',
        'thumbnail_url': 'https://img.example/b.png',
        'price_cents': 0,
        'suggested_price_cents': 1500,
        'is_pay_what_you_want': true,
        'currency_code': 'usd',
        'summary': 'Brushes',
        'seller': {'name': 'Fox Art'},
      }, fallbackLink: 'https://gumroad.com/l/brush');
      expect(p.name, 'Brush pack');
      expect(p.provider, 'Fox Art');
      expect(p.price, 15);
      expect(p.currency, 'USD');
      expect(p.notes, contains('Pay what you want'));
    });

    test('CNY exists in StudioCurrency', () {
      expect(StudioCurrency.fromCode('CNY'), StudioCurrency.cny);
    });
  });

  group('§256 Inkbunny', () {
    test('private_files kept, sid stripped, resolved in memory', () {
      registerInkbunnyMediaSid(null);
      const String bare = 'https://inkbunny.net/private_files/1/2/file.jpg';
      expect(resolveMediaUrl(bare), bare);
      registerInkbunnyMediaSid('SID123');
      expect(resolveMediaUrl(bare), '$bare?sid=SID123');
      // §704/§758: a stale sid in the URL is replaced by the
      // current session sid, never kept.
      expect(resolveMediaUrl('$bare?sid=OTHER'), '$bare?sid=SID123');
      expect(
        resolveMediaUrl('https://example.com/private_files/x.jpg'),
        'https://example.com/private_files/x.jpg',
      );
      registerInkbunnyMediaSid(null);
    });

    test('session signed-in only with username + sid (§758)', () {
      expect(InkbunnySession(Dio()).signedIn, isFalse);
      expect(InkbunnySession(Dio(), username: 'fox').signedIn, isFalse);
      expect(
        InkbunnySession(Dio(), username: 'fox', sid: 'k').signedIn,
        isTrue,
      );
    });
  });

  group('§257 Weasyl search', () {
    test('html ids + nextid deduped', () {
      final ({List<int> ids, int? nextId}) parsed = weasylSearchHtml(
        '<a href="/submission/11/title">a</a>'
        '<a href="/~fox/submissions/12">b</a>'
        '<a href="/submission/11/title">dup</a>'
        '<a href="/search?q=wolf&find=submit&nextid=10">next</a>',
      );
      expect(parsed.ids, [11, 12]);
      expect(parsed.nextId, 10);
    });

    test('search link parses', () {
      final WeasylLink? link = parseWeasylLink(
        'https://www.weasyl.com/search?q=Legoshi&find=submit',
      );
      expect(link?.kind, 'search');
      expect(link?.username, 'Legoshi');
    });
  });

  group('§258/§259 E-Hentai', () {
    Map<String, dynamic> meta({
      String category = 'Doujinshi',
      List<String> tags = const ['artist:some artist'],
      String uploader = 'Some Uploader',
    }) => {
      'gid': 4401206,
      'token': '0123456789',
      'title': 'A Gallery',
      'category': category,
      'thumb': 'https://ehgt.org/t.jpg',
      'uploader': uploader,
      'posted': '1767225600',
      'filecount': '3',
      'rating': '4.5',
      'expunged': false,
      'tags': tags,
    };

    test('exact gallery URL from registry, never homepage', () {
      final EhentaiGallery gallery = ehentaiGalleryFromMetadata(
        'https://e-hentai.org',
        meta(),
      )!;
      expect(
        manualPublishedUrl(host: 'e-hentai.org', postId: gallery.gid),
        'https://e-hentai.org/g/4401206/0123456789/',
      );
      expect(
        postPageUrl(post: gallery.toPost(), host: 'e-hentai.org'),
        'https://e-hentai.org/g/4401206/0123456789/',
      );
    });

    test('fail-closed: sexual category with no tags hidden', () {
      expect(
        ehentaiGalleryFromMetadata(
          'https://e-hentai.org',
          meta(tags: const []),
        )!.prohibited,
        isTrue,
      );
      expect(
        ehentaiGalleryFromMetadata(
          'https://e-hentai.org',
          meta(category: '', tags: const []),
        )!.prohibited,
        isTrue,
      );
      // Non-H safe with no tags stays.
      expect(
        ehentaiGalleryFromMetadata(
          'https://e-hentai.org',
          meta(category: 'Non-H', tags: const []),
        )!.prohibited,
        isFalse,
      );
      // Tagged sexual gallery without minor signal stays.
      expect(
        ehentaiGalleryFromMetadata('https://e-hentai.org', meta())!.prohibited,
        isFalse,
      );
    });

    test('minor tag in sexual category prohibited', () {
      expect(
        ehentaiGalleryFromMetadata(
          'https://e-hentai.org',
          meta(tags: const ['female:lolicon']),
        )!.prohibited,
        isTrue,
      );
    });

    test('next cursor parsed from listing html', () {
      expect(
        ehentaiNextCursor(
          '<a id="unext" href="https://e-hentai.org/?next=4401206">›</a>',
        ),
        4401206,
      );
      expect(ehentaiNextCursor('<p>none</p>'), isNull);
    });

    test('§260 forum Logged in + igneous detour detection', () {
      const Map<String, String> ipb = {
        'ipb_member_id': '123',
        'ipb_pass_hash': 'hash',
      };
      // Forum proof alone: ready for EH, not yet for EX.
      expect(
        ehentaiCaptureSessionReady(
          cookies: ipb,
          pageHtml: 'Logged in as: fox Log Out',
          pageUrl: 'https://forums.e-hentai.org/index.php',
          host: 'https://e-hentai.org',
        ),
        isTrue,
      );
      expect(
        ehentaiCaptureSessionReady(
          cookies: ipb,
          pageHtml: 'Logged in as: fox Log Out',
          pageUrl: 'https://forums.e-hentai.org/index.php',
          host: 'https://exhentai.org',
        ),
        isFalse,
      );
      expect(
        ehentaiCaptureNeedsExhentaiDetour(
          cookies: ipb,
          pageHtml: 'Logged in as: fox',
          pageUrl: 'https://forums.e-hentai.org/index.php',
          host: 'https://exhentai.org',
        ),
        isTrue,
      );
      // After detour: igneous + member + Home markers ready.
      expect(
        ehentaiCaptureSessionReady(
          cookies: {...ipb, 'igneous': 'realvalue'},
          pageHtml: 'Front Page Popular My Home Watched',
          pageUrl: 'https://exhentai.org/',
          host: 'https://exhentai.org',
        ),
        isTrue,
      );
      expect(
        ehentaiCaptureNeedsExhentaiDetour(
          cookies: {...ipb, 'igneous': 'realvalue'},
          pageHtml: 'Logged in as: fox',
          pageUrl: 'https://forums.e-hentai.org/',
          host: 'https://exhentai.org',
        ),
        isFalse,
      );
      // Sad panda never ready.
      expect(
        ehentaiCaptureSessionReady(
          cookies: {...ipb, 'igneous': 'realvalue'},
          pageHtml: 'sad panda',
          pageUrl: 'https://exhentai.org/',
          host: 'https://exhentai.org',
        ),
        isFalse,
      );
    });

    test('block uploader matches spaces/underscores locally', () {
      final Post post = ehentaiGalleryFromMetadata(
        'https://e-hentai.org',
        meta(),
      )!.toPost();
      expect(post.allTags, contains('user:some_uploader'));
      expect(post.isDeniedBy(['user:some_uploader']), isTrue);
      expect(post.isDeniedBy(['uploader:some_uploader']), isTrue);
      expect(post.isDeniedBy(['user:other']), isFalse);
    });
  });
}

class _ItakuAdapter implements HttpClientAdapter {
  _ItakuAdapter(this.respond);
  final Future<Map<String, dynamic>> Function(RequestOptions) respond;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final Map<String, dynamic> body = await respond(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
