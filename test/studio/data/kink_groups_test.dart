import 'package:e1547/studio/data/kink_compatibility.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('kinks parse into Fave/Yes/Maybe/No tag groups (§112)', () {
    final Map<String, List<String>> groups = parseKinkGroups(
      'Fave: Hugging, Cuddling\n'
      'Yes: Kissing\n'
      'Maybe: Biting\n'
      'No: Gore\n'
      'plain manual kink',
    );
    expect(groups['Fave'], ['Hugging', 'Cuddling']);
    expect(groups['Yes'], ['Kissing']);
    expect(groups['Maybe'], ['Biting']);
    expect(groups['No'], ['Gore']);
    expect(groups['Fetishes'], ['plain manual kink']);
    // Round-trip through the stored text form.
    expect(parseKinkGroups(formatKinkGroups(groups)), groups);
  });

  test('a kink repeated across levels keeps the strongest group', () {
    final Map<String, List<String>> groups = parseKinkGroups(
      'Fave: Hugging\nNo: hugging, Gore',
    );
    expect(groups['Fave'], ['Hugging']);
    expect(groups['No'], ['Gore']);
  });
}
