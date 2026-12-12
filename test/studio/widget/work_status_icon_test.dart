import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§159 every work status has its own icon', () {
    final List<IconData> icons = [
      for (final StudioWorkStatus status in StudioWorkStatus.values)
        studioWorkStatusIcon(status),
    ];
    expect(icons.toSet(), hasLength(StudioWorkStatus.values.length));
    expect(studioWorkStatusIcon(StudioWorkStatus.pending), Icons.schedule);
    expect(
      studioWorkStatusIcon(StudioWorkStatus.inProgress),
      Icons.construction,
    );
    expect(
      studioWorkStatusIcon(StudioWorkStatus.done),
      Icons.check_circle_outline,
    );
    expect(
      studioWorkStatusIcon(StudioWorkStatus.delivered),
      Icons.local_shipping_outlined,
    );
    expect(studioWorkStatusIcon(StudioWorkStatus.published), Icons.publish);
  });
}
