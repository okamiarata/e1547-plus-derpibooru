import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

/// §774 Picarto Categories «without cards».
void main() {
  test('§774 folders group online categories with counts', () {
    const source = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv',
    );
    StreamingEntry live(String category) => StreamingEntry(
      title: 't',
      url: 'https://picarto.tv/x',
      category: category,
      isLive: true,
    );
    final folders = picartoCategoryFolders(
      [live('Creative'), live('Creative'), live('Gaming'), live('')],
      source,
    );
    expect(folders, hasLength(2));
    expect(folders.first.title, 'Creative');
    expect(folders.first.category, '2 live');
    expect(folders.first.url, contains('category_name=Creative'));
  });
  test('§774 clip rows parse from channel videos', () {
    const source = StreamingSource(
      name: 'Picarto',
      kind: StreamingSourceKind.picarto,
      baseUrl: 'https://picarto.tv',
    );
    final clips = picartoClipEntries(
      {
        'videos': [
          {'title': 'Clip uno', 'thumbnail': 'https://x/y.jpg'},
        ],
      },
      source,
      'canal',
    );
    expect(clips.single.title, 'Clip uno');
    expect(clips.single.author, 'canal');
  });
}
