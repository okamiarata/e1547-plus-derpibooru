import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1409 register link is the official Tumblr apps page', () {
    expect(tumblrOAuthRegisterAppUrl, 'https://www.tumblr.com/oauth/apps');
  });

  test('§1409 link button in form and Edit account section', () {
    final String form = File(
      'lib/identity/widget/form.dart',
    ).readAsStringSync();
    final String session = File(
      'lib/identity/widget/session.dart',
    ).readAsStringSync();
    expect(form, contains('tumblrOAuthRegisterAppUrl'));
    expect(session, contains('tumblrOAuthRegisterAppUrl'));
    expect(form, contains('Register your Tumblr app'));
    expect(session, contains('Register your Tumblr app'));
  });
}
