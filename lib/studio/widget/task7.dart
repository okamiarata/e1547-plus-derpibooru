import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Task 7 hub: every commission platform Okami named, plus the
/// commission sections of existing sources, as manual/link
/// entries over the existing Requests works.
///
/// Opening a platform launches its site externally; adding a
/// request opens the normal work editor prefilled with that
/// platform, where the user pastes the listing/order link by
/// hand. Nothing is requested, bid, messaged, paid, accepted
/// or delivered from inside the app.
class CommissionPlatformsPage extends StatefulWidget {
  const CommissionPlatformsPage({super.key});

  @override
  State<CommissionPlatformsPage> createState() =>
      _CommissionPlatformsPageState();
}

class _CommissionPlatformsPageState extends State<CommissionPlatformsPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioWork>> _worksFuture = _load();

  Future<List<StudioWork>> _load() => _repository.allWorks(
    kinds: const [
      StudioWorkKind.request,
      StudioWorkKind.trade,
      StudioWorkKind.personal,
    ],
  );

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

  Future<void> _addRequest(CommissionPlatform platform) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => WorkEditorPage(
          allowedKinds: const [
            StudioWorkKind.request,
            StudioWorkKind.trade,
            StudioWorkKind.personal,
          ],
          initialPlatformId: platform.id,
        ),
      ),
    );
    _refresh();
  }

  void _viewRequests(CommissionPlatform platform) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => WorksPage(
          kinds: const [
            StudioWorkKind.request,
            StudioWorkKind.trade,
            StudioWorkKind.personal,
          ],
          title: '${platform.name} requests',
          platformId: platform.id,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Commission platforms')),
      ),
      drawer: const RouterDrawer(),
      body: LimitedWidthLayout.builder(
        builder: (context) => FutureBuilder<List<StudioWork>>(
          future: _worksFuture,
          builder: (context, snapshot) {
            final Map<String, int> counts = {};
            for (final StudioWork work in snapshot.data ?? const []) {
              if (work.platform.isNotEmpty) {
                counts.update(work.platform, (n) => n + 1, ifAbsent: () => 1);
              }
            }
            return ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              children: [
                const Card(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Manual/link only: open a platform, do the '
                      'request, bid, message, payment, acceptance '
                      'and delivery there yourself, then track it '
                      'here as a normal Request with its link. '
                      'The app sends nothing to these platforms.',
                    ),
                  ),
                ),
                for (final CommissionPlatformGroup group
                    in CommissionPlatformGroup.values) ...[
                  const SizedBox(height: 16),
                  Text(
                    group.label,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  for (final CommissionPlatform platform
                      in commissionPlatforms.where((p) => p.group == group))
                    _platformCard(platform, counts[platform.id] ?? 0),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _platformCard(CommissionPlatform platform, int count) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SiteFavicon(url: platform.url, size: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    platform.name,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                if (count > 0) Chip(label: Text('$count tracked')),
              ],
            ),
            const SizedBox(height: 8),
            Text(platform.note),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: () => launch(platform.url),
                  icon: const Icon(Icons.open_in_new),
                  label: const Text('Open site'),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _addRequest(platform),
                  icon: const Icon(Icons.add),
                  label: const Text('Add manual request'),
                ),
                if (count > 0)
                  OutlinedButton.icon(
                    onPressed: () => _viewRequests(platform),
                    icon: const Icon(Icons.list),
                    label: const Text('View requests'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
