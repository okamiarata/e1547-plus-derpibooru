import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:e1547/identity/widget/input.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §758 Inkbunny sign-in (wiki.inkbunny.net/wiki/API):
/// no API key, referral codes are invites; username +
/// password with Enable API Access, only the sid stored.
class _FakeInkbunny implements HttpClientAdapter {
  _FakeInkbunny(this.handler);

  final Map<String, dynamic> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode(handler(options)),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Dio _dio(_FakeInkbunny fake) => Dio()..httpClientAdapter = fake;

void main() {
  test('§758 password login mints sid/user id, guest stays guest', () async {
    final _FakeInkbunny fake = _FakeInkbunny((options) {
      if (options.path.endsWith('api_login.php')) {
        final Map data = options.data as Map;
        if (data['username'] == 'guest') {
          return {'sid': 'guest-sid', 'user_id': '0'};
        }
        expect(data['username'], 'fox');
        expect(data['password'], 'my pass phrase');
        return {'sid': 'real-sid', 'user_id': '42', 'ratingsmask': '11111'};
      }
      if (options.path.endsWith('api_userrating.php')) {
        return {'sid': 'guest-sid'};
      }
      return {'results_count_all': '0'};
    });

    final InkbunnySession signed = InkbunnySession(
      _dio(fake),
      username: 'fox',
      password: 'my pass phrase',
    );
    expect(signed.signedIn, isTrue);
    final login = await signed.loginWithPassword();
    expect(login.sid, 'real-sid');
    expect(login.userId, 42);
    expect(login.ratingsMask, '11111');
    // Signed session never widens its own rating mask.
    expect(
      fake.requests.where((r) => r.path.contains('api_userrating')),
      isEmpty,
    );

    // Stored sid alone is signed in; username alone is not.
    expect(InkbunnySession(Dio(), username: 'fox', sid: 's').signedIn, isTrue);
    expect(InkbunnySession(Dio(), username: 'fox').signedIn, isFalse);
    expect(InkbunnySession(Dio()).signedIn, isFalse);
    expect(inkbunnySidFromHeaders(const {inkbunnySidHeader: ' abc '}), 'abc');
    expect(inkbunnySidFromHeaders(const {inkbunnyApiKeyHeader: 'x'}), isNull);

    final InkbunnySession guest = InkbunnySession(_dio(fake));
    await guest.call('api_search.php');
    expect(
      fake.requests.where((r) => r.path.contains('api_userrating')),
      hasLength(1),
    );
  });

  test('§758 refused login names password + Enable API Access', () async {
    final _FakeInkbunny fake = _FakeInkbunny(
      (_) => {'error_code': '0', 'error_message': 'Invalid login'},
    );
    final InkbunnySession session = InkbunnySession(
      _dio(fake),
      username: 'fox',
      password: 'wrong',
    );
    await expectLater(
      session.loginWithPassword(),
      throwsA(
        isA<InkbunnyException>().having(
          (e) => e.message,
          'message',
          allOf(contains('Enable API Access'), contains('no API key')),
        ),
      ),
    );
  });

  test('§758 expired stored sid asks sign-in again, never guest', () async {
    int logins = 0;
    final _FakeInkbunny fake = _FakeInkbunny((options) {
      if (options.path.endsWith('api_login.php')) {
        logins++;
        return {'sid': 'guest-sid'};
      }
      return {'error_code': '2', 'error_message': 'Session expired'};
    });
    final InkbunnySession session = InkbunnySession(
      _dio(fake),
      username: 'fox',
      sid: 'old-sid',
      userId: 42,
    );
    await expectLater(
      session.call('api_search.php'),
      throwsA(
        isA<InkbunnyException>().having(
          (e) => e.message,
          'message',
          contains('Enable API Access'),
        ),
      ),
    );
    expect(logins, 0);
  });

  test('§758 logout calls api_logout with the sid', () async {
    final _FakeInkbunny fake = _FakeInkbunny((_) => {'sid': 'x'});
    await InkbunnySession(_dio(fake), username: 'fox', sid: 'old').logout();
    expect(fake.requests.single.path, contains('api_logout.php'));
    expect(fake.requests.single.queryParameters['sid'], 'old');
  });

  testWidgets('§758 field is Password, spaces allowed, no key shape', (
    tester,
  ) async {
    final GlobalKey<FormState> key = GlobalKey<FormState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            key: key,
            child: ApikeyFormField(
              controller: TextEditingController(),
              inkbunny: true,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Password'), findsOneWidget);
    expect(find.textContaining('Enable API Access'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'my pass phrase');
    expect(key.currentState!.validate(), isTrue);
    await tester.enterText(find.byType(TextFormField), '');
    expect(key.currentState!.validate(), isFalse);
    await tester.pump();
    expect(find.textContaining('Inkbunny password'), findsOneWidget);
  });
}
