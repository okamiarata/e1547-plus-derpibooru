import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§164 creator item blocks round-trip with caption', () {
    for (final JournalBlockType type in [
      JournalBlockType.material,
      JournalBlockType.template,
      JournalBlockType.work,
      JournalBlockType.manual,
    ]) {
      final JournalBlock block = JournalBlock.creatorItem(
        type,
        7,
        caption: 'hola',
      );
      final JournalBlock back = journalBlocksFromJson(
        journalBlocksToJson([block]),
      ).single;
      expect(back.type, type);
      expect(back.creatorItemId, 7);
      expect(back.blockCaption, 'hola');
    }
  });

  test('§164 comic and folder blocks carry a caption', () {
    final List<JournalBlock> back = journalBlocksFromJson(
      journalBlocksToJson([
        JournalBlock.comic('c1', 'creator', caption: 'cap'),
        JournalBlock.folder('f1', 'artworks', caption: 'fold'),
      ]),
    );
    expect(back[0].blockCaption, 'cap');
    expect(back[1].blockCaption, 'fold');
  });

  test('§164 Add block menu labels cover Creator categories', () {
    final List<String> labels = JournalBlockType.values
        .map((type) => type.label)
        .toList();
    expect(
      labels,
      containsAll([
        'Material',
        'Custom Template',
        'Request / Project',
        'Published work',
        'Comic',
        'Reference',
      ]),
    );
  });
}
