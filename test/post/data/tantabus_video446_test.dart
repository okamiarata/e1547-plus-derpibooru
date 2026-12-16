import 'package:e1547/shared/shared.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§446 Tantabus Video searches animated server-side', () {
    expect(isPhilomenaHost('https://tantabus.ai'), isTrue);
    expect(philomenaAnimatedTags('wolf', animated: true), 'wolf animated:true');
    expect(
      translateE621QueryToPhilomena(
        philomenaAnimatedTags('wolf', animated: true),
      ),
      'wolf,animated:true',
    );
    expect(
      philomenaAnimatedTags('wolf animated:true', animated: false),
      'wolf animated:false',
    );
    expect(philomenaAnimatedTags('wolf animated:true', animated: null), 'wolf');
  });
}
