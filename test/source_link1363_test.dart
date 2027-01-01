import 'dart:io';
import 'package:e1547/app/app.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('pixiv artist link parses as user on pixiv host', () {
    final l = const E621LinkParser().parse(
      'https://www.pixiv.net/users/37468629',
    );
    expect(l?.type, LinkType.user);
    expect(l?.host, 'https://www.pixiv.net');
  });
  test('cross-source links switch identity, inline opens in-app', () {
    final link = File('lib/app/data/link.dart').readAsStringSync();
    expect(link, contains('ensureIdentityForSourceLink'));
    expect(link, contains('openSourceLinkInApp'));
    expect(
      link,
      isNot(
        contains(
          '_isCurrentHost(context, result.host!)) {\n      return null;',
        ),
      ),
    );
    final inline = File(
      'lib/studio/widget/inline_links.dart',
    ).readAsStringSync();
    expect(inline, contains('openSourceLinkInApp(context, trimmed)'));
    for (final f in [
      'lib/markup/widget/text.dart',
      'lib/post/widget/detail/widget/sources.dart',
      'lib/topic/widget/philomena_markup.dart',
      'lib/tag/widget/philomena.dart',
    ]) {
      expect(
        File(f).readAsStringSync(),
        contains('openSourceLinkInApp'),
        reason: f,
      );
    }
  });
}
