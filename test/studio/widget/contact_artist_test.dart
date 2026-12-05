import 'package:e1547/app/app.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:notified_preferences/notified_preferences.dart';

import '../../_support/environment.dart';
import '../../_support/harness.dart';

/// Round 25 contacts UI (Agent C): the My Contact section, the
/// Artist checkbox + required art pages, the artist-request
/// create + overdue badge, the provider materials section, and
/// the contact detail's split incoming/outgoing request
/// sections. No live reads: everything is inserted straight into
/// the in-memory database, images are never loaded, and tapping
/// an art page or a method is not covered here (those open the
/// gallery / browser / mail app).
void main() {
  late TestEnvironment env;
  late AppStorage storage;
  late ContactRepository contacts;
  late CharacterRepository characters;
  late StudioRepository studio;
  late int artistId;
  late int providerId;

  setUpAll(() async {
    await initializeTestApp();
    env = await TestEnvironment.start();
    storage = AppStorage(
      preferences: await SharedPreferences.getInstance(),
      temporaryFiles: '.',
      queryCache: CachedQuery.asNewInstance(),
      sqlite: env.sqlite,
    );
    contacts = ContactRepository(database: env.sqlite);
    characters = CharacterRepository(database: env.sqlite);
    studio = StudioRepository(database: env.sqlite);

    // The user's own contact + one character of each type. Only
    // the fursona, ponysona and OC belong in My Contact.
    await contacts.insert(
      Contact(
        name: 'Me',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.email,
            value: 'me@example.com',
          ),
        ],
        isSelf: true,
      ),
    );
    await characters.insert(
      StudioCharacter(name: 'My Fursona', type: CharacterType.fursona),
    );
    await characters.insert(
      StudioCharacter(name: 'My Ponysona', type: CharacterType.ponysona),
    );
    await characters.insert(StudioCharacter(name: 'My OC'));
    await characters.insert(
      StudioCharacter(name: 'RP Char', type: CharacterType.roleplay),
    );
    await characters.insert(
      StudioCharacter(name: 'Mainstream Char', type: CharacterType.mainstream),
    );

    artistId = await contacts.insert(
      Contact(
        name: 'Inky',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.social,
            network: 'FurAffinity',
            value: '@inky',
          ),
        ],
        category: ContactCategory.artist,
        artistPages: const ['https://www.furaffinity.net/user/inky'],
      ),
    );
    await contacts.insert(
      Contact(
        name: 'Pals',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.social,
            network: 'Telegram',
            value: '@pals',
          ),
        ],
        isArtist: true,
        artistPages: const ['https://derpibooru.org/profiles/pals'],
      ),
    );
    providerId = await contacts.insert(
      Contact(
        name: 'Paper Shop',
        methods: const [
          ContactMethodEntry(
            type: ContactMethod.email,
            value: 'shop@example.com',
          ),
        ],
        category: ContactCategory.provider,
        providerPage: 'https://papershop.example.com',
      ),
    );
    await studio.insertMaterial(
      StudioMaterial(
        name: 'Watercolor paper',
        provider: 'Paper Shop',
        providerContactId: providerId,
        price: 12.5,
      ),
    );
    // The same artist contact both asked us for a work
    // (incoming) and received a request from us (outgoing) — the
    // detail must keep the two apart.
    await studio.insertWork(
      StudioWork(
        title: 'Portrait for Inky',
        requester: 'Inky',
        requesterContactId: artistId,
      ),
    );
    final DateTime yesterday = DateTime.now().subtract(const Duration(days: 1));
    final DateTime lastWeek = DateTime.now().subtract(const Duration(days: 7));
    await studio.insertArtistRequest(
      ArtistRequest(
        artistContactId: artistId,
        description: 'Draw my fursona',
        agreedDate: yesterday,
      ),
    );
    await studio.insertArtistRequest(
      ArtistRequest(
        artistContactId: artistId,
        description: 'Old sketch',
        agreedDate: lastWeek,
        status: ArtistRequestStatus.delivered,
        deliveredLink: 'https://derpibooru.org/images/3942850',
      ),
    );
    await studio.insertDepictedCharacter(
      DepictedCharacter(
        name: 'Inky OC',
        franchise: 'My comic',
        image: CharacterImage.url('https://example.com/inky.png'),
        ownerContactId: artistId,
      ),
    );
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

  Future<void> pumpDetail(WidgetTester tester, int contactId) async {
    await tester.pumpWidget(wrap(ContactDetailPage(contactId: contactId)));
    await env.settle(tester, animating: true);
  }

  group('artistPageGalleryTarget', () {
    test('Derpibooru profile maps to the artist: search', () {
      expect(
        artistPageGalleryTarget('https://derpibooru.org/profiles/okamiarata'),
        (
          host: 'derpibooru.org',
          artist: 'okamiarata',
          searchTags: 'artist:okamiarata',
        ),
      );
    });

    test('Derpibooru search URL maps through its artist: token', () {
      expect(
        artistPageGalleryTarget(
          'https://derpibooru.org/search?q=artist%3Aokamiarata%2C safe',
        ),
        (
          host: 'derpibooru.org',
          artist: 'okamiarata',
          searchTags: 'artist:okamiarata',
        ),
      );
    });

    test('e621 artist page maps to the artist: search', () {
      expect(artistPageGalleryTarget('https://e621.net/artists/okamiarata'), (
        host: 'e621.net',
        artist: 'okamiarata',
        searchTags: 'artist:okamiarata',
      ));
    });

    test('FurAffinity user page maps to the uploader: search', () {
      expect(artistPageGalleryTarget('https://www.furaffinity.net/user/inky'), (
        host: 'furaffinity.net',
        artist: 'inky',
        searchTags: 'uploader:inky',
      ));
    });

    test('post links are not artist pages', () {
      expect(
        artistPageGalleryTarget('https://derpibooru.org/images/3942850'),
        isNull,
      );
      expect(artistPageGalleryTarget('https://e621.net/posts/123'), isNull);
      expect(
        artistPageGalleryTarget('https://www.furaffinity.net/view/123'),
        isNull,
      );
    });

    test('unknown hosts and non-links do not map', () {
      expect(artistPageGalleryTarget('https://example.com/inky'), isNull);
      expect(artistPageGalleryTarget('not a link'), isNull);
    });
  });

  group('network icons', () {
    test('brands use Font Awesome, unknown networks the generic icon', () {
      expect(networkIcon('Telegram'), isA<FaIcon>());
      expect(networkIcon('X (Twitter)'), isA<FaIcon>());
      expect(networkIcon('Discord'), isA<FaIcon>());
      expect(networkIcon('Bluesky'), isA<FaIcon>());
      // FurAffinity and Barq share the one paw fallback.
      expect(networkIcon('FurAffinity'), isA<FaIcon>());
      expect(networkIcon('Barq'), isA<FaIcon>());
      expect(networkIcon('SomeNetwork'), isA<Icon>());
    });

    test('method icons follow the network for social methods', () {
      expect(
        contactMethodIcon(
          const ContactMethodEntry(
            type: ContactMethod.social,
            network: 'Telegram',
            value: '@x',
          ),
        ),
        isA<FaIcon>(),
      );
      expect(
        contactMethodIcon(
          const ContactMethodEntry(
            type: ContactMethod.email,
            value: 'x@example.com',
          ),
        ),
        isA<Icon>(),
      );
    });
  });

  testWidgets('My Contact shows the self contact and only the personas', (
    tester,
  ) async {
    await pumpList(tester);

    expect(find.text('My Contact'), findsOneWidget);
    expect(find.text('Me'), findsOneWidget);
    expect(find.text('My Fursona'), findsOneWidget);
    expect(find.text('My Ponysona'), findsOneWidget);
    expect(find.text('My OC'), findsOneWidget);
    // Roleplay and mainstream characters are NOT personas.
    expect(find.text('RP Char'), findsNothing);
    expect(find.text('Mainstream Char'), findsNothing);
    expect(find.text('Add character'), findsOneWidget);
  });

  testWidgets('Artist chip matches flagged friends, Friend chip only them', (
    tester,
  ) async {
    await pumpList(tester);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Artist'));
    await env.settle(tester, animating: true);
    expect(find.text('Inky'), findsOneWidget);
    expect(find.text('Pals'), findsOneWidget);
    expect(find.text('Paper Shop'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Friend'));
    await env.settle(tester, animating: true);
    expect(find.text('Pals'), findsOneWidget);
    expect(find.text('Inky'), findsNothing);

    // The flagged friend's card shows both labels.
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await env.settle(tester, animating: true);
    expect(find.text('Friend • Artist', skipOffstage: false), findsOneWidget);
  });

  testWidgets('Artist checkbox is only offered for friend/partner', (
    tester,
  ) async {
    await pumpList(tester);
    await tester.tap(find.byTooltip('Add a contact'));
    await env.settle(tester, animating: true);

    // The default category is friend: the checkbox is there.
    expect(find.widgetWithText(CheckboxListTile, 'Artist'), findsOneWidget);
    // A client has no checkbox and no art pages section.
    await tester.tap(find.byType(DropdownButtonFormField<ContactCategory>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Client').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(CheckboxListTile, 'Artist'), findsNothing);
    expect(find.text('Art pages'), findsNothing);

    // An artist has the art pages section but no checkbox.
    await tester.tap(find.byType(DropdownButtonFormField<ContactCategory>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Artist').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(CheckboxListTile, 'Artist'), findsNothing);
    expect(find.text('Art pages'), findsOneWidget);
  });

  testWidgets('an artist contact cannot be saved without art pages', (
    tester,
  ) async {
    await pumpList(tester);
    await tester.tap(find.byTooltip('Add a contact'));
    await env.settle(tester, animating: true);

    await tester.enterText(find.byType(TextField).first, 'NoPages');
    await tester.tap(find.byType(DropdownButtonFormField<ContactCategory>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Artist').last);
    await tester.pumpAndSettle();

    // A method is required before the art-pages check runs.
    await tester.ensureVisible(find.text('Add method'));
    await tester.tap(find.text('Add method'));
    await env.settle(tester, animating: true);
    await tester.enterText(find.byType(TextField).last, '@nopages');
    await tester.tap(find.text('Save').last);
    await env.settle(tester, animating: true);

    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);
    expect(
      find.text(
        'Add at least one art page where the artist can be found.',
        skipOffstage: false,
      ),
      findsOneWidget,
    );
    expect(
      (await contacts.all()).any((contact) => contact.name == 'NoPages'),
      isFalse,
    );

    // With a page, the same contact saves.
    await tester.enterText(
      find.widgetWithText(TextField, 'Art page link'),
      'https://derpibooru.org/profiles/nopages',
    );
    await tester.tap(find.text('Add'));
    await env.settle(tester, animating: true);
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);

    final Contact saved = (await contacts.all()).singleWhere(
      (contact) => contact.name == 'NoPages',
    );
    expect(saved.artistPages, ['https://derpibooru.org/profiles/nopages']);
  });

  testWidgets('detail splits incoming works from outgoing artist requests', (
    tester,
  ) async {
    // The detail page is taller than the 600px test surface and
    // its depicted-characters section is a lazy GridView: the
    // unbuilt grid contributes no scroll extent, so scrolling
    // can never reach it. A tall surface builds the whole page.
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await pumpDetail(tester, artistId);

    expect(find.text('Art pages', skipOffstage: false), findsOneWidget);
    expect(
      find.text('https://www.furaffinity.net/user/inky', skipOffstage: false),
      findsOneWidget,
    );
    // Incoming: the work Inky asked us for, under its own heading.
    expect(find.text('Requested by Inky', skipOffstage: false), findsOneWidget);
    expect(find.text('Portrait for Inky', skipOffstage: false), findsOneWidget);
    // Outgoing: our requests to Inky, pending and delivered.
    expect(find.text('Artist Request', skipOffstage: false), findsOneWidget);
    expect(find.text('Draw my fursona', skipOffstage: false), findsOneWidget);
    expect(find.text('Old sketch', skipOffstage: false), findsOneWidget);
    // The pending request's agreed date passed: OVERDUE. The
    // delivered one is never overdue, whatever its date.
    expect(find.text('Overdue', skipOffstage: false), findsOneWidget);
    // 'Delivered' legitimately appears twice: the delivered
    // request's status chip AND the 'Delivered' heading above
    // its delivered-work grid.
    expect(find.text('Delivered', skipOffstage: false), findsNWidgets(2));
    // The depicted character Inky owns shows with its franchise
    // (built: the tall surface above fits the whole page).
    expect(find.text('Inky OC', skipOffstage: false), findsOneWidget);
    expect(find.text('My comic', skipOffstage: false), findsOneWidget);
  });

  testWidgets('a new artist request can be added from the detail', (
    tester,
  ) async {
    await pumpDetail(tester, artistId);

    await tester.ensureVisible(find.text('Add request', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add request'));
    await env.settle(tester, animating: true);

    await tester.enterText(
      find.widgetWithText(TextField, 'Description *'),
      'Paint my ponysona',
    );
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);

    expect(find.text('Paint my ponysona', skipOffstage: false), findsOneWidget);
    final List<ArtistRequest> saved = await studio.artistRequestsForContact(
      artistId,
    );
    expect(
      saved.any((request) => request.description == 'Paint my ponysona'),
      isTrue,
    );
  });

  testWidgets('provider detail shows its page, materials and add button', (
    tester,
  ) async {
    await pumpDetail(tester, providerId);

    expect(find.text('Paper Shop'), findsOneWidget);
    expect(
      find.text('https://papershop.example.com', skipOffstage: false),
      findsOneWidget,
    );
    expect(find.text('Watercolor paper', skipOffstage: false), findsOneWidget);
    expect(find.text('Add material', skipOffstage: false), findsOneWidget);
    // Providers never get the artist request section.
    expect(find.text('Artist Request'), findsNothing);
  });

  testWidgets('the provider add button pre-links the new material', (
    tester,
  ) async {
    await pumpDetail(tester, providerId);

    await tester.ensureVisible(find.text('Add material', skipOffstage: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add material'));
    await env.settle(tester, animating: true);

    expect(
      find.text('Provider: Paper Shop', skipOffstage: false),
      findsOneWidget,
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Name *'),
      'Brush set',
    );
    await tester.tap(find.text('Save'));
    await env.settle(tester, animating: true);

    expect(find.text('Brush set', skipOffstage: false), findsOneWidget);
    final List<StudioMaterial> materials = await studio
        .materialsByProviderContact(providerId);
    expect(materials.any((material) => material.name == 'Brush set'), isTrue);
  });
}
