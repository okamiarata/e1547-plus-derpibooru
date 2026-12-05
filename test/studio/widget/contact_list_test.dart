import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// The Contact List page: the grid with the category filter
/// chips, the add dialog with several methods per contact, and
/// the profile-style detail page. No live reads: contacts are
/// inserted straight into the in-memory database, images are
/// never loaded, and tapping a method is not covered here (it
/// would open the mail app / dialer / browser).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late ContactRepository repository;
  late int okamiCharacterId;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    repository = ContactRepository(database: env.sqlite);
    okamiCharacterId = await CharacterRepository(
      database: env.sqlite,
    ).insert(StudioCharacter(name: 'Okami Arata', type: CharacterType.fursona));
    await repository.insert(
      Contact(
        name: 'Juno',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.social,
            network: 'Telegram',
            value: '@junolobita',
          ),
          ContactMethodEntry(
            type: ContactMethod.email,
            value: 'juno@example.com',
          ),
        ],
        category: ContactCategory.partner,
      ),
    );
    await repository.insert(
      Contact(
        name: 'Haida',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.phone,
            value: '+52 55 1234 5678',
          ),
        ],
        category: ContactCategory.client,
      ),
    );
    await repository.insert(
      Contact(
        name: 'Legoshi',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.social,
            network: 'Discord',
            value: 'legoshi',
          ),
        ],
      ),
    );
    // Juno's fursona is linked to her contact, for the detail
    // and editor tests below.
    final Contact juno = (await repository.all()).singleWhere(
      (contact) => contact.name == 'Juno',
    );
    await repository.update(juno.copyWith(characterIds: [okamiCharacterId]));
  });

  tearDownAll(() async {
    await env.dispose();
  });

  Widget wrap(Widget page) => env.app(
    page,
    providers: [
      Provider<AppStorage>.value(value: storage),
      ChangeNotifierProvider<RouterDrawerController>.value(
        value: RouterDrawerController(destinations: const []),
      ),
    ],
  );

  Future<void> pumpList(WidgetTester tester) async {
    await tester.pumpWidget(wrap(const ContactListPage()));
    await env.settle(tester, animating: true);
  }

  /// Scrolls the contact grid until [target] is built and
  /// visible: the grid is lazy, so a second-row card is not
  /// built at all until scrolled to — a plain finder (even
  /// skipOffstage: false) cannot see it.
  Future<void> scrollToCard(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      500,
      scrollable: find.descendant(
        of: find.byType(GridView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('All shows every contact with its first method', (tester) async {
    await pumpList(tester);
    expect(find.text('Juno'), findsOneWidget);
    expect(find.text('Haida'), findsOneWidget);
    // Juno has two methods: the card shows the first and the count.
    expect(find.text('Telegram • @junolobita · +1 more'), findsOneWidget);
    // The third card sits on the grid's second row, below the
    // fold of the 600px test surface, and the lazy grid only
    // builds it once scrolled to.
    await scrollToCard(tester, find.text('Legoshi'));
    expect(find.text('Legoshi'), findsOneWidget);
  });

  testWidgets('Partner shows only the partner contact', (tester) async {
    await pumpList(tester);
    // The chip, not Juno's card category text (also "Partner").
    await tester.tap(find.widgetWithText(ChoiceChip, 'Partner'));
    await env.settle(tester, animating: true);
    expect(find.text('Juno'), findsOneWidget);
    expect(find.text('Haida'), findsNothing);
    expect(find.text('Legoshi'), findsNothing);
  });

  testWidgets('the add dialog saves a contact with two methods', (
    tester,
  ) async {
    await pumpList(tester);
    await tester.tap(find.byTooltip('Add a contact'));
    await env.settle(tester, animating: true);

    // The name field is the dialog's first text field.
    await tester.enterText(find.byType(TextField).first, 'Collot');

    // First method: a Telegram handle. The dialog is taller
    // than the 600px test surface, so its lower buttons start
    // off-screen: scroll them into view before tapping.
    await tester.ensureVisible(find.text('Add method'));
    await tester.tap(find.text('Add method'));
    await env.settle(tester, animating: true);
    await tester.enterText(find.byType(TextField).last, '@collot');
    await tester.tap(find.text('Save').last);
    await env.settle(tester, animating: true);

    // Second method: an email address.
    await tester.ensureVisible(find.text('Add method'));
    await tester.tap(find.text('Add method'));
    await env.settle(tester, animating: true);
    await tester.tap(find.byType(DropdownButtonFormField<ContactMethod>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Email').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'collot@example.com');
    await tester.tap(find.text('Save').last);
    await env.settle(tester, animating: true);

    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);

    // The new card sits on the grid's second row, below the
    // fold of the 600px test surface: scroll it into view (the
    // lazy grid has not built it yet).
    await scrollToCard(tester, find.text('Collot'));
    expect(find.text('Collot'), findsOneWidget);
    expect(find.text('@collot · +1 more'), findsOneWidget);
    final List<Contact> saved = await repository.all();
    final Contact collot = saved.singleWhere(
      (contact) => contact.name == 'Collot',
    );
    expect(collot.methods.length, 2);
    expect(collot.methods[0].type, ContactMethod.social);
    expect(collot.methods[1].type, ContactMethod.email);
  });

  testWidgets('tapping a card opens the detail with avatar and methods', (
    tester,
  ) async {
    await pumpList(tester);
    await scrollToCard(tester, find.text('Juno'));
    await tester.tap(find.text('Juno'));
    await env.settle(tester, animating: true);

    // The detail page: the avatar, the name, and every method.
    expect(find.byType(ContactAvatar), findsWidgets);
    expect(find.text('Ways to reach them'), findsOneWidget);
    expect(find.text('Telegram • @junolobita'), findsOneWidget);
    expect(find.text('juno@example.com'), findsOneWidget);
    // The resolvable handle opens its profile; the email opens
    // the mail app — both rows show the open icon.
    expect(find.byIcon(Icons.open_in_new), findsNWidgets(2));
  });

  testWidgets('a handle that cannot be resolved shows the copy icon', (
    tester,
  ) async {
    await pumpList(tester);
    // The card sits on the second row: the lazy grid only
    // builds it once scrolled to.
    await scrollToCard(tester, find.text('Legoshi'));
    await tester.tap(find.text('Legoshi'));
    await env.settle(tester, animating: true);

    expect(find.text('Ways to reach them'), findsOneWidget);
    expect(find.text('Discord • @legoshi'), findsOneWidget);
    expect(find.text('Social • copies the handle'), findsOneWidget);
    expect(find.byIcon(Icons.copy_all), findsOneWidget);
  });

  testWidgets('the detail shows the linked characters', (tester) async {
    await pumpList(tester);
    await scrollToCard(tester, find.text('Juno'));
    await tester.tap(find.text('Juno'));
    await env.settle(tester, animating: true);

    // The Characters section sits below the methods on the
    // 600px test surface: it exists, just offstage. Scoped to
    // the detail page: the list page behind the pushed route
    // also shows 'Okami Arata' in its My Contact personas row.
    expect(
      find.descendant(
        of: find.byType(ContactDetailPage),
        matching: find.text('Characters'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ContactDetailPage),
        matching: find.text('Okami Arata'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ContactDetailPage),
        matching: find.text('Fursona'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
  });

  testWidgets('the add dialog links a character from the gallery', (
    tester,
  ) async {
    await pumpList(tester);
    await tester.tap(find.byTooltip('Add a contact'));
    await env.settle(tester, animating: true);

    await tester.enterText(find.byType(TextField).first, 'Miguno');
    await tester.ensureVisible(find.text('Link a character'));
    await tester.tap(find.text('Link a character'));
    await env.settle(tester, animating: true);

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Okami Arata'),
      ),
    );
    await tester.tap(find.text('Done'));
    await env.settle(tester, animating: true);

    // The linked character shows in the editor dialog (offstage
    // after the picker closes: the dialog keeps its scroll
    // position) — scoped to the editor, since the My Contact
    // personas row behind it also shows 'Okami Arata'.
    expect(
      find.descendant(
        of: find.byType(ContactEditDialog),
        matching: find.text('Okami Arata'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byType(ContactEditDialog),
        matching: find.text('Fursona'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );

    // A method is still required to save.
    await tester.ensureVisible(find.text('Add method'));
    await tester.tap(find.text('Add method'));
    await env.settle(tester, animating: true);
    await tester.enterText(find.byType(TextField).last, '@miguno');
    await tester.tap(find.text('Save').last);
    await env.settle(tester, animating: true);

    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);

    final List<Contact> saved = await repository.all();
    final Contact miguno = saved.singleWhere(
      (contact) => contact.name == 'Miguno',
    );
    expect(miguno.characterIds, [okamiCharacterId]);
  });

  testWidgets('a post link resolves to the post image as the avatar', (
    tester,
  ) async {
    // A fake Dio answering the Derpibooru image read — no live
    // reads. The image JSON is the same shape the shared
    // link→post helper's own tests use.
    final Dio dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.uri.toString() ==
              'https://derpibooru.org/api/v1/json/images/3942850') {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: {
                  'image': {
                    'id': 3942850,
                    'width': 1200,
                    'height': 900,
                    'mime_type': 'image/png',
                    'format': 'png',
                    'tags': ['oc', 'safe'],
                    'representations': {
                      'full':
                          'https://derpicdn.net/img/view/2026/12/4/3942850__full.png',
                      'medium':
                          'https://derpicdn.net/img/view/2026/12/4/3942850__medium.png',
                      'thumb':
                          'https://derpicdn.net/img/view/2026/12/4/3942850__thumb.png',
                    },
                    'source_urls': ['https://example.com/source'],
                    'uploader': 'okamiarata',
                    'created_at': '2026-01-01T00:00:00Z',
                    'updated_at': '2026-01-01T00:00:00Z',
                    'score': 42,
                    'faves': 10,
                    'comment_count': 3,
                    'description': 'A test image.',
                  },
                },
              ),
            );
            return;
          }
          handler.reject(
            DioException(
              requestOptions: options,
              response: Response(requestOptions: options, statusCode: 404),
              type: DioExceptionType.badResponse,
            ),
          );
        },
      ),
    );
    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  await showContactEditDialog(context, repository, null, dio);
                },
                child: const Text('Open editor'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open editor'));
    await env.settle(tester, animating: true);

    await tester.enterText(find.byType(TextField).first, 'Post Pic');
    await tester.tap(find.text('Image or post link'));
    await env.settle(tester, animating: true);
    // The image link field is the one labelled "Image URL or post
    // link" — it sits above the name field, so `.last` would
    // hit the name field instead.
    await tester.enterText(
      find.widgetWithText(TextField, 'Image URL or post link'),
      'https://derpibooru.org/images/3942850',
    );
    await tester.tap(find.byTooltip('Use this image'));
    await env.settle(tester, animating: true);

    // A method is still required to save.
    await tester.ensureVisible(find.text('Add method'));
    await tester.tap(find.text('Add method'));
    await env.settle(tester, animating: true);
    await tester.enterText(find.byType(TextField).last, '@postpic');
    await tester.tap(find.text('Save').last);
    await env.settle(tester, animating: true);

    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);

    final List<Contact> saved = await repository.all();
    final Contact postPic = saved.singleWhere(
      (contact) => contact.name == 'Post Pic',
    );
    expect(postPic.image, isNotNull);
    expect(postPic.image!.isLocal, isFalse);
    expect(
      postPic.image!.path,
      'https://derpicdn.net/img/view/2026/12/4/3942850__medium.png',
    );
  });
}
