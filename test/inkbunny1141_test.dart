import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1141 (Okami 2026-12-28 11:42 CST, PC): «Inkbunny da
/// error al dar like» — fav write only replayed the
/// saved cookie; hidden live-session leg added.
void main() {
  test('hidden script is a set operation, token stays in page', () {
    final String add = inkbunnyFavoriteHiddenScript(
      submissionId: 4012050,
      favorite: true,
    );
    expect(add, contains("form.set('add', 'true')"));
    expect(add, contains("form.set('stars', '3')"));
    expect(add, contains("form.set('submission_id', '4012050')"));
    expect(add, contains('/submissionfav_process.php'));
    expect(add, contains("outcome = 'already'"));
    expect(add, contains("outcome = 'no-widget'"));
    final String remove = inkbunnyFavoriteHiddenScript(
      submissionId: 4012050,
      favorite: false,
    );
    expect(remove, contains("form.set('remove', 'true')"));
    expect(remove, contains("form.set('add', '')"));
  });

  test('envelope parser never invents a synced heart', () {
    expect(
      inkbunnyFavoriteHiddenOutcome('{"outcome":"ok","status":200}'),
      'ok',
    );
    expect(
      inkbunnyFavoriteHiddenOutcome('{"outcome":"already","status":0}'),
      'already',
    );
    expect(
      inkbunnyFavoriteHiddenOutcome('{"outcome":"no-widget","status":0}'),
      'no-widget',
    );
    expect(inkbunnyFavoriteHiddenOutcome('error:status:403'), 'error');
    expect(inkbunnyFavoriteHiddenOutcome(''), 'error');
    expect(
      inkbunnyFavoriteHiddenOutcome('{"outcome":"yes","status":200}'),
      'error',
    );
  });
}
