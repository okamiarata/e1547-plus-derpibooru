import 'package:dio/dio.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('§340 FANBOX unfollow HAR 2026-12-14', () {
    const FanboxCreator creator = FanboxCreator(
      creatorId: 'someone',
      userId: '83942508',
      name: 'Someone',
      isFollowed: true,
    );

    test('unfollow POSTs follow.delete with creatorUserId', () async {
      final List<RequestOptions> seen = [];
      final Dio dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            seen.add(options);
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: options.uri.host == 'www.fanbox.cc'
                    ? '<script>{"csrfToken":"TESTCSRF"}</script>'
                    : '{"body":null}',
              ),
            );
          },
        ),
      );
      await unfollowFanboxCreator(
        creator,
        dio: dio,
        headers: const {'Cookie': 'PHPSESSID=p; FANBOXSESSID=f'},
      );
      final RequestOptions write = seen.last;
      expect(write.method, 'POST');
      expect(write.uri.host, 'api.fanbox.cc');
      expect(write.uri.path, '/follow.delete');
      expect(write.data, contains('"creatorUserId":"83942508"'));
      expect(write.headers['Cookie'], 'FANBOXSESSID=f');
      expect(write.headers['x-csrf-token'], 'TESTCSRF');
    });

    testWidgets('profile Following tap unfollows and flips back', (
      tester,
    ) async {
      FanboxCreator? unfollowed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: [
                FanboxProfileFollowButton(
                  creator: creator,
                  onUnfollow: (c) async => unfollowed = c,
                ),
              ],
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.how_to_reg), findsOneWidget);
      await tester.tap(find.byIcon(Icons.how_to_reg));
      await tester.pumpAndSettle();
      expect(unfollowed?.creatorId, 'someone');
      expect(find.byIcon(Icons.person_add), findsOneWidget);
    });
  });
}
