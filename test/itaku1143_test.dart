import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1143 (Okami 2026-12-28 12:17 CST, PC): «Tambien en
/// itaku da error al dar like» — like write only replayed
/// the saved cookie; hidden live-session leg added.
void main() {
  test('hidden script reads state before toggling, no double-flip', () {
    final String add = itakuLikeHiddenScript(postId: 1421730, like: true);
    expect(add, contains('/api/galleries/images/1421730/'));
    expect(add, contains('/api/galleries/images/1421730/like/'));
    expect(add, contains('liked_by_you'));
    expect(add, contains("outcome = 'already'"));
    expect(add, contains("outcome = 'no-state'"));
    expect(add, contains('x-csrftoken'));
    final String remove = itakuLikeHiddenScript(
      postId: 1421730,
      like: false,
    );
    expect(remove, contains('current.liked_by_you === false'));
  });

  test('envelope parser never invents a synced heart', () {
    expect(itakuLikeHiddenOutcome('{"outcome":"ok","status":200}'), 'ok');
    expect(
      itakuLikeHiddenOutcome('{"outcome":"already","status":200}'),
      'already',
    );
    expect(
      itakuLikeHiddenOutcome('{"outcome":"no-state","status":401}'),
      'no-state',
    );
    expect(itakuLikeHiddenOutcome('error:status:403'), 'error');
    expect(itakuLikeHiddenOutcome(''), 'error');
    expect(
      itakuLikeHiddenOutcome('{"outcome":"yes","status":200}'),
      'error',
    );
  });
}
