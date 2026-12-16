import 'package:cached_network_image/cached_network_image.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

/// Reverse image search (§207 FuzzySearch, §208 Fluffle):
/// two engines in one page. FuzzySearch (fuzzysearch.net)
/// covers FurAffinity, Weasyl, e621 and Twitter and needs
/// the user's own `x-api-key` — no guest search, no key
/// embedded in the app. Fluffle (fluffle.xyz) is a public
/// API with no key, file search only (a URL is downloaded
/// on-device first), 4 MiB limit.
enum ReverseSearchEngine { fuzzySearch, fluffle }

class FuzzySearchPage extends StatefulWidget {
  const FuzzySearchPage({super.key, this.client, this.fluffleClient});

  /// Test seams: production builds the FuzzySearch client
  /// from the saved key on each search.
  final FuzzySearchClient? client;
  final FluffleClient? fluffleClient;

  @override
  State<FuzzySearchPage> createState() => _FuzzySearchPageState();
}

class _FuzzySearchPageState extends State<FuzzySearchPage> {
  final TextEditingController _keyController = TextEditingController();
  final TextEditingController _urlController = TextEditingController();
  // §281: Fluffle first and default (no API key needed).
  ReverseSearchEngine _engine = ReverseSearchEngine.fluffle;
  bool _busy = false;
  String? _error;
  List<_ReverseResult>? _results;

  bool get _isFluffle => _engine == ReverseSearchEngine.fluffle;

  @override
  void initState() {
    super.initState();
    _keyController.text = context.read<Settings>().fuzzySearchApiKey.value;
  }

  @override
  void dispose() {
    _keyController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  FuzzySearchClient? _client() {
    if (widget.client != null) return widget.client;
    final String key = _keyController.text.trim();
    if (key.isEmpty) {
      setState(
        () => _error =
            'FuzzySearch needs your own API key: its API has no '
            'guest search and FluffyHoofs ships without a key. '
            'Paste your key above — it stays on this device.',
      );
      return null;
    }
    context.read<Settings>().fuzzySearchApiKey.value = key;
    return FuzzySearchClient(apiKey: key);
  }

  Future<void> _run(Future<List<_ReverseResult>> Function() search) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final List<_ReverseResult> results = await search();
      if (mounted) {
        setState(() {
          _busy = false;
          _results = results;
        });
      }
    } on FuzzySearchException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    } on FluffleException catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = error.message;
        });
      }
    } on Object catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              'Could not reach ${_isFluffle ? 'Fluffle' : 'FuzzySearch'}. '
              'Check your connection and try again.';
        });
      }
    }
  }

  Future<void> _searchUrl() async {
    final String url = _urlController.text.trim();
    if (url.isEmpty) {
      setState(() => _error = 'Paste an image URL first.');
      return;
    }
    if (_isFluffle) {
      final FluffleClient client = widget.fluffleClient ?? FluffleClient();
      await _run(
        () async => (await client.searchByUrl(
          url,
        )).map(_ReverseResult.fromFluffle).toList(),
      );
      return;
    }
    final FuzzySearchClient? client = _client();
    if (client == null) return;
    await _run(
      () async => (await client.searchByUrl(
        url,
      )).map(_ReverseResult.fromFuzzy).toList(),
    );
  }

  Future<void> _searchFile() async {
    final FilePickerResult? picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['jpg', 'jpeg', 'png', 'gif', 'webp'],
      withData: true,
    );
    final PlatformFile? file = picked?.files.singleOrNull;
    if (file?.bytes == null) return;
    if (_isFluffle) {
      final FluffleClient client = widget.fluffleClient ?? FluffleClient();
      await _run(
        () async => (await client.searchByImage(
          file!.bytes!,
          filename: file.name,
        )).map(_ReverseResult.fromFluffle).toList(),
      );
      return;
    }
    final FuzzySearchClient? client = _client();
    if (client == null) return;
    await _run(
      () async => (await client.searchByImage(
        file!.bytes!,
        filename: file.name,
      )).map(_ReverseResult.fromFuzzy).toList(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hideNsfw = context.watch<Settings>().hideNsfwPublished.value;
    final List<_ReverseResult> results = (_results ?? const [])
        .where((result) => !hideNsfw || !result.nsfw)
        .toList();
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(context.tr('Reverse image search'))),
      ),
      drawer: routerDrawerFor(context),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SegmentedButton<ReverseSearchEngine>(
            segments: const [
              ButtonSegment(
                value: ReverseSearchEngine.fluffle,
                icon: Icon(Icons.pets_outlined),
                label: Text('Fluffle'),
              ),
              ButtonSegment(
                value: ReverseSearchEngine.fuzzySearch,
                icon: Icon(Icons.search),
                label: Text('FuzzySearch'),
              ),
            ],
            selected: {_engine},
            onSelectionChanged: _busy
                ? null
                : (selection) => setState(() {
                    _engine = selection.single;
                    _error = null;
                    _results = null;
                  }),
          ),
          const SizedBox(height: 16),
          Text(
            _isFluffle
                ? 'Find where an image was posted (e621, Fur Affinity, '
                      'Twitter, DeviantArt and more) with Fluffle '
                      '(fluffle.xyz). No API key needed; images up to '
                      '4 MiB. A URL is downloaded on this device first.'
                : 'Find where an image was posted on FurAffinity, Weasyl, '
                      'e621 or Twitter, with FuzzySearch '
                      '(fuzzysearch.net). Search by image URL or '
                      'upload a file.',
          ),
          const SizedBox(height: 16),
          if (!_isFluffle) ...[
            TextField(
              controller: _keyController,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Your FuzzySearch API key',
                hintText: 'x-api-key',
                border: OutlineInputBorder(),
                helperText:
                    'Required by the FuzzySearch API; stored only on '
                    'this device, never sent anywhere else.',
              ),
            ),
            const SizedBox(height: 16),
          ],
          TextField(
            controller: _urlController,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Image URL',
              hintText: 'https://…/image.jpg',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _searchUrl(),
          ),
          const SizedBox(height: 12),
          // §600: the buttons under the link bar span the
          // full width like the engine selector and the
          // field above — equal halves, centered content,
          // never short buttons huddled at the left. The
          // engine site link below spans it too.
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy ? null : _searchUrl,
                  icon: const Icon(Icons.image_search),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      context.tr('Search by URL'),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _searchFile,
                  icon: const Icon(Icons.upload_file_outlined),
                  label: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      context.tr('Search by file'),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: TextButton.icon(
              onPressed: () => launch(
                _isFluffle
                    ? 'https://fluffle.xyz/'
                    : 'https://fuzzysearch.net/',
              ),
              icon: const Icon(Icons.open_in_new),
              label: Text(_isFluffle ? 'fluffle.xyz' : 'fuzzysearch.net'),
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 24),
            const Center(child: HexagonalLoadingIndicator()),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
          if (_results != null && !_busy) ...[
            const SizedBox(height: 24),
            Text(
              results.isEmpty
                  ? 'No matches found.'
                  : '${results.length} match${results.length == 1 ? '' : 'es'}, '
                        'closest first',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: customGridDelegate(
                context,
                aspectRatio: 0.72,
                spacing: 12,
              ),
              itemCount: results.length,
              itemBuilder: (context, index) =>
                  _ReverseResultCard(result: results[index]),
            ),
          ],
        ],
      ),
    );
  }
}

