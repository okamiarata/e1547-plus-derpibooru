import 'package:dio/dio.dart';
import 'package:e1547/studio/data/fanfic.dart';
import 'package:e1547/studio/data/flist_groups.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('F-List Groups', () {
    test('group/forum/thread inputs canonicalize, others refuse', () {
      expect(
        fListGroupUrlFromInput('Story Group'),
        'https://www.f-list.net/group.php?group=Story+Group',
      );
      expect(
        fListGroupUrlFromInput('https://f-list.net/forum.php?forum=7'),
        'https://www.f-list.net/forum.php?forum=7',
      );
      expect(
        parseFListThreadId('https://www.f-list.net/thread.php?thread=42'),
        '42',
      );
      expect(
        fListGroupUrlFromInput('https://example.com/group.php?group=x'),
        isNull,
      );
      final String feed = fListGroupsFeedUrl(
        'https://www.f-list.net/forum.php?forum=7',
      );
      expect(
        fListGroupsFeedPageUrl(feed),
        'https://www.f-list.net/forum.php?forum=7',
      );
    });

    test('groups index HAR shape parses ListedGroup rows', () {
      // HAR flist-groups-index 2026-12-10: group_browse.php,
      // 405 ListedGroup rows, no pagination.
      const String html = """
<h3>Joined groups</h3>
<select id="GroupJumpLabel"><option></option>
<option value="story group">Story Group</option></select>
<div id="BrowseGroupList">
<h3>F-List</h3>
<div class='ListedGroup ResultListing' rel='16186'>
 <table class='ListedGroupTable'><tr>
 <td class='ListedGroupAvatar'><a href='group.php?group=f-list'>
 <img src='https://static.f-list.net/images/groupavatar/f-list.png' class='GroupAvatar'/></a></td>
 <td class='ListedGroupDescription'><p><a href='group.php?group=f-list'>F-List</a><br/>
 <div class='FormattedBlock'>The official group.</div></p></td>
 <td class='ListedGroupStats Rounded LightPanel'>Owner: <a href='c/aniko'>Aniko</a><br/>
 Posts: 16186<br/>Members: 7293<br/>Last post: 2d ago<br/></td>
 </tr></table>
</div>
<h3>Other groups (500+ posts)</h3>
<div class='ListedGroup ResultListing' rel='900'>
 <table class='ListedGroupTable'><tr>
 <td class='ListedGroupAvatar'><a href='group.php?group=story group'>
 <img src='https://static.f-list.net/images/groupavatar/story group.png' class='GroupAvatar'/></a></td>
 <td class='ListedGroupDescription'><p><a href='group.php?group=story group'>Story Group</a><br/>
 <div class='FormattedBlock'>[b]Stories[/b] here.</div></p></td>
 <td class='ListedGroupStats Rounded LightPanel'>Posts: 900<br/>Members: 10<br/>Last post: 1d ago</td>
 </tr></table>
</div>
</div>
""";
      final List<FListGroupSummary> groups = parseFListGroupsIndex(html);
      expect(groups.map((group) => group.name), ['F-List', 'Story Group']);
      expect(groups.first.section, 'F-List');
      expect(groups.first.joined, isFalse);
      expect(
        groups.first.avatarUrl,
        'https://static.f-list.net/images/groupavatar/f-list.png',
      );
      expect(groups.first.stats, contains('Posts: 16186'));
      expect(groups.last.section, 'Other groups (500+ posts)');
      expect(groups.last.joined, isTrue);
      expect(groups.last.description, 'Stories here.');
      expect(
        groups.last.url,
        'https://www.f-list.net/group.php?group=story+group',
      );
      expect(fListGroupsIndexUrl, 'https://www.f-list.net/group_browse.php');
    });

    test('thread HAR shape parses posts without reply form', () {
      const String html = '''
<div id="GroupHeader">
 <a href="group.php?group=story+group"><img class="GroupAvatar"></a>
 <a href="group.php?group=story+group">Story Group</a> ::
 <a href="forum.php?forum=9">Stories</a>
 <h3><span id="Thread_Subject">A Tale</span></h3>
</div>
<div class="Thread_Navigation">
 <a href="thread.php?thread=42&offset=20">Next</a>
</div>
<div class="Thread_Post" id="Thread_Post100">
 <a href="c/Author One"><img class="Thread_Avatar" src="https://static.f-list.net/images/avatar/author one.png"></a>
 <a href="#post_100"></a> 1 Jan 2026, 10:00
 <a class="CharacterLink" href="c/Author One">Author One</a><br>
 <div class="FormattedBlock"><p>Once upon a time.</p></div>
</div>
<div class="Thread_Post" id="Thread_Post101">
 <a class="CharacterLink" href="c/Author One">Author One</a>
 <div class="FormattedBlock"><p>The end.</p></div>
</div>
<form><input name="csrf_token" value="never-read"></form>
''';
      final FListGroupThread thread = parseFListGroupThread(html, id: '42');
      expect(thread.title, 'A Tale');
      expect(thread.groupName, 'Story Group');
      expect(thread.forumName, 'Stories');
      expect(thread.nextOffset, 20);
      expect(thread.posts, hasLength(2));
      expect(thread.posts.first.author, 'Author One');
      expect(thread.posts.first.bodyText, 'Once upon a time.');

      final FanficStory story = fListThreadFanficStory(thread);
      expect(story.source, fListSource);
      expect(story.nsfw, isTrue);
      expect(story.chapters, hasLength(2));
      expect(story.chapters.first.hasText, isTrue);
      expect(isFanficImportInput(thread.url), isTrue);
    });

    test('group page lists discussions, forum page lists topics', () {
      // HAR 2026-12-10: group.php .GroupForum rows (General…),
      // forum.php .Forum_Thread rows, thread.php topic.
      const String groupHtml = '''
<div id="GroupHeader"><img class="GroupAvatar"><h3>Story Group</h3>
<div class="FormattedBlock">About.</div></div>
<div class="GroupForum">
 <div>917 posts in 148 threads<br/>Last post by
 <a class="CharacterLink" href="c/Some One">Some One</a><br/>in
 <a href="thread.php?thread=42&offset=20">A Tale [...]</a><br/>1d ago</div>
 <a href="forum.php?forum=9">General</a><br/>
 <div class="FormattedBlock">Just general chat.</div>
</div>
<div class="GroupForum">
 <div>10 posts in 2 threads<br/>in
 <a href="thread.php?thread=43">Another [...]</a></div>
 <a href="forum.php?forum=10">Stories</a><br/>
 <div class="FormattedBlock">Story threads.</div>
</div>
<a href="/forum.php?forum=1">Community Help Forum</a>
''';
      final FListGroupListing group = parseFListGroupListing(
        groupHtml,
        url: 'https://www.f-list.net/group.php?group=story+group',
      );
      expect(group.title, 'Story Group');
      expect(group.forums.map((forum) => forum.name), ['General', 'Stories']);
      expect(
        group.forums.first.url,
        'https://www.f-list.net/forum.php?forum=9',
      );
      expect(group.forums.first.description, 'Just general chat.');
      expect(group.forums.first.stats, '917 posts in 148 threads');
      // Last-post threads still feed a group subscription,
      // labelled by their discussion, truncation marker gone.
      expect(group.threads.map((thread) => thread.title), [
        'A Tale',
        'Another',
      ]);
      expect(group.threads.first.forumName, 'General');
      final groupItems = fListGroupFeedItems(
        group,
        feedUrl: 'flist-groups://x',
      );
      expect(groupItems.first.summary, 'General');

      const String forumHtml = '''
<div id="GroupHeader"><a href="group.php?group=story+group">
<img class="GroupAvatar"></a>
<a href="group.php?group=story+group">Story Group</a> -&gt; General
<h3>General</h3>Just general chat.</div>
<span id="Forum_LabelForum">Thread</span>
<div class="Forum_Thread Forum_ActiveThread ">
 <span class="Forum_ThreadPostCount">3</span><span class="Forum_LastPostInfo">1d, 21h ago</span>
 <a href="thread.php?thread=42">A Tale</a> by
 <a class="CharacterLink" href="c/Author One">Author One</a> 3mo ago
</div>
<div class="Forum_Thread ">
 <span class="Forum_ThreadPostCount">1</span>
 <a href="thread.php?thread=44">Hi</a> by
 <a class="CharacterLink" href="c/Author Two">Author Two</a> 1y ago
</div>
''';
      final DateTime now = DateTime(2026, 12, 11, 23, 24);
      final FListGroupListing forum = parseFListGroupListing(
        forumHtml,
        url: group.forums.first.url,
        now: now,
      );
      // Last-post info is the card date (phone: F-List
      // feed cards had no date at all).
      expect(
        forum.threads.first.published,
        now.subtract(const Duration(days: 1, hours: 21)),
      );
      expect(
        fListGroupFeedItems(forum, feedUrl: 'flist-groups://x').first.published,
        forum.threads.first.published,
      );
      expect(
        fListRelativeDate('8y, 9mo, 6d ago', now: now),
        now.subtract(const Duration(days: 8 * 365 + 9 * 30 + 6)),
      );
      expect(forum.title, 'Story Group — General');
      expect(forum.groupName, 'Story Group');
      expect(
        forum.groupUrl,
        'https://www.f-list.net/group.php?group=story+group',
      );
      expect(forum.forumName, 'General');
      expect(forum.forums, isEmpty);
      expect(forum.threads.map((thread) => thread.title), ['A Tale', 'Hi']);
    });

    test('listing threads become NSFW feed items', () {
      const String html = '''
<h3>Stories</h3>
<a href="thread.php?thread=42">A Tale</a>
<a href="thread.php?thread=42&offset=20">Next</a>
<a href="thread.php?thread=43">Another Tale</a>
''';
      final FListGroupListing listing = parseFListGroupListing(
        html,
        url: 'https://www.f-list.net/forum.php?forum=9',
      );
      expect(listing.threads.map((thread) => thread.id), ['42', '43']);
      final items = fListGroupFeedItems(listing, feedUrl: 'flist-groups://x');
      expect(items, hasLength(2));
      expect(items.every((item) => item.nsfw), isTrue);
      expect(items.every((item) => item.isExcerpt), isTrue);
      expect(items.first.content, isNot(contains('Open the thread')));
      expect(items.first.link, 'https://www.f-list.net/thread.php?thread=42');
    });

    test('thread feed item interprets posts, relative date, avatar', () async {
      const String html = """
<div id="GroupHeader">
 <a href="group.php?group=shrine+of+hermaphrodite">Shrine of Hermaphrodite</a> -&gt;
 <a href="forum.php?forum=1313">The Shrine Sanctum</a> -&gt;
 <span id="Thread_Subject">Of Inhuman Bondage (reserved for Ping Uinita)</span>
</div>
<div class="Thread_Post" id="Thread_Post900">
 <a href="#post_900"></a> Posted 8y, 9mo, 6d ago by
 <a class="CharacterLink" href="c/Mecreal">Mecreal</a>
 <img class="Thread_Avatar" src="/images/avatar/mecreal.png">
 <div class="FormattedBlock"><p>To anyone who would have seen my Master</p></div>
</div>
<form><textarea name="reply"></textarea></form>
""";
      final FListGroupThread thread = parseFListGroupThread(html, id: '181259');
      expect(thread.posts.single.dateText, '8y, 9mo, 6d ago');
      expect(
        thread.posts.single.avatarUrl,
        'https://www.f-list.net/images/avatar/mecreal.png',
      );
      final item = fListThreadFeedItem(
        thread,
        feedTitle: 'Shrine of Hermaphrodite — The Shrine Sanctum',
        feedUrl: 'flist-groups://feed?url=forum1313',
      );
      expect(item.isExcerpt, isFalse);
      expect(item.nsfw, isTrue);
      expect(item.link, 'https://www.f-list.net/thread.php?thread=181259');
      expect(item.content, contains('The Shrine Sanctum'));
      expect(item.content, contains('c/Mecreal'));
      expect(item.content, contains('8y, 9mo, 6d ago'));
      expect(item.content, contains('To anyone who would have seen'));
      expect(item.content, isNot(contains('Open the thread')));
      expect(item.content, isNot(contains('textarea')));

      final Dio dio = Dio();
      String? seenUrl;
      String? seenCookie;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            seenUrl = options.uri.toString();
            seenCookie = options.headers['Cookie'] as String?;
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data: html,
              ),
            );
          },
        ),
      );
      final fetched = await fetchFListThreadFeedItem(
        dio,
        'https://www.f-list.net/thread.php?thread=181259',
        headers: const {'Cookie': 'session=redacted', 'X-Other': 'no'},
      );
      dio.close();
      expect(seenUrl, 'https://www.f-list.net/thread.php?thread=181259');
      expect(seenCookie, 'session=redacted');
      expect(fetched.content, contains('To anyone'));
    });
  });
}
