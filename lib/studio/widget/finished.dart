import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter/material.dart';

/// The Finished page: requests and projects that are done but not
/// yet delivered or published.
///
/// Each item can be marked delivered or published, or sent to
/// Submit — the upload page — to be published on a source. Tap an
/// item to open its detail page.
class FinishedPage extends StatefulWidget {
  const FinishedPage({super.key});

  @override
  State<FinishedPage> createState() => _FinishedPageState();
}

class _FinishedPageState extends State<FinishedPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioWork>> _worksFuture = _repository.finishedWorks();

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
    setState(() => _worksFuture = _repository.finishedWorks());
  }

  Future<void> _openDetail(StudioWork work) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => WorkDetailPage(workId: work.id!)),
    );
    _refresh();
  }

  Future<void> _openSubmit() async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => const UploadPage()));
  }

  Future<void> _setStatus(StudioWork work, StudioWorkStatus status) async {
    await _repository.setWorkStatus(work, status);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Finished')),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: StudioRepository.version,
          builder: (context, _, _) => FutureBuilder<List<StudioWork>>(
            future: _worksFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load finished works'),
                );
              }
              final List<StudioWork> works = snapshot.data ?? [];
              if (works.isEmpty) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.check_circle, size: 48),
                        SizedBox(height: 16),
                        Text(
                          'Nothing finished yet',
                          style: TextStyle(fontSize: 20),
                          textAlign: TextAlign.center,
                        ),
                        SizedBox(height: 8),
                        Text(
                          'Requests and projects you mark done wait '
                          'here until they are delivered or published.',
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
    );
  }

  Widget _workTile(StudioWork work) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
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
                  'done ${DateFormatting.named(work.updatedAt)}',
                ].join(' • '),
              ),
              onTap: () => _openDetail(work),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: _openSubmit,
                    icon: const Icon(Icons.cloud_upload),
                    label: const Text('Submit'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        _setStatus(work, StudioWorkStatus.delivered),
                    icon: const Icon(Icons.send),
                    label: const Text('Mark delivered'),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () =>
                        _setStatus(work, StudioWorkStatus.published),
                    icon: const Icon(Icons.publish),
                    label: const Text('Mark published'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
