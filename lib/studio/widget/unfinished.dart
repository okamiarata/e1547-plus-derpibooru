import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The works still open, filtered client-side from allWorks by
/// [StudioWork.isOpen] — status pending or in progress.
List<StudioWork> unfinishedWorks(List<StudioWork> works) =>
    works.where((work) => work.isOpen).toList();

/// The Unfinished page: requests and projects that are not
/// finished yet — status pending or in progress.
///
/// Same list look as the Finished page: a tile per work, tap to
/// open its detail page. The drawer entry (added by the parent)
/// is `path: '/unfinished'`, `name: 'Unfinished'`, icon
/// `Icons.pending_actions`, builder `const UnfinishedPage()`, in
/// the creator group, visible in creator mode.
class UnfinishedPage extends StatefulWidget {
  const UnfinishedPage({super.key});

  @override
  State<UnfinishedPage> createState() => _UnfinishedPageState();
}

class _UnfinishedPageState extends State<UnfinishedPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _worksFuture = _repository.allWorks());
  }

  Future<void> _openDetail(StudioWork work) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => WorkDetailPage(workId: work.id!)),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Unfinished')),
          actions: [
            SectionFoldersButton(
              section: 'unfinished',
              label: context.tr('Unfinished'),
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
      body: Column(
        children: [
          SectionFoldersStrip(
            section: 'unfinished',
            label: context.tr('Unfinished'),
          ),
          Expanded(
            child: LimitedWidthLayout.builder(
              builder: (context) => ValueListenableBuilder<int>(
                valueListenable: StudioRepository.version,
                builder: (context, _, _) => FutureBuilder<List<StudioWork>>(
                  future: _worksFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: HexagonalLoadingIndicator());
                    }
                    if (snapshot.hasError) {
                      return IconMessage(
                        icon: Icon(Icons.warning_amber),
                        title: Text(
                          context.tr('Failed to load unfinished works'),
                        ),
                      );
                    }
                    final List<StudioWork> works = unfinishedWorks(
                      snapshot.data ?? [],
                    );
                    if (works.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.pending_actions, size: 48),
                              SizedBox(height: 16),
                              Text(
                                context.tr('Nothing unfinished'),
                                style: TextStyle(fontSize: 20),
                                textAlign: TextAlign.center,
                              ),
                              SizedBox(height: 8),
                              Text(
                                context.tr(
                                  'Every request and project is done, delivered or published.',
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        ),
                      );
                    }
                    return ListView.builder(
                      padding: LimitedWidthLayout.of(
                        context,
                      ).padding.add(defaultActionListPadding),
                      itemCount: works.length,
                      itemBuilder: (context, index) => _workTile(works[index]),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _workTile(StudioWork work) {
    return Card(
      child: ListTile(
        leading: Icon(
          work.kind == StudioWorkKind.project
              ? Icons.folder
              : Icons.markunread_mailbox,
        ),
        title: Text(work.title),
        subtitle: Text(
          [
            work.kind.label,
            if (work.requester.isNotEmpty) 'for ${work.requester}',
            if (work.dueDate != null)
              'due ${DateFormatting.named(work.dueDate!)}',
          ].join(' • '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(label: Text(work.status.label)),
            // §495: Share/Export the complete work.
            WorkShareMenuButton(work: work, repository: _repository),
            if (work.id != null)
              SectionFolderItemMenuButton(
                section: 'unfinished',
                label: context.tr('Unfinished'),
                itemId: '${work.id}',
                compact: true,
              ),
          ],
        ),
        onTap: () => _openDetail(work),
      ),
    );
  }
}
