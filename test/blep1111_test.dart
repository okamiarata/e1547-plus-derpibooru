import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('§1111 first own-source activation keeps the tab Navigator mounted', () {
    // Okami 2026-12-27 02:47 CST: «Con blep ni
    // siquiera se hace la busqueda, solo me lleva a
    // search». New-tab search on a source the tab was
    // not on yet activates it in PanelSourceScope;
    // its spinner replaced the child, unmounting the
    // tab Navigator and disposing the pushed results
    // page, so the remount reopened '/search' with
    // no query.
    final String split = File(
      'lib/app/widget/split_view.dart',
    ).readAsStringSync();
    expect(split, contains('§1111'));
    // Spinner overlays the mounted child, never
    // replaces it while the first bundle activates.
    final int stack = split.indexOf('return Stack(');
    final int child = split.indexOf('widget.child,', stack);
    final int spinner = split.indexOf(
      'CircularProgressIndicator',
      stack,
    );
    expect(stack, greaterThan(-1));
    expect(child, greaterThan(stack));
    expect(spinner, greaterThan(child));
    expect(
      split,
      isNot(
        contains(
          'return const Scaffold(body: Center(child: CircularProgressIndicator()));',
        ),
      ),
    );
    // New-tab search still pushes the shared results
    // page carrying the typed query (§1080).
    final String newTab = File(
      'lib/app/widget/new_tab.dart',
    ).readAsStringSync();
    expect(newTab, contains('PostsPage(params: PostParams(tags: query))'));
    expect(newTab, contains('activateIdentityForPanel(context, effective.id)'));
  });
}
