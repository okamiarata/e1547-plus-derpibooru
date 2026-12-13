import 'package:e1547/studio/data/fluffle.dart';
import 'package:flutter_test/flutter_test.dart';

/// §239: Fluffle exact/probable matches come before unlikely
/// ones, whatever their distance.
void main() {
  FluffleResult result(String id, String? match, double? distance) =>
      FluffleResult(
        id: id,
        platform: 'e621',
        url: 'https://e621.net/posts/$id',
        match: match,
        distance: distance,
      );

  test('exact, then probable, then unlikely; distance inside kind', () {
    final List<FluffleResult> sorted = sortFluffleResults([
      result('unlikely-close', 'unlikely', 0.01),
      result('probable-far', 'probable', 0.9),
      result('exact-far', 'exact', 0.8),
      result('exact-close', 'exact', 0.1),
      result('unknown', null, 0.0),
      result('probable-close', 'probable', 0.2),
    ]);
    expect(sorted.map((r) => r.id).toList(), [
      'exact-close',
      'exact-far',
      'probable-close',
      'probable-far',
      'unknown',
      'unlikely-close',
    ]);
  });
}
