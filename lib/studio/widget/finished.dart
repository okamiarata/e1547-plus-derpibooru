import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:e1547/upload/upload.dart';
import 'package:flutter/material.dart';

/// Whether [url] is a usable published URL typed by hand: a post
/// URL on a supported source (canonicalised by
/// [parsePublishedPostUrl]) or any other valid http(s) URL, used
/// as-is. Anything else is null.
String? acceptManualPublishedUrl(String url) {
  final String trimmed = url.trim();
  final ({String host, int? postId, String url})? parsed =
      parsePublishedPostUrl(trimmed);
  if (parsed != null) return parsed.url;
  final Uri? uri = Uri.tryParse(trimmed);
  if (uri == null ||
      (uri.scheme != 'http' && uri.scheme != 'https') ||
      uri.host.isEmpty) {
    return null;
  }
  return trimmed;
}

/// Splits finished works into unpublished (status done) and
/// published (status published only). Delivered works belong to
/// neither section — they stay on the Requests/Projects pages.
({List<StudioWork> unpublished, List<StudioWork> published}) splitFinishedWorks(
  List<StudioWork> works,
) => (
  unpublished: works
      .where((work) => work.status == StudioWorkStatus.done)
      .toList(),
  published: works
      .where((work) => work.status == StudioWorkStatus.published)
      .toList(),
);

enum _FinishedFilter { all, unpublished, published }

/// The Finished page: requests and projects that are done, split
/// into **Unpublished** (status done — waiting to be submitted or
/// delivered) and **Published** (status published).
///
/// Delivered works are listed in neither section: a delivered
/// work is handed over, not waiting to be published, and stays on
/// the Requests/Projects pages.
///
/// Each unpublished item can be sent to Submit — the upload page,
/// prefilled with the work — or marked delivered or published.
/// Each published item shows its published URLs as tappable links
/// and can have more URLs added by hand.
class FinishedPage extends StatefulWidget {
  const FinishedPage({super.key});

  @override
  State<FinishedPage> createState() => _FinishedPageState();
}

