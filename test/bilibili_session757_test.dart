import 'package:e1547/shared/data/custom_hosts.dart';
import 'package:flutter_test/flutter_test.dart';

/// §757 (Okami 2026-12-19 23:35 CST): Bilibili sign-in
/// with the session already started (avatar visible)
/// never lit the checkmark. Account cookies
/// SESSDATA + DedeUserID/bili_jct on a bilibili.com
/// page off the passport login are the proof; guest
/// buvid3/b_nut/_uuid never light it (§728 intact).
void main() {
  test('§757 Bilibili session proof lights, guest does not', () {
    expect(
      customHostCaptureSessionReady(
        cookies: const {
          'SESSDATA': 'x',
          'DedeUserID': '123',
          'bili_jct': 'y',
          'buvid3': 'z',
        },
        pageHtml: '<html>首页 番剧 国创 下载 App</html>',
        pageUrl: 'https://m.bilibili.com/',
        host: 'www.bilibili.com',
      ),
      isTrue,
    );
    expect(
      customHostCaptureSessionReady(
        cookies: const {'SESSDATA': 'x', 'bili_jct': 'y'},
        pageHtml: '<html>首页</html>',
        pageUrl: 'https://www.bilibili.com/',
        host: 'www.bilibili.com',
      ),
      isTrue,
    );
    // Guest cookies only: never lights.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'buvid3': 'x', 'b_nut': 'y', '_uuid': 'z'},
        pageHtml: '<html>首页 登录</html>',
        pageUrl: 'https://m.bilibili.com/',
        host: 'www.bilibili.com',
      ),
      isFalse,
    );
    // SESSDATA alone is not the family proof.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'SESSDATA': 'x', 'buvid3': 'z'},
        pageHtml: '<html>首页</html>',
        pageUrl: 'https://m.bilibili.com/',
        host: 'www.bilibili.com',
      ),
      isFalse,
    );
    // On the passport login form: never lights.
    expect(
      customHostCaptureSessionReady(
        cookies: const {'SESSDATA': 'x', 'DedeUserID': '123'},
        pageHtml: '<input type="password">',
        pageUrl: 'https://passport.bilibili.com/login',
        host: 'www.bilibili.com',
      ),
      isFalse,
    );
  });

  test('§757 stored Bilibili session counts as signed in', () {
    expect(
      hasCustomHostSession(const {'Cookie': 'SESSDATA=x; DedeUserID=123'}),
      isTrue,
    );
    expect(
      hasCustomHostSession(const {'Cookie': 'buvid3=x; b_nut=y'}),
      isFalse,
    );
  });
}
