import 'package:dio/dio.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/studio/data/furaffinity_feed.dart';
import 'package:e1547/user/user.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§329 FurAffinity follows (HAR 2026-12-14)', () {
    test('watchlist parses artists, avatar, remove nonce, pages', () {
      final doc = furAffinityParseHtml('''
        <div class="pagination-links">Pages (9):
          <a href="/controls/buddylist/2/">2</a></div>
        <div class="flex-watchlist">
          <div class="flex-item-watchlist aligncenter">
            <div class="flex-item-watchlist-avatar">
              <a href="/user/-kiel-/" target="_blank">
                <img class="avatar" src="//a.furaffinity.net/1/-kiel-.gif" alt="-kiel-"/>
              </a>
            </div>
            <div class="flex-item-watchlist-controls">
              <span><a href="/user/-kiel-/" target="_blank">
                <span title=" -kiel- ">Kiel Bjorn</span></a></span>
              <a class="remove-link" href="/unwatch/-kiel-/?key=TESTKEY&from=usercp&page=1">
                <strong>[ Remove ]</strong></a>
            </div>
          </div>
          <div class="flex-item-watchlist aligncenter">
            <div class="flex-item-watchlist-avatar">
              <a href="/user/lofi/"><img src="//a.furaffinity.net/2/lofi.gif"/></a>
            </div>
            <div class="flex-item-watchlist-controls">
              <a href="/user/lofi/"><span>Loafy</span></a>
              <a class="remove-link" href="/unwatch/lofi/?key=TESTKEY2">Remove</a>
            </div>
          </div>
        </div>
      ''');
      final page = furAffinityWatchlistPage(
        doc,
        baseUrl: 'https://www.furaffinity.net',
      );
      expect(page.totalPages, 9);
      expect(page.watches, hasLength(2));
      expect(page.watches.first.username, '-kiel-');
      expect(page.watches.first.displayName, 'Kiel Bjorn');
      expect(
        page.watches.first.avatarUrl,
        'https://a.furaffinity.net/1/-kiel-.gif',
      );
      expect(page.watches.first.unwatchKey, 'TESTKEY');
    });

    test('profile watch action reads nonce, never constructs', () {
      final watching = furAffinityWatchAction(
        furAffinityParseHtml(
          '<a class="button" href="/unwatch/artist/?key=TESTKEY">-Watch</a>',
        ),
        username: 'artist',
        baseUrl: 'https://www.furaffinity.net',
      );
      expect(watching?.watching, isTrue);
      expect(watching?.key, 'TESTKEY');
      final notWatching = furAffinityWatchAction(
        furAffinityParseHtml(
          '<a class="button" href="/watch/artist/?key=TESTKEY">+Watch</a>',
        ),
        username: 'artist',
        baseUrl: 'https://www.furaffinity.net',
      );
      expect(notWatching?.watching, isFalse);
      expect(
        furAffinityWatchAction(
          furAffinityParseHtml('<p>login</p>'),
          username: 'artist',
          baseUrl: 'https://www.furaffinity.net',
        ),
        isNull,
      );
    });

    test('recent journals parse rows, rating, date; news skipped', () {
      final doc = furAffinityParseHtml('''
        <div class="news-block"><a href="/journal/999">News</a></div>
        <ul class="message-stream user-submitted-links">
          <li><div class="table">
            <div class="cell message-center-journal-checkbox">
              <input type="checkbox" name="journals[]" value="11471602"></div>
            <div class="cell user-submitted-links">
              <a href="/journal/11471602/">
                <em class="journal_subject"> Hello &lt;3 </em></a>
              (<span class="c-contentRating--general">G</span>)
              posted by <span><a href="/user/ninetht/">
                <span title=" ninetht ">NINEtht</span></a></span>
              <span class="popup_date" data-time="1797216016">3 hours ago</span>
            </div></div></li>
          <li><div class="table">
            <div class="cell user-submitted-links">
              <a href="/journal/11471575/">
                <em class="journal_subject">Adult notes</em></a>
              (<span class="c-contentRating--adult">A</span>)
              posted by <a href="/user/artist/"><span>Artist</span></a>
              <span class="popup_date" data-time="1797210000">x</span>
            </div></div></li>
        </ul>
      ''');
      final journals = furAffinityRecentJournalsPage(doc);
      expect(journals, hasLength(2));
      expect(journals.first.id, 11471602);
      expect(journals.first.title, 'Hello <3');
      expect(journals.first.displayName, 'NINEtht');
      expect(journals.first.rating, 's');
      expect(journals.last.rating, 'e');
      final item = furAffinityJournalToFeedItem(journals.last);
      expect(item.link, 'https://www.furaffinity.net/journal/11471575/');
      expect(item.nsfw, isTrue);
      expect(item.authorName, 'Artist');
    });

    test('Post Updates next window is Next 72, not Prev', () {
      final doc = furAffinityParseHtml('''
        <figure id="sid-100"><a href="/view/100/"><img src="//t.furaffinity.net/100@200-1.jpg"></a>
          <figcaption><a href="/view/100/">Title</a> by
          <a href="/user/artist/">artist</a></figcaption></figure>
        <a href="/msg/submissions/new~200@72/">Prev. 72</a>
        <a href="/msg/submissions/new~50@72/">Next 72</a>
      ''');
      final page = furAffinityListPage(
        doc,
        baseUrl: 'https://www.furaffinity.net',
      );
      expect(page.nextUrl, contains('new~50@72'));
    });

    test('§332 watch/unwatch POST multipart action/key/format json', () async {
      final List<RequestOptions> seen = [];
      final Dio dio = Dio(BaseOptions(baseUrl: 'https://www.furaffinity.net'));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            seen.add(options);
            if (options.method == 'GET') {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: '<a href="/watch/artist/?key=NONCE1">Watch</a>',
                ),
              );
            } else {
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {'success': true, 'is_watched': true},
                ),
              );
            }
          },
        ),
      );
      final UserClient client = UserClient(
        dio: dio,
        identity: const Identity(
          id: 1,
          host: 'https://www.furaffinity.net',
          username: 'tester',
          headers: {'Cookie': 'a=1; b=2'},
        ),
      );
      await client.setArtistFollow(
        const User(
          id: 0,
          name: 'artist',
          avatarId: null,
          about: null,
          stats: null,
        ),
        follow: true,
      );
      final RequestOptions post = seen.last;
      expect(post.method, 'POST');
      expect(post.uri.path, '/user/artist');
      expect(
        post.headers['Referer'],
        'https://www.furaffinity.net/user/artist/',
      );
      final FormData form = post.data as FormData;
      expect(
        {for (final MapEntry<String, String> f in form.fields) f.key: f.value},
        {'action': 'watch', 'key': 'NONCE1', 'format': 'json'},
      );
    });
  });
}