class _FinishedPageState extends State<FinishedPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<List<StudioWork>>> _worksFuture = _load();

  _FinishedFilter _filter = _FinishedFilter.all;

  Future<List<List<StudioWork>>> _load() => Future.wait([
    _repository.finishedWorks(),
    _repository.allWorks(status: StudioWorkStatus.published),
  ]);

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
    setState(() => _worksFuture = _load());
  }

  Future<void> _openDetail(StudioWork work) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => WorkDetailPage(workId: work.id!)),
    );
    _refresh();
  }

  Future<void> _openSubmit(StudioWork work) async {
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (context) => UploadPage(work: work)));
  }

  Future<void> _setStatus(StudioWork work, StudioWorkStatus status) async {
    await _repository.setWorkStatus(work, status);
    _refresh();
  }

  /// Adds a published URL to [work] by hand: a post URL on a
  /// supported source is canonicalised, any other valid http(s)
  /// URL is stored as typed. An invalid URL shows an error and
  /// stores nothing.
  Future<void> _addPublishedUrl(StudioWork work) async {
    final TextEditingController controller = TextEditingController();
    String? error;
    final bool? added = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(context.tr('Add published URL')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Published URL',
                  hintText: 'https://…',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (error != null) setDialogState(() => error = null);
                },
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('Cancel')),
            ),
            FilledButton(
              onPressed: () async {
                final String? url = acceptManualPublishedUrl(controller.text);
                if (url == null) {
                  setDialogState(() => error = 'That is not a valid URL.');
                  return;
                }
                final List<String> urls = List<String>.of(work.publishedUrls);
                if (!urls.contains(url)) urls.add(url);
                await _repository.setWorkPublishedUrls(work, urls);
                if (context.mounted) Navigator.of(context).pop(true);
              },
              child: Text(context.tr('Add URL')),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (added ?? false) _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(
          title: Text(context.tr('Finished')),
          actions: [
            SectionFoldersButton(
              section: 'finished',
              label: context.tr('Finished'),
            ),
          ],
        ),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
      body: Column(
        children: [
          SectionFoldersStrip(
            section: 'finished',
            label: context.tr('Finished'),
          ),
          Expanded(
            child: LimitedWidthLayout.builder(
              builder: (context) => ValueListenableBuilder<int>(
                valueListenable: StudioRepository.version,
                builder: (context, _, _) => FutureBuilder<List<List<StudioWork>>>(
                  future: _worksFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: HexagonalLoadingIndicator());
                    }
                    if (snapshot.hasError) {
                      return IconMessage(
                        icon: Icon(Icons.warning_amber),
                        title: Text(
                          context.tr('Failed to load finished works'),
                        ),
                      );
                    }
                    final List<StudioWork> done = snapshot.data?[0] ?? [];
                    final List<StudioWork> published = snapshot.data?[1] ?? [];
                    if (done.isEmpty && published.isEmpty) {
                      return Center(
                        child: Padding(
                          padding: EdgeInsets.all(32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.check_circle, size: 48),
                              SizedBox(height: 16),
                              Text(
                                context.tr('Nothing finished yet'),
                                style: TextStyle(fontSize: 20),
                                textAlign: TextAlign.center,
                              ),
                              SizedBox(height: 8),
                              Text(
                                context.tr(
                                  'Requests and projects you mark done wait here until they are delivered or published. Delivered works stay on the Requests and Projects pages.',
                                ),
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
                        CategorySegmentedButton<_FinishedFilter>(
                          segments: [
                            (
                              value: _FinishedFilter.all,
                              label: context.tr('All'),
                              icon: Icons.select_all,
                            ),
                            (
                              value: _FinishedFilter.unpublished,
                              label: context.tr('Unpublished'),
                              icon: Icons.visibility_off_outlined,
                            ),
                            (
                              value: _FinishedFilter.published,
                              label: context.tr('Published'),
                              icon: Icons.publish,
                            ),
                          ],
                          selected: _filter,
                          onChanged: (value) => setState(() => _filter = value),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr(
                            'Delivered works are not listed here — they stay on the Requests and Projects pages.',
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (_filter != _FinishedFilter.published) ...[
                          _sectionHeader('Unpublished'),
                          if (done.isEmpty)
                            Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text(context.tr('No unpublished works.')),
                            )
                          else
                            for (final StudioWork work in done)
                              _workTile(work, published: false),
                        ],
                        if (_filter != _FinishedFilter.unpublished) ...[
                          _sectionHeader('Published'),
                          if (published.isEmpty)
                            Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                context.tr('No published works yet.'),
                              ),
                            )
                          else
                            for (final StudioWork work in published)
                              _workTile(work, published: true),
                        ],
                      ],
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

  Widget _sectionHeader(String title) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      title,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
    ),
  );

  Widget _workTile(StudioWork work, {required bool published}) {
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
                  if (published)
                    'published ${DateFormatting.named(work.updatedAt)}'
                  else
                    'done ${DateFormatting.named(work.updatedAt)}',
                ].join(' • '),
              ),
              trailing: work.id == null
                  ? WorkShareMenuButton(work: work, repository: _repository)
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // §495: Share/Export the complete work.
                        WorkShareMenuButton(
                          work: work,
                          repository: _repository,
                        ),
                        SectionFolderItemMenuButton(
                          section: 'finished',
                          label: context.tr('Finished'),
                          itemId: '${work.id}',
                          compact: true,
                        ),
                      ],
                    ),
              onTap: () => _openDetail(work),
            ),
            if (published && work.publishedUrls.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final String url in work.publishedUrls)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.link, size: 20),
                        title: Text(url, overflow: TextOverflow.ellipsis),
                        onTap: () => openInlineLink(context, url),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (!published) ...[
                    FilledButton.icon(
                      onPressed: () => _openSubmit(work),
                      icon: const Icon(Icons.cloud_upload),
                      label: Text(context.tr('Submit')),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          _setStatus(work, StudioWorkStatus.delivered),
                      icon: const Icon(Icons.send),
                      label: Text(context.tr('Mark delivered')),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          _setStatus(work, StudioWorkStatus.published),
                      icon: const Icon(Icons.publish),
                      label: Text(context.tr('Mark published')),
                    ),
                  ] else ...[
                    FilledButton.icon(
                      onPressed: () => _addPublishedUrl(work),
                      icon: const Icon(Icons.add_link),
                      label: Text(context.tr('Add URL')),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () =>
                          _setStatus(work, StudioWorkStatus.delivered),
                      icon: const Icon(Icons.send),
                      label: Text(context.tr('Mark delivered')),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => _setStatus(work, StudioWorkStatus.done),
                      icon: const Icon(Icons.undo),
                      label: Text(context.tr('Back to finished')),
                    ),
                  ],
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
