import 'package:e1547/app/data/drawer_mode.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/user/widget/drawer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

void main() {
  group('DrawerMode', () {
    test('feeds mode exists with the rss_feed icons', () {
      expect(DrawerMode.values, contains(DrawerMode.feeds));
      expect(DrawerMode.feeds.icon, Icons.rss_feed);
      expect(DrawerMode.feeds.outlinedIcon, Icons.rss_feed_outlined);
      expect(DrawerMode.feeds.label, 'Feeds');
    });

    test('active and inactive icons differ for every mode', () {
      for (final DrawerMode mode in DrawerMode.values) {
        expect(
          mode.icon,
          isNot(mode.outlinedIcon),
          reason: '$mode needs a filled icon and an outlined one',
        );
      }
    });

    test('every mode has a non-empty label', () {
      for (final DrawerMode mode in DrawerMode.values) {
        expect(mode.label, isNotEmpty);
      }
    });

    test('the four expected icons', () {
      expect(DrawerMode.viewer.icon, Icons.image);
      expect(DrawerMode.creator.icon, Icons.brush);
      expect(DrawerMode.characters.icon, Icons.pets);
      expect(DrawerMode.viewer.outlinedIcon, Icons.image_outlined);
      expect(DrawerMode.creator.outlinedIcon, Icons.brush_outlined);
      expect(DrawerMode.characters.outlinedIcon, Icons.pets_outlined);
    });
  });

  group('DrawerModeSwitcher', () {
    const Color primary = Color(0xFF123456);
    const Color onSurfaceVariant = Color(0xFF654321);

    late Settings settings;
    late RouterDrawerController controller;

    Future<void> show(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      settings = Settings(await SharedPreferences.getInstance());
      controller = RouterDrawerController(destinations: const []);
      await tester.pumpWidget(
        Provider<Settings>.value(
          value: settings,
          child: ChangeNotifierProvider<RouterDrawerController>.value(
            value: controller,
            child: MaterialApp(
              theme: ThemeData(
                colorScheme: const ColorScheme.light(
                  primary: primary,
                  onSurfaceVariant: onSurfaceVariant,
                ),
              ),
              home: const Scaffold(body: DrawerModeSwitcher()),
            ),
          ),
        ),
      );
      await tester.pump();
    }

    IconButton button(WidgetTester tester, String tooltip) => tester.widget(
      find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == tooltip,
      ),
    );

    IconData glyph(WidgetTester tester, String tooltip) => tester
        .widget<Icon>(
          find.descendant(
            of: find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == tooltip,
            ),
            matching: find.byType(Icon),
          ),
        )
        .icon!;

    Color? foreground(WidgetTester tester, String tooltip) =>
        button(tester, tooltip).style?.foregroundColor?.resolve({});

    Color? background(WidgetTester tester, String tooltip) =>
        button(tester, tooltip).style?.backgroundColor?.resolve({});

    testWidgets('the active mode icon takes the theme primary color', (
      tester,
    ) async {
      await show(tester);

      // Viewer is the default mode: filled glyph, colored with the
      // theme primary on a tint of it — one active color for all
      // modes, not a color per mode.
      expect(glyph(tester, 'Gallery / Manga / Series'), Icons.image);
      expect(foreground(tester, 'Gallery / Manga / Series'), primary);
      expect(background(tester, 'Gallery / Manga / Series'), primary.withValues(alpha: 0.16));
    });

    testWidgets('inactive modes are outlined in onSurfaceVariant', (
      tester,
    ) async {
      await show(tester);

      for (final (String tooltip, IconData outlined) in [
        ('Creator', Icons.brush_outlined),
        ('Fiction', Icons.pets_outlined),
        ('Feeds', Icons.rss_feed_outlined),
      ]) {
        expect(glyph(tester, tooltip), outlined);
        expect(foreground(tester, tooltip), onSurfaceVariant);
        expect(background(tester, tooltip), isNull);
      }
    });

    testWidgets('tapping a mode recolors it and uncolors the old one', (
      tester,
    ) async {
      await show(tester);

      await tester.tap(find.byTooltip('Feeds'));
      await tester.pump();

      expect(settings.drawerMode.value, DrawerMode.feeds);
      expect(glyph(tester, 'Feeds'), Icons.rss_feed);
      expect(foreground(tester, 'Feeds'), primary);
      expect(glyph(tester, 'Gallery / Manga / Series'), Icons.image_outlined);
      expect(foreground(tester, 'Gallery / Manga / Series'), onSurfaceVariant);
    });
  });
}
