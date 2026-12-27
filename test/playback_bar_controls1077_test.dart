import 'dart:io';

import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// §1077 (Okami 2026-12-26 11:28 CST PC, Anikoto):
/// «Ninguno de los controles de la barra de
/// reproducción funciona, ademas tiene duplicado el
/// boton de mute, uno a lado de la linea de
/// reproducción y otro arriba». A stale modal count
/// left the whole bar in IgnorePointer; an integrated
/// embed painted two mutes.
class _FakePopupRoute extends PopupRoute<void> {
  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => const SizedBox.shrink();

  @override
  Duration get transitionDuration => Duration.zero;
}

void main() {
  tearDown(() => modalMenuCount.value = 0);

  test('§1077 stale modal route pruned, count heals', () {
    final ModalMenuObserver observer = ModalMenuObserver();
    final _FakePopupRoute route = _FakePopupRoute();
    observer.didPush(route, null);
    expect(modalMenuCount.value, 1);
    // Never mounted on a live Navigator (disposed tab):
    // prune drops it instead of muting the bar forever.
    ModalMenuObserver.pruneStale();
    expect(modalMenuCount.value, 0);
  });

  test('§1077 one mute: row mute only without timeline', () {
    final String playlist = File(
      'lib/studio/widget/playlist.dart',
    ).readAsStringSync();
    expect(playlist, contains('if (embed && player == null)'));
    expect(playlist, contains('ModalMenuObserver.pruneStale()'));
    // §1077 hover: translucent white circle on controls.
    expect(playlist, contains('hoverColor: Colors.white24'));
    final String navigation = File(
      'lib/shared/widget/navigation.dart',
    ).readAsStringSync();
    expect(navigation, contains('static void pruneStale()'));
  });
}
