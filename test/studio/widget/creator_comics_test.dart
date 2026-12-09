import 'package:e1547/studio/widget/creator_comics.dart';
import 'package:e1547/studio/widget/manual_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('v1 comic JSON migrates without losing pages or relations', () {
    final CreatorComic comic = CreatorComic.fromJson({
      'id': 'old',
      'title': 'Old Comic',
      'coverUrl': 'https://x/cover.jpg',
      'pages': [
        {'title': 'Page 1', 'imageUrl': 'https://x/1.jpg'},
        {'title': 'Page 2', 'postUrl': 'https://e621.net/posts/2'},
      ],
      'nsfw': true,
      'ai': false,
      'sourceKey': 'pool:x:1',
      'parentId': 'parent',
      'childIds': ['child'],
    });
    expect(comic.pages, hasLength(2));
    expect(comic.chapters, isEmpty);
    expect(comic.parentId, 'parent');
    expect(comic.childIds, ['child']);
    expect(comic.pageCount, 2);
    expect(comic.cover?.value, 'https://x/cover.jpg');
  });

  test('nested chapters roundtrip with covers pages marks', () {
    const CreatorComic comic = CreatorComic(
      id: 'c',
      title: 'Comic',
      coverFileName: 'cover.png',
      pages: [CreatorComicPage(title: 'Root', fileName: 'root.png')],
      chapters: [
        CreatorComicChapter(
          id: 'ch1',
          title: 'Chapter 1',
          coverPostUrl: 'https://e621.net/posts/9',
          nsfw: true,
          pages: [CreatorComicPage(title: 'P1', imageUrl: 'https://x/1.jpg')],
          children: [
            CreatorComicChapter(
              id: 'ch1a',
              title: 'Chapter 1.5',
              ai: true,
              pages: [CreatorComicPage(title: 'P2', fileName: 'p2.png')],
            ),
          ],
        ),
      ],
    );
    final CreatorComic back = CreatorComic.fromJson(comic.toJson());
    expect(back.coverFileName, 'cover.png');
    expect(back.pageCount, 3);
    final CreatorComicChapter chapter = back.chapters.single;
    expect(chapter.coverPostUrl, 'https://e621.net/posts/9');
    expect(chapter.nsfw, isTrue);
    expect(chapter.children.single.ai, isTrue);
    expect(chapter.children.single.pages.single.fileName, 'p2.png');
    expect(findCreatorChapter(back.chapters, 'ch1a')?.title, 'Chapter 1.5');
    expect(flattenCreatorChapters(back.chapters).map((e) => e.depth), [0, 1]);
  });

  test('chapter move is cycle-safe', () {
    const List<CreatorComicChapter> chapters = [
      CreatorComicChapter(
        id: 'a',
        title: 'A',
        children: [CreatorComicChapter(id: 'b', title: 'B')],
      ),
      CreatorComicChapter(id: 'c', title: 'C'),
    ];
    // Into own descendant: refused.
    expect(moveCreatorChapter(chapters, 'a', 'b'), isNull);
    expect(moveCreatorChapter(chapters, 'a', 'a'), isNull);
    // Under a sibling chapter: nested there.
    final List<CreatorComicChapter>? moved = moveCreatorChapter(
      chapters,
      'c',
      'b',
    );
    expect(findCreatorChapter(moved!, 'b')?.children.single.id, 'c');
    // Back to root.
    final List<CreatorComicChapter>? rooted = moveCreatorChapter(
      moved,
      'c',
      null,
    );
    expect(rooted!.map((c) => c.id), contains('c'));
    expect(removeCreatorChapter(chapters, 'a').map((c) => c.id), ['c']);
  });

  test('manual work link dedupes moves and unlinks', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await CreatorComicsStore.add(
      const CreatorComic(
        id: 'link-comic',
        title: 'Linked',
        chapters: [CreatorComicChapter(id: 'ch', title: 'Chapter')],
      ),
    );
    const CreatorComicPage page = CreatorComicPage(
      title: 'Work',
      imageUrl: 'https://x/work.jpg',
      manualWorkId: 42,
    );
    expect(CreatorComicPage.fromJson(page.toJson()).manualWorkId, 42);
    await CreatorComicsStore.applyLink(
      page,
      const ManualComicLinkOption(comicId: 'link-comic', label: 'Linked'),
    );
    await CreatorComicsStore.applyLink(
      page.copyWith(title: 'Work v2'),
      const ManualComicLinkOption(
        comicId: 'link-comic',
        chapterId: 'ch',
        label: 'Linked / Chapter',
      ),
    );
    CreatorComic comic = (await CreatorComicsStore.all()).single;
    expect(comic.pages, isEmpty);
    expect(comic.chapters.single.pages.single.title, 'Work v2');
    expect(comic.pageCount, 1);
    final options = await CreatorComicsStore.linkOptions(42);
    expect(options.where((o) => o.selected).single.chapterId, 'ch');
    await CreatorComicsStore.applyLink(page, null);
    comic = (await CreatorComicsStore.all()).single;
    expect(comic.pageCount, 0);
  });
}
