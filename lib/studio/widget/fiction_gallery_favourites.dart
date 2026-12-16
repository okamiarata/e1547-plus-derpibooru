import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// §385 Fiction Gallery Favourites & Bookmarks: identical
/// copy of Feeds Gallery Favourites & Bookmarks (§327),
/// only filtered to what belongs to Fiction — the same
/// structure Multimedia uses filtered to audio/video (§384):
///
/// - Top segmented Favourites / Bookmarks, never mixed and
///   never recent posts.
/// - Second segmented Characters / Writing (Multimedia:
///   Music / Video).
/// - Characters: F-List characters only — Favourites are
///   the F-List account's bookmarked characters (its heart,
///   website session); Bookmarks are the local FluffyHoofs
///   bookmarks on f-list.net (§356 panel/logic).
/// - Writing: writing from the other Gallery sources
///   Stories imports exactly (DeviantArt, SoFurry,
///   FurAffinity, Pixiv novels, WildDream articles;
///   §357 panel/logic), favourites = synced likes,
///   bookmarks = local §323 bookmarks.
enum FictionGalleryTab { characters, writing }

class FictionGalleryFavouritesPage extends StatefulWidget {
  const FictionGalleryFavouritesPage({super.key, this.initialTab});

  final FictionGalleryTab? initialTab;

  @override
  State<FictionGalleryFavouritesPage> createState() =>
      _FictionGalleryFavouritesPageState();
}

class _FictionGalleryFavouritesPageState
    extends State<FictionGalleryFavouritesPage> {
  /// 0 Favourites, 1 Bookmarks — same as Feeds (§327).
  int _favTab = 0;
  late FictionGalleryTab _tab =
      widget.initialTab ?? FictionGalleryTab.characters;

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final bool bookmarks = _favTab == 1;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(context.tr('Gallery Favourites & Bookmarks'))),
      ),
      drawer: routerDrawerFor(context),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SegmentedButton<int>(
              segments: [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.favorite),
                  label: Text(context.tr('Favourites')),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.bookmark),
                  label: Text(context.tr('Bookmarks')),
                ),
              ],
              selected: {_favTab},
              onSelectionChanged: (selection) =>
                  setState(() => _favTab = selection.first),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: SegmentedButton<FictionGalleryTab>(
              segments: [
                ButtonSegment(
                  value: FictionGalleryTab.characters,
                  icon: Icon(Icons.pets),
                  label: Text(context.tr('Characters')),
                ),
                ButtonSegment(
                  value: FictionGalleryTab.writing,
                  icon: Icon(Icons.menu_book),
                  label: Text(context.tr('Writing')),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (selection) =>
                  setState(() => _tab = selection.first),
            ),
          ),
          Expanded(
            child: _tab == FictionGalleryTab.characters
                ? FListSearchPage(
                    key: ValueKey('fiction-gallery-characters-$_favTab'),
                    importTab: bookmarks
                        ? FListImportTab.bookmarks
                        : FListImportTab.favourites,
                    embedded: true,
                    showImportTabs: false,
                    onImported: (_) =>
                        _snack('Character imported into Fiction.'),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    child: FanficSavedWritingPanel(
                      key: ValueKey('fiction-gallery-writing-$_favTab'),
                      initialTab: bookmarks
                          ? FanficSavedTab.bookmarks
                          : FanficSavedTab.favourites,
                      showTabs: false,
                      onImported: (_, _) =>
                          _snack('Writing imported into Stories.'),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
