import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Opens the profile-sync dialog: import a character's safe
/// profile fields from f-list.net (by profile link, no login
/// needed — the public page is read) or from wolfery.com (your
/// own characters, with your login or a bot token).
///
/// The dialog always shows a preview of the imported fields
/// first — nothing is applied until the user taps Apply — and
/// returns the confirmed result, or `null` when cancelled.
Future<CharacterProfileSyncResult?> showCharacterProfileSyncDialog(
  BuildContext context, {
  CharacterProfileSyncSource initialSource = CharacterProfileSyncSource.fList,
}) => showDialog<CharacterProfileSyncResult>(
  context: context,
  builder: (context) =>
      _CharacterProfileSyncDialog(initialSource: initialSource),
);

enum CharacterProfileSyncSource { fList, wolfery, dndBeyond, kiln }

class _CharacterProfileSyncDialog extends StatefulWidget {
  const _CharacterProfileSyncDialog({required this.initialSource});

  final CharacterProfileSyncSource initialSource;

  @override
  State<_CharacterProfileSyncDialog> createState() =>
      _CharacterProfileSyncDialogState();
}

class _CharacterProfileSyncDialogState
    extends State<_CharacterProfileSyncDialog> {
  late CharacterProfileSyncSource _source = widget.initialSource;

  final TextEditingController _linkController = TextEditingController();
  final TextEditingController _loginController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _tokenController = TextEditingController();

  List<WolferyOwnCharacter> _wolferyCharacters = [];
  WolferyOwnCharacter? _selectedWolferyCharacter;

  CharacterProfileSyncResult? _preview;

  bool _loading = false;

  String? _error;

  @override
  void dispose() {
    _linkController.dispose();
    _loginController.dispose();
    _passwordController.dispose();
    _tokenController.dispose();
    super.dispose();
  }

  Future<void> _fetchLink() async {
    final String link = _linkController.text.trim();
    if (link.isEmpty) {
      setState(() => _error = 'Paste a profile link first.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
    });
    try {
      final CharacterProfileSyncResult result = switch (_source) {
        CharacterProfileSyncSource.dndBeyond =>
          await syncDndBeyondCharacterFromLink(link),
        CharacterProfileSyncSource.kiln => await syncKilnCharacterFromLink(
          link,
        ),
        _ => await syncFListCharacterFromLink(link),
      };
      if (!mounted) return;
      setState(() => _preview = result);
    } on CharacterProfileSyncException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _listWolferyCharacters() async {
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
      _wolferyCharacters = [];
      _selectedWolferyCharacter = null;
    });
    try {
      final List<WolferyOwnCharacter> characters =
          await listWolferyOwnCharacters(
            loginName: _loginController.text.trim(),
            password: _passwordController.text,
            botToken: _tokenController.text.trim().isEmpty
                ? null
                : _tokenController.text.trim(),
          );
      if (!mounted) return;
      setState(() => _wolferyCharacters = characters);
    } on CharacterProfileSyncException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _fetchWolferyCharacter(WolferyOwnCharacter character) async {
    setState(() {
      _loading = true;
      _error = null;
      _preview = null;
      _selectedWolferyCharacter = character;
    });
    try {
      final CharacterProfileSyncResult result = await syncWolferyCharacter(
        loginName: _loginController.text.trim(),
        password: _passwordController.text,
        botToken: _tokenController.text.trim().isEmpty
            ? null
            : _tokenController.text.trim(),
        charId: character.id,
      );
      if (!mounted) return;
      setState(() => _preview = result);
    } on CharacterProfileSyncException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Sync profile from a roleplay site'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SegmentedButton<CharacterProfileSyncSource>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: CharacterProfileSyncSource.fList,
                  label: Text('F-List'),
                ),
                ButtonSegment(
                  value: CharacterProfileSyncSource.wolfery,
                  label: Text('Wolfery'),
                ),
                ButtonSegment(
                  value: CharacterProfileSyncSource.dndBeyond,
                  label: Text('D&D Beyond'),
                ),
                ButtonSegment(
                  value: CharacterProfileSyncSource.kiln,
                  label: Text('Kiln'),
                ),
              ],
              selected: {_source},
              onSelectionChanged: _loading
                  ? null
                  : (Set<CharacterProfileSyncSource> value) => setState(() {
                      _source = value.single;
                      _error = null;
                      _preview = null;
                    }),
            ),
            const SizedBox(height: 16),
            if (_source != CharacterProfileSyncSource.wolfery) ...[
              Text(
                _source == CharacterProfileSyncSource.dndBeyond
                    ? 'Reads a public character sheet by link — no '
                          'login needed. The character privacy must '
                          'be Public; private sheets cannot be read.'
                    : _source == CharacterProfileSyncSource.kiln
                    ? 'Reads a shared/public Kiln sheet by link — '
                          'no login needed. Your own private Kiln '
                          'characters cannot be read; share the '
                          'sheet first.'
                    : 'Reads the public profile page — no login '
                          'needed. Only safe fields are imported '
                          '(name, species, gender, description, '
                          'avatar); kinks are never read.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _linkController,
                decoration: InputDecoration(
                  labelText: switch (_source) {
                    CharacterProfileSyncSource.dndBeyond =>
                      'D&D Beyond character link',
                    CharacterProfileSyncSource.kiln => 'Kiln shared sheet link',
                    _ => 'F-List profile link',
                  },
                  hintText: switch (_source) {
                    CharacterProfileSyncSource.dndBeyond =>
                      'https://www.dndbeyond.com/characters/<id>',
                    CharacterProfileSyncSource.kiln =>
                      'https://kilnrpg.com/en/charactersheet?contentID=…',
                    _ => 'https://www.f-list.net/c/character name',
                  },
                  border: const OutlineInputBorder(),
                ),
                enabled: !_loading,
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: _loading ? null : _fetchLink,
                icon: const Icon(Icons.sync),
                label: Text(_loading ? 'Fetching…' : 'Fetch profile'),
              ),
            ] else ...[
              const Text(
                'Wolfery has no public profiles: this lists your own '
                'characters. Your password is only used to log in '
                'for this sync and is never stored. A bot token '
                '(supporter accounts) works instead of a password.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _loginController,
                decoration: const InputDecoration(
                  labelText: 'Wolfery login name',
                  border: OutlineInputBorder(),
                ),
                enabled: !_loading,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _passwordController,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                enabled: !_loading,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _tokenController,
                decoration: const InputDecoration(
                  labelText: 'Bot token (optional, instead of password)',
                  hintText: 'bot.…',
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                enabled: !_loading,
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: _loading ? null : _listWolferyCharacters,
                icon: const Icon(Icons.sync),
                label: Text(_loading ? 'Connecting…' : 'List my characters'),
              ),
              if (_wolferyCharacters.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text(
                  'Your characters',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                RadioGroup<WolferyOwnCharacter>(
                  groupValue: _selectedWolferyCharacter,
                  onChanged: (WolferyOwnCharacter? value) {
                    if (_loading || value == null) return;
                    _fetchWolferyCharacter(value);
                  },
                  child: Column(
                    children: [
                      for (final WolferyOwnCharacter character
                          in _wolferyCharacters)
                        RadioListTile<WolferyOwnCharacter>(
                          title: Text(character.name),
                          value: character,
                        ),
                    ],
                  ),
                ),
              ],
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            if (_preview != null) ...[
              const SizedBox(height: 16),
              _PreviewCard(result: _preview!),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _preview == null
              ? null
              : () => Navigator.of(context).pop(_preview),
          child: const Text('Apply to character'),
        ),
      ],
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.result});

  final CharacterProfileSyncResult result;

  @override
  Widget build(BuildContext context) {
    final List<(String, String)> rows = [
      ('Name', result.name),
      ('Species', result.species),
      ('Gender', result.genderIdentity),
      ('Sexuality', result.sexuality),
      ('Pronouns', result.pronouns),
      ('Description', result.description),
      ('Lore (Wolfery about)', result.lore),
      ('Avatar', result.images.isEmpty ? '' : result.images.first.path),
      (
        'Images',
        result.images.length > 1 ? '${result.images.length} images' : '',
      ),
      ('Appearance', result.appearance),
      (
        'Overview blocks',
        result.infoBlocks.isEmpty
            ? ''
            : '${result.infoBlocks.length} wiki-style blocks',
      ),
      (
        'Roleplay preferences',
        result.roleplayBlocks.isEmpty ? '' : 'Imported to Roleplay column',
      ),
      ('Kinks (Fave/Yes/Maybe/No)', result.nsfwFetishes),
      ('Roleplay tags (preview only, not applied)', result.tags.join(', ')),
      ('Roleplay system', result.roleplaySystem),
      (
        'Roleplay skills',
        result.roleplaySkills.map((skill) => skill.name).join(', '),
      ),
      ('Currency', result.roleplayCurrency),
      ('Allies', result.roleplayAllies),
      ('Enemies', result.roleplayEnemies),
      ('Personality', result.personality),
      ('Inventory', result.inventory),
    ].where((row) => row.$2.isNotEmpty).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Preview — from ${result.source}',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (result.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Text(
                'Check the description before applying — it may '
                'contain adult content.',
                style: TextStyle(fontStyle: FontStyle.italic),
              ),
            ],
            const SizedBox(height: 8),
            for (final (String, String) row in rows) ...[
              Text(row.$1, style: const TextStyle(fontWeight: FontWeight.bold)),
              Text(
                row.$2,
                maxLines: row.$1 == 'Description' ? 8 : 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 8),
            ],
            if (result.imageRid != null)
              Text(
                'Wolfery image ${result.imageRid} could not be '
                'resolved to a URL, so no image was imported.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}
