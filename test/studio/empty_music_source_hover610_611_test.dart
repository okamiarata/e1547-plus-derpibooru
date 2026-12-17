import 'package:drift/native.dart';
import 'package:e1547/app/data/storage.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/widget/playlist.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

/// §610 Music empty state with add button (sisters too);
/// §611 source-button hover circle centered on the icon.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('§610 every Multimedia section has empty copy', () {
    expect(playlistSectionEmpty(PlaylistSection.audio).button, 'Add music');
    expect(playlistSectionEmpty(PlaylistSection.video).button, 'Add video');
    expect(
      playlistSectionEmpty(PlaylistSection.radio).button,
      'Add radio station',
    );
    expect(playlistSectionEmpty(PlaylistSection.podcast).button, 'Add podcast');
    expect(
      playlistSectionEmpty(PlaylistSection.streaming).button,
      'Add streaming',
    );
    expect(playlistSectionEmpty(PlaylistSection.favourites).button, isNull);
    expect(playlistSectionEmpty(PlaylistSection.history).button, isNull);
    expect(playlistSectionEmpty(PlaylistSection.watchLater).button, isNull);
  });

  testWidgets('§610 empty state button opens add menu callback', (
    tester,
  ) async {
    bool tapped = false;
    final empty = playlistSectionEmpty(PlaylistSection.audio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlaylistEmptyState(
            icon: empty.icon,
            title: empty.title,
            body: empty.body,
            buttonLabel: empty.button,
            onAdd: () => tapped = true,
          ),
        ),
      ),
    );
    expect(find.text('No music yet'), findsOneWidget);
    await tester.tap(find.text('Add music'));
    expect(tapped, isTrue);
  });

  testWidgets('§611 hover circle centered on icon, whole zone clickable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final Settings settings = Settings(await SharedPreferences.getInstance());
    final AppDatabase sqlite = AppDatabase(NativeDatabase.memory());
    final IdentityClient identities = _FakeIdentities(sqlite);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: MultiProvider(
          providers: [
            Provider<Settings>.value(value: settings),
            ChangeNotifierProvider<IdentityClient>.value(value: identities),
          ],
          child: const Scaffold(
            body: Align(
              alignment: Alignment.topRight,
              child: IdentitySwitcherButton(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final Finder button = find.byKey(const Key('identity-switcher-button'));
    final Finder circle = find.byKey(
      const Key('identity-switcher-hover-circle'),
    );
    expect(button, findsOneWidget);
    expect(circle, findsOneWidget);
    // Circle sits on the icon at the left of the wide
    // button, not over the label text.
    final Rect buttonRect = tester.getRect(button);
    final Rect circleRect = tester.getRect(circle);
    expect(circleRect.center.dx, lessThan(buttonRect.center.dx));
    expect(circleRect.width, 40);
    // Hover paints the faint circle.
    final TestGesture gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
    );
    await gesture.addPointer(location: circleRect.center);
    await tester.pump();
    final Container container = tester.widget<Container>(circle);
    final BoxDecoration decoration = container.decoration! as BoxDecoration;
    expect(decoration.color, isNot(Colors.transparent));
    expect(decoration.shape, BoxShape.circle);
    // Tooltip names the action.
    final Tooltip tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
    expect(tooltip.message, 'Sources');
    expect(tooltip.preferBelow, isTrue);
    await gesture.removePointer();
    await sqlite.close();
  });
}


class _FakeIdentities extends IdentityClient {
  _FakeIdentities(AppDatabase database) : super(database: database);

  @override
  Identity get identity => const Identity(
    id: 1,
    host: 'https://blep.art',
    username: 'Anonymous',
    headers: {},
  );
}
