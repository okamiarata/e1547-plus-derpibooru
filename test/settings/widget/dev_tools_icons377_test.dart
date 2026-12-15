import 'package:e1547/settings/widget/dev_tools.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§377 every Dev Tools field label maps to a distinct-ish icon', () {
    expect(devToolsFieldIcon('Exact host (no www)'), Icons.dns_outlined);
    expect(devToolsFieldIcon('Site name'), Icons.badge_outlined);
    expect(devToolsFieldIcon('JSON URL'), Icons.data_object_outlined);
    expect(devToolsFieldIcon('Login URL'), Icons.login_outlined);
    expect(devToolsFieldIcon('Like endpoint {id}'), Icons.favorite_outline);
    expect(devToolsFieldIcon('Unlike endpoint {id}'), Icons.favorite_border);
    expect(devToolsFieldIcon('API key header name'), Icons.key_outlined);
    expect(devToolsFieldIcon('PAT header name'), Icons.token_outlined);
    expect(devToolsFieldIcon('OAuth client ID'), Icons.fingerprint);
    expect(devToolsFieldIcon('OAuth token URL'), Icons.lock_outline);
    expect(
      devToolsFieldIcon('Follows endpoint {username}'),
      Icons.person_add_outlined,
    );
    expect(
      devToolsFieldIcon('Unfollow endpoint {artist}'),
      Icons.person_remove_outlined,
    );
    expect(devToolsFieldIcon('Section'), Icons.view_module_outlined);
    expect(devToolsFieldIcon('Import a spec'), Icons.file_upload_outlined);
    expect(devToolsFieldIcon('Something else'), Icons.edit_outlined);
  });
}
