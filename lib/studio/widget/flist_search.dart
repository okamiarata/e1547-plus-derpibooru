import 'package:e1547/identity/identity.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Search F-List characters and import the chosen profile
/// with the full F-List importer (preview first, like link
/// import). The query is passed to F-List unchanged, so the
/// syntax from the F-list Search Reference
/// (https://wiki.f-list.net/F-list_Search_Reference) applies.
/// Search uses the saved F-List website session when one is
/// connected (cookies only to f-list.net); public profile
/// import by link needs none.
Future<CharacterProfileSyncResult?> showFListSearchPage(
  BuildContext context,
) async {
  // F-List characters are NSFW by definition: searching or
  // importing them with NSFW off asks first (activate/cancel).
  if (!await passNsfwGate(context)) return null;
  if (!context.mounted) return null;
  return Navigator.of(context).push<CharacterProfileSyncResult>(
    MaterialPageRoute(builder: (context) => const FListSearchPage()),
  );
}

class FListSearchPage extends StatefulWidget {
  const FListSearchPage({super.key});

  @override
  State<FListSearchPage> createState() => _FListSearchPageState();
}

class _FListSearchPageState extends State<FListSearchPage> {
  /// Automatic sign-in offered at most once per app run.
  static bool _autoSessionOffered = false;
  final TextEditingController _queryController = TextEditingController();
  List<FListSearchResult> _results = const [];
  String? _nextUrl;
  bool _loading = false;
  bool _searched = false;
  String? _error;

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  Future<void> _search({bool more = false}) async {
    final String query = _queryController.text.trim();
    if (query.isEmpty && !more) {
      setState(() => _error = 'Type a name or F-List search syntax first.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      if (!more) {
        _results = const [];
        _nextUrl = null;
        _searched = false;
      }
    });
    try {
      final Identity? fListIdentity = await _fListIdentity();
      final FListSearchResultsPage page = await searchFListCharacters(
        query,
        nextUrl: more ? _nextUrl : null,
        cookieHeader:
            fListIdentity?.headers?['Cookie'] ??
            fListIdentity?.headers?['cookie'],
      );
      if (!mounted) return;
      setState(() {
        _results = more ? [..._results, ...page.results] : page.results;
        _nextUrl = page.nextUrl;
        _searched = true;
      });
    } on CharacterProfileSyncException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
      if (!_autoSessionOffered && e.message.contains('website session')) {
        _autoSessionOffered = true;
        await _openSession();
      }
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<Identity?> _fListIdentity() async {
    try {
      final List<Identity> identities = await context
          .read<IdentityClient>()
          .all();
      for (final Identity identity in identities) {
        if (isFListHost(identity.host) && hasFListSession(identity.headers)) {
          return identity;
        }
      }
      for (final Identity identity in identities) {
        if (isFListHost(identity.host)) return identity;
      }
    } on Object {
      // Guest search still tries.
    }
    return null;
  }

  Future<void> _openSession() async {
    final Identity? identity = await _fListIdentity();
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => identity == null
            ? const IdentityPage(
                initialHost: 'f-list.net',
                activateOnCreate: false,
              )
            : hostSessionCapturePage(context, identity),
      ),
    );
  }

  Future<void> _import(FListSearchResult result) async {
    final CharacterProfileSyncResult? imported =
        await showCharacterProfileSyncDialog(
          context,
          initialLink: result.link,
          autoFetch: true,
        );
    if (imported == null || !mounted) return;
    Navigator.of(context).pop(imported);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Search F-List')),
      ),
      drawer: const RouterDrawer(),
      body: ValueListenableBuilder<bool>(
        valueListenable: context.read<Settings>().hideNsfwPublished,
        builder: (context, hideNsfw, _) {
          if (hideNsfw) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'F-List is an adult character directory and '
                  '“Hide NSFW works” is on in Settings, so '
                  'search is hidden. Turn it off to search.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: _queryController,
                      decoration: const InputDecoration(
                        labelText: 'Search F-List',
                        hintText: 'Name, or F-List search syntax',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                      ),
                      textInputAction: TextInputAction.search,
                      onSubmitted: (_) => _search(),
                      enabled: !_loading,
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Your query is sent to F-List unchanged — '
                      'fields, operators and filters from the '
                      'F-list Search Reference apply. '
                      'https://wiki.f-list.net/F-list_Search_Reference',
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: _loading ? null : () => _search(),
                      icon: const Icon(Icons.search),
                      label: Text(_loading ? 'Searching…' : 'Search'),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Expanded(child: _body()),
            ],
          );
        },
      ),
    );
  }

  Widget _body() {
    if (_loading && _results.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_searched && _results.isEmpty && _error == null) {
      return const Center(child: Text('No characters found on F-List.'));
    }
    if (_results.isEmpty) {
      return const Center(
        child: Text('Search by name or F-List search syntax.'),
      );
    }
    return ListView.builder(
      itemCount: _results.length + (_nextUrl == null ? 0 : 1),
      itemBuilder: (context, index) {
        if (index == _results.length) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton.tonal(
              onPressed: _loading ? null : () => _search(more: true),
              child: Text(_loading ? 'Loading…' : 'Load more'),
            ),
          );
        }
        final FListSearchResult result = _results[index];
        return ListTile(
          leading: SizedBox(
            width: 48,
            height: 48,
            child: result.avatarUrl == null
                ? const Icon(Icons.person)
                : ClipOval(
                    child: Image.network(
                      result.avatarUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stack) =>
                          const Icon(Icons.person),
                    ),
                  ),
          ),
          title: Text(result.name),
          subtitle: result.subtitle == null ? null : Text(result.subtitle!),
          trailing: const Icon(Icons.download),
          onTap: () => _import(result),
        );
      },
    );
  }
}
