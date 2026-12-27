import 'package:flutter/material.dart';

extension DesktopTargetPlatform on ThemeData {
  bool get isDesktop {
    return [
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.windows,
    ].contains(platform);
  }
}

/// §1081 (Okami 2026-12-26 12:08 CST): «Esta ventana
/// no se podra usar en telefono, solo en tablet y pc,
/// osea solo en plataformas donde esta habilitado el
/// sistema de pestañas y ventanas». One shared gate
/// for the whole tabs/windows system (workspace tabs,
/// split view, the §1080 new tab page): the available
/// width reaches the breakpoint AND the form factor
/// is tablet or PC. Width alone let a wide phone in
/// landscape in; the shortest side tells a phone
/// (< 600) from a tablet however it is rotated, and
/// a desktop window counts as PC at any height. A
/// tablet in portrait or a narrow PC window stays
/// below the breakpoint, so the system — and the new
/// tab page with it — stays off there exactly as
/// before, and turning/widening brings it back.
const double tabsWindowsBreakpoint = 1024;
const double tabletShortestSide = 600;

bool tabsWindowsEnabled({
  required double width,
  required Size screenSize,
  required bool isDesktop,
}) =>
    width >= tabsWindowsBreakpoint &&
    (isDesktop || screenSize.shortestSide >= tabletShortestSide);

/// [width] is the available width when it differs
/// from the window's (a layout constraint); the form
/// factor always reads the window size.
bool tabsWindowsEnabledForContext(BuildContext context, {double? width}) {
  final Size screenSize = MediaQuery.sizeOf(context);
  return tabsWindowsEnabled(
    width: width ?? screenSize.width,
    screenSize: screenSize,
    isDesktop: Theme.of(context).isDesktop,
  );
}
