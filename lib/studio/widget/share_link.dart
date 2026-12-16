import 'package:e1547/shared/data/l10n.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// Options for a link shared into FluffyHoofs from another app:
/// open it as a post, or import it into Stories, Characters,
/// Materials or the feeds. An unrecognized link shows the
/// invalid-link notice instead, with a button to the
/// "How to use?" guide (task 8).
Future<void> showSharedLinkOptions(
  BuildContext context, {
  required String url,
  required Future<bool> Function(Uri url) ensureIdentity,
}) async {
  final Link? parsed = const E621LinkParser().parse(url);
  final bool isFeedLike =
      isFanficImportInput(url) ||
      url.endsWith('.xml') ||
      url.endsWith('.rss') ||
      url.contains('/feed');
  if (parsed == null && !isFeedLike) {
    final NavigatorState navigator = Navigator.of(context);
    final bool? guide = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Enlace no válido'),
        content: Text('FluffyHoofs no reconoce este enlace:\n$url'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cerrar'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.help_outline),
            label: Text(context.tr('How to use?')),
          ),
        ],
      ),
    );
    if (guide == true) {
      await navigator.push(
        MaterialPageRoute(builder: (context) => const HowToUsePage()),
      );
    }
    return;
  }
  final String? choice = await showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('FluffyHoofs'),
      children: [
        if (parsed != null)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop('open'),
            child: const ListTile(
              leading: Icon(Icons.open_in_new),
              title: Text('Abrir post'),
            ),
          ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('stories'),
          child: ListTile(
            leading: Icon(Icons.menu_book),
            title: Text(context.tr('Importar a Stories')),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('characters'),
          child: const ListTile(
            leading: Icon(Icons.person_add),
            title: Text('Importar a Characters'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('materials'),
          child: const ListTile(
            leading: Icon(Icons.inventory_2),
            title: Text('Importar a Materials'),
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(context).pop('feed'),
          child: const ListTile(
            leading: Icon(Icons.rss_feed),
            title: Text('Añadir al feed'),
          ),
        ),
      ],
    ),
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'open':
      final Uri? uri = Uri.tryParse(url);
      if (uri != null) await ensureIdentity(uri);
      if (context.mounted) {
        const E621LinkParser().open(context, url);
      }
    case 'stories':
      await showFanficImportDialog(context, initialInput: url);
    case 'characters':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => CharacterEditorPage(initialDescription: url),
        ),
      );
    case 'materials':
      // Materials exists as a library; the shop-source import
      // is task 5, so for now the link prefills a new material.
      await showMaterialEditDialog(context, initialLink: url);
    case 'feed':
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (context) => FeedsManagePage(initialUrl: url),
        ),
      );
  }
}
