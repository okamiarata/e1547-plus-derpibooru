import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
void main() {
  final String image = File('lib/post/widget/shared/image.dart').readAsStringSync();
  final String headers = File('lib/shared/data/media_headers.dart').readAsStringSync();
  test('§1153 enmienda: familia e621/e926 pelada como upstream', () {
    // Sin Referer/UA inventados §526: fallback null.
    expect(headers, contains('§1153 enmienda'));
    expect(headers, isNot(contains("fallback = host.endsWith('.e926.net')")));
  });
  test('§1153 enmienda: sin espejo primero ni caída al primer fallo', () {
    expect(image, isNot(contains("'outcome': 'mirror-fallback'")));
    expect(image, isNot(contains("'outcome': 'tier-fallback'")));
    final int own = image.indexOf('..._furAffinityThumbSizes(current),');
    final int mirror = image.indexOf('..._e926MirrorUrls(widget.post, widget.size),');
    expect(mirror, greaterThan(own));
  });
  test('§1153 enmienda: timeout familia 10s reintenta cuelgue ocasional', () {
    expect(image, contains('e926Static ? 10 : 15'));
  });
}
