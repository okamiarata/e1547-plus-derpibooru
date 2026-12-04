import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Whether [fields] match a search query: every word of the query
/// (case-insensitive) must appear in at least one of the fields.
/// The creator-mode search ([CreatorSearchPage]) is local only —
/// it never queries a source, it just filters what is already in
/// the studio database.
bool studioMatchesQuery(String query, List<String> fields) {
  final String trimmed = query.trim().toLowerCase();
  if (trimmed.isEmpty) return true;
  final String haystack = fields.join(' ').toLowerCase();
  return trimmed.split(RegExp(r'\s+')).every((word) => haystack.contains(word));
}

/// The creator-mode Search: works (requests, trades, personal
/// works and projects) by title, requester, description,
/// technique or tags; references by title or note; notes by title
/// or body; materials by name, tags, category or provider
/// (round 24, E). All local — no source is queried, and the
/// viewer search (`PostsPage`) is a different page, picked by the
/// route branch in `lib/app/data/navigation.dart`.
///
/// A work result opens its detail page; a reference, note or
/// material result opens its section page (references, notes and
/// materials have no detail page of their own — their list page
/// is where they are edited).
class CreatorSearchPage extends StatefulWidget {
  const CreatorSearchPage({super.key});

  @override
  State<CreatorSearchPage> createState() => _CreatorSearchPageState();
}

class _CreatorSearchData {
  const _CreatorSearchData({
    required this.works,
    required this.references,
    required this.notes,
    required this.materials,
  });

  final List<StudioWork> works;
  final List<StudioReference> references;
  final List<StudioNote> notes;
  final List<StudioMaterial> materials;
}

class _CreatorSearchPageState extends State<CreatorSearchPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<_CreatorSearchData> _dataFuture = _load();

  final TextEditingController _searchController = TextEditingController();

  String _query = '';

  Future<_CreatorSearchData> _load() async {
    final (
      List<StudioWork> works,
      List<StudioReference> references,
      List<StudioNote> notes,
      List<StudioMaterial> materials,
    ) = await (
      _repository.allWorks(),
      _repository.allReferences(),
      _repository.allNotes(),
      _repository.allMaterials(),
    ).wait;
    return _CreatorSearchData(
      works: works,
      references: references,
      notes: notes,
      materials: materials,
    );
  }

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _dataFuture = _load());
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Search')),
      ),
      // The drawer is what opens the menu (and the mode switcher
      // lives in it): without it the hamburger button never shows
      // on this first route and the menu is unreachable.
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => Column(
          children: [
            Padding(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              child: TextField(
                controller: _searchController,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search works, references, notes and materials',
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            ),
            Expanded(
              child: ValueListenableBuilder<int>(
                valueListenable: StudioRepository.version,
                builder: (context, _, _) => FutureBuilder<_CreatorSearchData>(
                  future: _dataFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: HexagonalLoadingIndicator());
                    }
                    if (snapshot.hasError) {
                      return const IconMessage(
                        icon: Icon(Icons.warning_amber),
                        title: Text('Failed to load the studio'),
                      );
                    }
                    final _CreatorSearchData data =
                        snapshot.data ??
                        const _CreatorSearchData(
                          works: [],
                          references: [],
                          notes: [],
                          materials: [],
                        );
                    if (_query.trim().isEmpty) {
                      return const Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.search, size: 48),
                              SizedBox(height: 16),
                              Text(
                                'Search your studio',
                                style: TextStyle(fontSize: 20),
                                textAlign: TextAlign.center,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Requests, projects, references, notes and '
                                'materials — local only, nothing is sent to '
                                'any source.',
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    final List<StudioWork> works = data.works.where((work) {
                      return studioMatchesQuery(_query, [
                        work.title,
                        work.requester,
                        work.description,
                        work.technique,
                        ...work.tags,
                      ]);
                    }).toList();
                    final List<StudioReference> references = data.references
                        .where(
                          (reference) => studioMatchesQuery(_query, [
                            reference.title,
                            reference.note,
                          ]),
                        )
                        .toList();
                    final List<StudioNote> notes = data.notes
                        .where(
                          (note) => studioMatchesQuery(_query, [
                            note.title,
                            note.body,
                          ]),
                        )
                        .toList();
                    final List<StudioMaterial> materials = data.materials
                        .where(
                          (material) => materialMatchesQuery(material, _query),
                        )
                        .toList();
                    if (works.isEmpty &&
                        references.isEmpty &&
                        notes.isEmpty &&
                        materials.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.search_off, size: 48),
                              const SizedBox(height: 16),
                              const Text(
                                'No matches',
                                style: TextStyle(fontSize: 20),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Nothing in the studio matches '
                                '"${_query.trim()}".',
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return ListView(
                      padding: LimitedWidthLayout.of(
                        context,
                      ).padding.add(defaultActionListPadding),
                      children: [
                        if (works.isNotEmpty) ...[
                          _sectionHeader(context, 'Works'),
                          for (final StudioWork work in works)
                            Card(
                              child: ListTile(
                                leading: const Icon(Icons.brush),
                                title: Text(work.title),
                                subtitle: Text(
                                  [
                                    work.kind.label,
                                    work.status.label,
                                  ].join(' • '),
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        WorkDetailPage(workId: work.id!),
                                  ),
                                ),
                              ),
                            ),
                        ],
                        if (references.isNotEmpty) ...[
                          _sectionHeader(context, 'References'),
                          for (final StudioReference reference in references)
                            Card(
                              child: ListTile(
                                leading: const Icon(Icons.collections_bookmark),
                                title: Text(reference.title),
                                subtitle: Text(
                                  reference.note.isNotEmpty
                                      ? reference.note
                                      : reference.kind.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        const ReferencesPage(),
                                  ),
                                ),
                              ),
                            ),
                        ],
                        if (materials.isNotEmpty) ...[
                          _sectionHeader(context, 'Materials'),
                          for (final StudioMaterial material in materials)
                            Card(
                              child: ListTile(
                                leading: const Icon(Icons.inventory_2),
                                title: Text(material.name),
                                subtitle: Text(
                                  [
                                    if (material.category.isNotEmpty)
                                      material.category,
                                    if (material.provider.isNotEmpty)
                                      material.provider,
                                    formatCurrencyAmount(
                                      material.price,
                                      material.currency.code,
                                    ),
                                  ].join(' • '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) => const MaterialsPage(),
                                  ),
                                ),
                              ),
                            ),
                        ],
                        if (notes.isNotEmpty) ...[
                          _sectionHeader(context, 'Notes'),
                          for (final StudioNote note in notes)
                            Card(
                              child: ListTile(
                                leading: const Icon(Icons.note),
                                title: Text(note.title),
                                subtitle: Text(
                                  note.body,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (context) => const JournalPage(),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(BuildContext context, String label) {
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 8),
      child: Text(label, style: Theme.of(context).textTheme.titleMedium),
    );
  }
}
