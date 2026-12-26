import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1017 blep is danbooru family, tantabus is philomena', () {
    expect(isDanbooruUploadHost('https://blep.art'), isTrue);
    expect(isPhilomenaHost('https://blep.art'), isFalse);
    expect(isPhilomenaHost('https://tantabus.ai'), isTrue);
    expect(isDanbooruUploadHost('https://tantabus.ai'), isFalse);
  });

  test('§1017 both AI boorus get browser agent branch', () {
    expect(isAiSourceHost('https://blep.art'), isTrue);
    expect(isAiSourceHost('https://tantabus.ai'), isTrue);
    expect(isAiSourceHost('https://e621.net'), isFalse);
    expect(isAiSourceHost('https://derpibooru.org'), isFalse);
  });

  test('§1017 tantabus everything filter id kept', () {
    expect(philomenaFilterIdForHost('https://tantabus.ai'), 2);
    expect(philomenaFilterIdForHost('https://blep.art'), isNull);
  });
}
