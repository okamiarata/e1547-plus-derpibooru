import 'dart:io';

import 'package:e1547/post/post.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const String mhg = 'https://myhentaigallery.com';
  const String mmg = 'https://mymangagallery.com';

  test('§1051 MMG labelled panel: categories/artist/parody/group', () {
    final detail = parseMyGalleryDetail(
      '''
      <h1>Stella-Chan Benki Saimin Aji</h1>
      <div><span>Categories:</span>
        <a href="/search?tags%5B0%5D=1">Ahegao</a>
        <a href="/search?tags%5B0%5D=2">Anal</a>
        <a href="/search?tags%5B0%5D=3">Mind Control | Hypnosis</a>
      </div>
      <div><span>Artists:</span>
        <a href="/search?tags%5B0%5D=4">Ankoku Emu Shougun</a>
      </div>
      <div><span>Parodies:</span></div>
      <div><a href="/search?tags%5B0%5D=5">Chivalry Of A Failed Knight | Rakudai Kishi No Cavalry</a></div>
      <div><span>Groups:</span>
        <a href="/search?tags%5B0%5D=6">Doujinshi | Manga</a>
      </div>
      <div><span>Pages:</span> 15</div>
      <img src="https://img.myhentaicomics.com/mmg/images/Stella/thumbnail/001.jpg">
      <img src="https://img.myhentaicomics.com/mmg/images/Stella/thumbnail/002.jpg">
      ''',
      mmg,
      815,
    );
    expect(detail.post.tags['general'], containsAll(['ahegao', 'anal']));
    expect(detail.post.tags['artist'], ['ankoku_emu_shougun']);
    expect(detail.post.tags['copyright']!.single, contains('chivalry'));
    expect(detail.post.tags['contributor'], ['doujinshi_manga']);
    // Pages inherit the full tag map, not just general.
    expect(detail.pages.first.tags['artist'], ['ankoku_emu_shougun']);
    expect(detail.post.uploaderName, 'ankoku_emu_shougun');
    expect(detail.pages.first.uploaderName, 'ankoku_emu_shougun');
  });

  test('§1051 MHG incomplete: artist/group join categories', () {
    // Okami 2026-12-25 21:50 CST: only
    // futanari/shemale/dickgirl showed; Artists and
    // Groups from the site panel were missing.
    final Map<String, List<String>> tags = parseMyGalleryDetailTags('''
      <div>Categories: <span class="chip">Futanari</span>
        <span class="chip">Shemale</span>
        <span class="chip">Dickgirl</span></div>
      <div>Artists: <span class="chip">Some Artist</span></div>
      <div>Groups: <span class="chip">Some Group</span></div>
      ''', mhg);
    expect(tags['general'], containsAll(['futanari', 'shemale', 'dickgirl']));
    expect(tags['artist'], ['some_artist']);
    expect(tags['contributor'], ['some_group']);
  });

  test('§1051 click sends tag:, prohibited stays for block', () {
    expect(
      myGalleryTagSearchTag('general', 'mind_control'),
      'tag:mind_control',
    );
    expect(
      myGalleryTagSearchTag('artist', 'ankoku_emu_shougun'),
      'tag:ankoku_emu_shougun',
    );
    final Map<String, List<String>> tags = parseMyGalleryDetailTags(
      '<div><span>Categories:</span><a href="/x">Loli</a></div>',
      mmg,
    );
    expect(tags['general'], contains('loli'));
    final String widget = File(
      'lib/post/widget/detail/widget/tags.dart',
    ).readAsStringSync();
    expect(widget, contains('myGalleryTagSearchTag(entry.key, tag)'));
  });
}
