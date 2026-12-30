import 'package:e1547/post/post.dart';
import 'package:e1547/post/widget/detail/widget/likes.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1198 hidden wish script posts site route with csrf', () {
    final String script = boothWishHiddenScript(42);
    expect(script, contains('/items/42/wish_list'));
    expect(script, contains('csrf-token'));
    expect(script, contains("credentials:'include'"));
    final ok = boothWishHiddenOutcome(
      '{"outcome":"ok","count":3,"wished":true}',
    );
    expect(ok.wished, isTrue);
    expect(ok.count, 3);
    expect(boothWishHiddenOutcome('nope').wished, isFalse);
  });

  test('§1198 heart supported and storage session ready', () {
    expect(supportsPostFavorite('booth.pm'), isTrue);
    expect(
      hasCustomHostSession({
        customHostWebStorageSessionHeader: '{"k":"v"}',
      }),
      isTrue,
    );
  });
}
