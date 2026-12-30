import 'package:e1547/shared/shared.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1216 async script result error is bridge-pending', () {
    expect(
      isAsyncScriptResultError(
        PlatformException(
          code: 'javascript_error',
          message: 'Unsupported result type',
        ),
      ),
      isTrue,
    );
    expect(
      isAsyncScriptResultError(
        PlatformException(code: 'javascript_error', message: 'SyntaxError'),
      ),
      isFalse,
    );
    expect(isAsyncScriptResultError(StateError('closed')), isFalse);
  });
}