/// One match from either engine, for the shared grid.
class _ReverseResult {
  const _ReverseResult({
    required this.site,
    required this.artists,
    required this.detail,
    required this.nsfw,
    this.imageUrl,
    this.submissionUrl,
  });

  factory _ReverseResult.fromFuzzy(FuzzySearchResult result) => _ReverseResult(
    site: result.site,
    artists: result.artists,
    detail: [
      if (result.distance != null) 'distance ${result.distance}',
      if (result.rating != null) result.rating!,
    ].join(' · '),
    nsfw: result.nsfw,
    imageUrl: result.imageUrl,
    submissionUrl: result.submissionUrl,
  );

  factory _ReverseResult.fromFluffle(FluffleResult result) => _ReverseResult(
    site: result.platform,
    artists: result.authors,
    detail: [
      if (result.match != null) '${result.match} match',
      if (!result.isSfw) 'nsfw',
    ].join(' · '),
    nsfw: result.nsfw,
    imageUrl: result.thumbnailUrl,
    submissionUrl: result.url,
  );

  final String site;
  final List<String> artists;
  final String detail;
  final bool nsfw;
  final String? imageUrl;
  final String? submissionUrl;
}

class _ReverseResultCard extends StatelessWidget {
  const _ReverseResultCard({required this.result});

  final _ReverseResult result;

  @override
  Widget build(BuildContext context) {
    final String? submission = result.submissionUrl;
    final String? imageUrl = result.imageUrl;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        // §241: a result from an app source opens in Gallery
        // (openInlineLink resolves its post); anything else
        // keeps the article/embedded-browser route.
        onTap: submission == null
            ? null
            : () => openInlineLink(context, submission),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: imageUrl == null
                  ? const Center(child: Icon(Icons.image_outlined))
                  : CachedNetworkImage(
                      imageUrl: imageUrl,
                      fit: BoxFit.cover,
                      placeholder: (context, url) =>
                          const Center(child: Icon(Icons.image_outlined)),
                      errorWidget: (context, url, error) => const Center(
                        child: Icon(Icons.broken_image_outlined),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.site,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  if (result.artists.isNotEmpty)
                    Text(
                      result.artists.join(', '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (result.detail.isNotEmpty)
                    Text(
                      result.detail,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
