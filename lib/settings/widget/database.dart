import 'dart:io';
import 'dart:typed_data';

import 'package:e1547/app/app.dart';
import 'package:e1547/app/widget/initialize.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/settings/data/google_calendar_tasks.dart';
import 'package:e1547/settings/data/google_drive_sync.dart';
import 'package:e1547/settings/data/webdav_sync.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/studio_repository.dart';
import 'package:e1547/studio/data/studio_task.dart';
import 'package:file_picker/file_picker.dart';
import 'package:filesize/filesize.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart' as urls;

typedef DatabaseInfo = ({String name, String size});

final _logger = Logger('DbManagement');

class DatabaseManagementPage extends StatelessWidget {
  const DatabaseManagementPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(leading: PageCloseButton()),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ListView(
          padding: defaultActionListPadding.add(
            LimitedWidthLayout.of(context).padding,
          ),
          children: const [
            DatabaseInfoDisplay(),
            SizedBox(height: 64),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: Card(
                child: Column(
                  children: [DatabaseExportTile(), DatabaseImportTile()],
                ),
              ),
            ),
            SizedBox(height: 32),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: 32),
              child: WebDavSyncSection(),
            ),
            SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}

class DatabaseInfoDisplay extends StatelessWidget {
  const DatabaseInfoDisplay({super.key});

  Future<DatabaseInfo> _loadDatabaseInfo() async {
    final dbPath = await getAppDatabasePath();
    final dbFile = File(dbPath);

    final name = dbPath.split(Platform.pathSeparator).last;
    final size = dbFile.existsSync()
        ? filesize(dbFile.lengthSync())
        : 'Unknown';

    return (name: name, size: size);
  }

  @override
  Widget build(BuildContext context) {
    return SubFuture<DatabaseInfo>(
      create: _loadDatabaseInfo,
      builder: (context, snapshot) {
        final dbInfo =
            snapshot.data ??
            (snapshot.error != null
                ? (name: 'Error loading database', size: 'N/A')
                : (name: 'Loading...', size: '...'));

        return Center(
          child: Column(
            children: [
              const SizedBox(height: 32),
              CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.surface,
                foregroundColor: Theme.of(context).colorScheme.primary,
                radius: 64,
                child: const Icon(Icons.storage, size: 64),
              ),
              const SizedBox(height: 16),
              Text(dbInfo.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Dimmed(
                child: Text(
                  dbInfo.size,
                  style: Theme.of(context).textTheme.bodyLarge,
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        );
      },
    );
  }
}

class DatabaseExportTile extends StatelessWidget {
  const DatabaseExportTile({super.key});

  Future<void> _exportDatabase(BuildContext context) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    try {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.all(4),
                child: SizedBox(
                  height: 28,
                  width: 28,
                  child: HexagonalLoadingIndicator(),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(context.tr('Exporting database...')),
              ),
            ],
          ),
        ),
      );

      final dbPath = await getAppDatabasePath();
      final dbFile = File(dbPath);
      if (!dbFile.existsSync()) {
        throw Exception('Database file does not exist');
      }

      String? outputFile = await FilePicker.platform.saveFile(
        dialogTitle: 'Export Database',
        fileName: 'e1547_database_backup.db',
        type: FileType.custom,
        allowedExtensions: ['db'],
        bytes: await dbFile.readAsBytes(),
      );

      navigator.pop();
      if (outputFile != null) {
        messenger.showSnackBar(
          SnackBar(content: Text(context.tr('Database exported successfully'))),
        );
      }
    } on Exception catch (e) {
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text(context.tr('Export failed'))),
      );
      _logger.warn('Database export failed', null, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.file_download),
      title: Text(context.tr('Export')),
      subtitle: Text(
        context.tr('Save a backup copy of your database'),
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _exportDatabase(context),
    );
  }
}

class DatabaseImportTile extends StatelessWidget {
  const DatabaseImportTile({super.key});

  Future<void> _importDatabase(BuildContext context) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await _showImportWarning(context);
    if (!confirmed) return;

    try {
      // iOS needs custom file type declarations but we are lazy so we pick any
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        dialogTitle: 'Import Database',
        type: Platform.isIOS ? FileType.any : FileType.custom,
        allowedExtensions: Platform.isIOS ? null : ['db'],
      );

      final path = result?.files.single.path;

      if (path == null) return;
      if (!context.mounted) return;

      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          content: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.all(4),
                child: SizedBox(
                  height: 28,
                  width: 28,
                  child: HexagonalLoadingIndicator(),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(context.tr('Importing database...')),
              ),
            ],
          ),
        ),
      );

      try {
        await stageDbImport(path, '${await getAppDatabasePath()}.new');
      } on DatabaseImportException catch (e) {
        navigator.pop();
        messenger.showSnackBar(
          SnackBar(content: Text('Invalid database file: ${e.inner}')),
        );
        _logger.warn('Database validation failed', null, e.inner);
        return;
      }

      navigator.pop();
      if (context.mounted) {
        await _showRestartDialog(context);
      }
    } on Exception catch (e) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('Import failed: $e')));
    }
  }

  Future<bool> _showImportWarning(BuildContext context) => showDialog<bool>(
    context: context,
    builder: (context) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: AlertDialog(
          title: Text(context.tr('Import Database')),
          content: Text(
            context.tr(
              'This will replace your current database. \nAll data will be lost. This cannot be undone!',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.tr('CANCEL')),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              child: Text(context.tr('IMPORT')),
            ),
          ],
        ),
      ),
    ),
  ).then((value) => value ?? false);

  Future<void> _showRestartDialog(BuildContext context) => showDialog(
    context: context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      title: Text(context.tr('Restart Required')),
      content: Text(context.tr('The app needs to restart to apply changes.')),
      actions: [
        TextButton(
          onPressed: () => AppInit.of(context).reinitialize(),
          child: Text(context.tr('RESTART NOW')),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.file_upload),
      title: Text(context.tr('Import')),
      subtitle: Text(
        context.tr('Replace current database with imported one'),
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _importDatabase(context),
    );
  }
}

/// §290 — WebDAV sync section. This page is English-only, so the
/// section follows the same pattern. Uploads are always encrypted
/// with the passphrase (never stored); sessions are excluded unless
/// the switch is on, which also requires the passphrase. There is
/// no multi-device merge: generations are immutable, a conflict
/// keeps both copies and is shown here, never overwritten silently.
class WebDavSyncSection extends StatefulWidget {
  const WebDavSyncSection({super.key});

  @override
  State<WebDavSyncSection> createState() => _WebDavSyncSectionState();
}

class _WebDavSyncSectionState extends State<WebDavSyncSection> {
  final TextEditingController _url = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _passphrase = TextEditingController();
  bool _includeSessions = false;
  WebDavStorageMode _storageMode = WebDavStorageMode.manual;
  bool _busy = false;
  String _status = 'Not synced from this device yet.';
  bool _loaded = false;

  // §292 Google Drive backup (shares passphrase / Include sessions /
  // storage mode with WebDAV; §317 the passphrase field also
  // appears in the Google card, same controller, never stored).
  final TextEditingController _googleWebClientId = TextEditingController();
  final TextEditingController _googleDesktopClientId = TextEditingController();
  final TextEditingController _googleDesktopSecret = TextEditingController();
  String _googleStatus = 'Not connected to Google Drive.';
  String? _googleAccountLabel;
  static String? _googleInitializedWebClientId;
  static GoogleSignInAccount? _googleAndroidAccount;

  // §310 Google Calendar + Tasks (separate switches/scopes).
  bool _googleCalendarEnabled = false;
  bool _googleTasksEnabled = false;
  String _googleSyncStatus = 'Calendar/Tasks sync is off.';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    final preferences = context.read<AppStorage>().preferences;
    _url.text = preferences.getString(WebDavSyncPrefs.url) ?? '';
    _username.text = preferences.getString(WebDavSyncPrefs.username) ?? '';
    _password.text = preferences.getString(WebDavSyncPrefs.password) ?? '';
    _includeSessions =
        preferences.getBool(WebDavSyncPrefs.includeSessions) ?? false;
    _storageMode = WebDavStorageMode.fromStorage(
      preferences.getString(WebDavSyncPrefs.storageMode),
    );
    final String? last = preferences.getString(WebDavSyncPrefs.lastGeneration);
    final String? at = preferences.getString(WebDavSyncPrefs.lastSyncAt);
    if (last != null) {
      _status = 'Last generation: $last${at != null ? ' ($at)' : ''}';
    }
    _googleWebClientId.text =
        preferences.getString(GoogleDriveSyncPrefs.webClientId) ?? '';
    _googleDesktopClientId.text =
        preferences.getString(GoogleDriveSyncPrefs.desktopClientId) ?? '';
    _googleDesktopSecret.text =
        preferences.getString(GoogleDriveSyncPrefs.desktopClientSecret) ?? '';
    _googleAccountLabel = preferences.getString(
      GoogleDriveSyncPrefs.accountEmail,
    );
    final String? googleLast = preferences.getString(
      GoogleDriveSyncPrefs.lastGeneration,
    );
    final String? googleAt = preferences.getString(
      GoogleDriveSyncPrefs.lastSyncAt,
    );
    if (_googleAccountLabel != null) {
      _googleStatus = 'Connected as $_googleAccountLabel.';
    }
    if (googleLast != null) {
      _googleStatus =
          'Last Drive generation: $googleLast'
          '${googleAt != null ? ' ($googleAt)' : ''}';
    }
    _googleCalendarEnabled =
        preferences.getBool(GoogleSyncPrefs.calendarEnabled) ?? false;
    _googleTasksEnabled =
        preferences.getBool(GoogleSyncPrefs.tasksEnabled) ?? false;
    final String? syncAt = preferences.getString(GoogleSyncPrefs.lastSyncAt);
    if (_googleCalendarEnabled || _googleTasksEnabled) {
      _googleSyncStatus = syncAt == null
          ? 'Enabled; not synced yet from this device.'
          : 'Last Calendar/Tasks sync: $syncAt';
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    _passphrase.dispose();
    _googleWebClientId.dispose();
    _googleDesktopClientId.dispose();
    _googleDesktopSecret.dispose();
    super.dispose();
  }

  void _show(String message) {
    if (!mounted) return;
    setState(() => _status = message);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showGoogle(String message) {
    if (!mounted) return;
    setState(() => _googleStatus = message);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on WebDavConflictException catch (e) {
      _show(e.message);
    } on WebDavSyncException catch (e) {
      _show(e.message);
    } on GoogleDriveSyncException catch (e) {
      _showGoogle(e.message);
    } on Exception catch (e) {
      _logger.warn('Database sync failed', null, e);
      _show('Database sync failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  WebDavConfig _config() => WebDavConfig(
    baseUrl: _url.text,
    username: _username.text.trim(),
    password: _password.text,
  );

  Future<void> _saveSettings() async {
    final WebDavConfig config = _config();
    final preferences = context.read<AppStorage>().preferences;
    await preferences.setString(WebDavSyncPrefs.url, _url.text.trim());
    await preferences.setString(
      WebDavSyncPrefs.username,
      _username.text.trim(),
    );
    await preferences.setString(WebDavSyncPrefs.password, _password.text);
    await preferences.setBool(
      WebDavSyncPrefs.includeSessions,
      _includeSessions,
    );
    await preferences.setString(
      WebDavSyncPrefs.storageMode,
      _storageMode.storageValue,
    );
    _show(
      config.isPlainHttp
          ? 'Saved. Warning: plain HTTP on a local address — the app '
                'password and backup travel unencrypted on your network.'
          : 'WebDAV settings saved.',
    );
  }

  Future<Uint8List> _buildBundle({
    required String generation,
    required String? parent,
    bool? includeSessions,
  }) async {
    final bool sessions = includeSessions ?? _includeSessions;
    final AppStorage storage = context.read<AppStorage>();
    final Directory support = await getApplicationSupportDirectory();
    final Uint8List snapshot = await snapshotDatabase(
      runStatement: storage.sqlite.customStatement,
      runSelect: (String sql) async =>
          (await storage.sqlite.customSelect(sql).get())
              .map((row) => row.data.cast<String, Object?>())
              .toList(),
      tempPath: p.join(support.path, 'webdav_snapshot_tmp.db'),
      includeSessions: sessions,
    );
    return buildBackupBundle(
      dbSnapshotBytes: snapshot,
      preferences: {
        for (final String key in storage.preferences.getKeys())
          key: storage.preferences.get(key),
      },
      files: await collectLocalFiles(support),
      generation: generation,
      parent: parent,
      device: webDavDeviceLabel(storage.preferences),
      schemaVersion: storage.sqlite.schemaVersion,
      includesSessions: sessions,
    );
  }

  Future<void> _syncNow() => _run(() async {
    if (_passphrase.text.isEmpty) {
      throw WebDavSyncException(
        'Enter a passphrase: uploads to WebDAV are always encrypted, '
        'and including sessions requires it too.',
      );
    }
    final preferences = context.read<AppStorage>().preferences;
    await _saveSettingsQuiet();
    final String? knownParent = preferences.getString(
      WebDavSyncPrefs.lastGeneration,
    );
    final String generation = newGenerationId();
    final Uint8List bundle = await _buildBundle(
      generation: generation,
      parent: knownParent,
    );
    final Uint8List encrypted = encryptBundleBytes(bundle, _passphrase.text);
    final WebDavUploadResult result = await WebDavClient(_config())
        .uploadGeneration(
          encryptedBytes: encrypted,
          generation: generation,
          parent: knownParent,
          knownParent: knownParent,
          device: webDavDeviceLabel(preferences),
        );
    await preferences.setString(
      WebDavSyncPrefs.lastGeneration,
      result.pointer.generation,
    );
    await preferences.setString(
      WebDavSyncPrefs.lastSyncAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    String modeNote = '';
    final Directory support = await getApplicationSupportDirectory();
    if (_storageMode.keepsLocalBackup) {
      await saveLocalBackupCopy(
        supportDir: support,
        generation: result.pointer.generation,
        encryptedBytes: encrypted,
      );
      modeNote =
          ' Encrypted local backup copy kept on this device '
          '(newest $webDavRetainedGenerations).';
    } else if (_storageMode.purgesLocalBackups) {
      // Only after the verified upload: WebDAV now holds the only
      // backup copy.
      final int removed = await purgeLocalBackupCopies(
        support,
        preservePreRestore: File(
          '${await getAppDatabasePath()}.new',
        ).existsSync(),
      );
      modeNote =
          ' Online database: removed $removed local backup '
          'cop${removed == 1 ? 'y' : 'ies'}; WebDAV holds the only '
          'backup.';
    }
    _show(
      'Uploaded generation ${result.pointer.generation} '
      '(${filesize(encrypted.length)} encrypted).$modeNote'
      '${result.warnings.isEmpty ? '' : ' ${result.warnings.join(' ')}'}',
    );
  });

  Future<void> _saveSettingsQuiet() async {
    final preferences = context.read<AppStorage>().preferences;
    await preferences.setString(WebDavSyncPrefs.url, _url.text.trim());
    await preferences.setString(
      WebDavSyncPrefs.username,
      _username.text.trim(),
    );
    await preferences.setString(WebDavSyncPrefs.password, _password.text);
    await preferences.setBool(
      WebDavSyncPrefs.includeSessions,
      _includeSessions,
    );
    await preferences.setString(
      WebDavSyncPrefs.storageMode,
      _storageMode.storageValue,
    );
  }

  Future<bool> _confirmRestore(String what) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Restore backup')),
        content: Text(
          'Restore $what? A local backup of the current state is '
          'saved first. Files and preferences apply immediately; the '
          'database swaps when the app restarts.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(context.tr('CANCEL')),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(context.tr('RESTORE')),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _applyBundle(
    ParsedBackup backup,
    String? generation, {
    bool googleDrive = false,
  }) async {
    final AppStorage storage = context.read<AppStorage>();
    final Directory support = await getApplicationSupportDirectory();
    // Local safety copy of the current state before touching anything
    // (sessions stripped; stays in private app storage).
    final String stamp = newGenerationId();
    final Uint8List safety = await _buildBundle(
      includeSessions: false,
      generation: 'pre-restore-$stamp',
      parent: storage.preferences.getString(WebDavSyncPrefs.lastGeneration),
    );
    await File(
      p.join(support.path, 'pre-restore-$stamp$backupFileExtension'),
    ).writeAsBytes(safety, flush: true);
    await applyRestoredBundle(
      backup: backup,
      supportDir: support,
      currentSchemaVersion: storage.sqlite.schemaVersion,
      preferences: storage.preferences,
      stageDb: (String stagedPath) async =>
          stageDbImport(stagedPath, '${await getAppDatabasePath()}.new'),
      rollbackStagedDb: () async {
        final String target = '${await getAppDatabasePath()}.new';
        for (final String path in [target, '$target.tmp']) {
          final File f = File(path);
          if (f.existsSync()) await f.delete();
        }
      },
    );
    if (generation != null) {
      await storage.preferences.setString(
        googleDrive
            ? GoogleDriveSyncPrefs.lastGeneration
            : WebDavSyncPrefs.lastGeneration,
        generation,
      );
      await storage.preferences.setString(
        googleDrive
            ? GoogleDriveSyncPrefs.lastSyncAt
            : WebDavSyncPrefs.lastSyncAt,
        DateTime.now().toUtc().toIso8601String(),
      );
    }
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Restart Required')),
        content: Text(
          context.tr(
            'Backup restored. The app needs to restart to apply the database.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => AppInit.of(context).reinitialize(),
            child: Text(context.tr('RESTART NOW')),
          ),
        ],
      ),
    );
  }

  Future<void> _restoreLatest() => _run(() async {
    if (_passphrase.text.isEmpty) {
      throw WebDavSyncException(
        'Enter the passphrase used when the backup was uploaded.',
      );
    }
    final ({LatestPointer pointer, Uint8List bytes}) downloaded =
        await WebDavClient(_config()).downloadLatest();
    final ParsedBackup backup = parseBackupBundle(
      decryptBundleBytes(downloaded.bytes, _passphrase.text),
    );
    if (!mounted) return;
    final bool confirmed = await _confirmRestore(
      'generation ${downloaded.pointer.generation} from '
      '${downloaded.pointer.device}',
    );
    if (!confirmed) return;
    await _applyBundle(backup, downloaded.pointer.generation);
  });

  Future<void> _restoreLocalBackup() => _run(() async {
    if (_passphrase.text.isEmpty) {
      throw WebDavSyncException(
        'Enter the passphrase used when the backup was uploaded.',
      );
    }
    final Directory support = await getApplicationSupportDirectory();
    final ({String generation, Uint8List bytes})? local =
        await readNewestLocalBackup(support);
    if (local == null) {
      throw WebDavSyncException(
        'No local backup copy is kept on this device yet. Sync once '
        'with "Online + local backup" to create one.',
      );
    }
    final ParsedBackup backup = parseBackupBundle(
      decryptBundleBytes(local.bytes, _passphrase.text),
    );
    if (!mounted) return;
    final bool confirmed = await _confirmRestore(
      'local backup generation ${local.generation}',
    );
    if (!confirmed) return;
    await _applyBundle(backup, local.generation);
  });

  Future<void> _exportLocal() => _run(() async {
    if (_includeSessions && _passphrase.text.isEmpty) {
      throw WebDavSyncException(
        'Including sessions requires a passphrase, even for a local '
        'export.',
      );
    }
    final preferences = context.read<AppStorage>().preferences;
    final String generation = newGenerationId();
    Uint8List bundle = await _buildBundle(
      generation: generation,
      parent: preferences.getString(WebDavSyncPrefs.lastGeneration),
    );
    if (_passphrase.text.isNotEmpty) {
      bundle = encryptBundleBytes(bundle, _passphrase.text);
    }
    final String? output = await FilePicker.platform.saveFile(
      dialogTitle: 'Export backup bundle',
      fileName: 'fluffyhoof-$generation$backupFileExtension',
      type: FileType.custom,
      allowedExtensions: ['fluffyhoof-backup'],
      bytes: bundle,
    );
    if (output != null) {
      _show(
        _passphrase.text.isEmpty
            ? 'Exported unencrypted local backup (sessions excluded). '
                  'Keep it somewhere private.'
            : 'Exported encrypted local backup.',
      );
    }
  });

  Future<void> _importLocal() => _run(() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Import backup bundle',
    );
    final String? path = result?.files.single.path;
    if (path == null) return;
    Uint8List bytes = await File(path).readAsBytes();
    if (isEncryptedBundle(bytes)) {
      if (_passphrase.text.isEmpty) {
        throw WebDavSyncException(
          'This backup is encrypted; enter its passphrase first.',
        );
      }
      bytes = decryptBundleBytes(bytes, _passphrase.text);
    }
    final ParsedBackup backup = parseBackupBundle(bytes);
    if (!mounted) return;
    final bool confirmed = await _confirmRestore(
      'generation ${backup.manifest.generation} from '
      '${backup.manifest.device}',
    );
    if (!confirmed) return;
    await _applyBundle(backup, backup.manifest.generation);
  });

  // ---------------------------------------------------------------------
  // §292 Google Drive backup
  // ---------------------------------------------------------------------

  Future<void> _saveGoogleSettings() async {
    final preferences = context.read<AppStorage>().preferences;
    await preferences.setString(
      GoogleDriveSyncPrefs.webClientId,
      _googleWebClientId.text.trim(),
    );
    await preferences.setString(
      GoogleDriveSyncPrefs.desktopClientId,
      _googleDesktopClientId.text.trim(),
    );
    await preferences.setString(
      GoogleDriveSyncPrefs.desktopClientSecret,
      _googleDesktopSecret.text,
    );
    await preferences.setBool(
      WebDavSyncPrefs.includeSessions,
      _includeSessions,
    );
    await preferences.setString(
      WebDavSyncPrefs.storageMode,
      _storageMode.storageValue,
    );
    _showGoogle('Google Drive settings saved.');
  }

  String get _effectiveWebClientId => googleDriveOfficialWebClientId.isNotEmpty
      ? googleDriveOfficialWebClientId
      : _googleWebClientId.text;

  String get _effectiveDesktopClientId =>
      googleDriveOfficialDesktopClientId.isNotEmpty
      ? googleDriveOfficialDesktopClientId
      : _googleDesktopClientId.text;

  Future<String> _googleAccessToken({bool forceRefresh = false}) =>
      _googleAccessTokenForScope(
        googleDriveAppDataScope,
        forceRefresh: forceRefresh,
      );

  /// §310: one token provider per feature scope. Android
  /// authorizes each scope only when its feature is used;
  /// desktop tokens carry the scopes granted at sign-in, so
  /// enabling Calendar/Tasks there re-runs the browser sign-in
  /// with the added scopes (see [_enableGoogleSyncScope]).
  Future<String> _googleAccessTokenForScope(
    String scope, {
    bool forceRefresh = false,
  }) async {
    if (Platform.isAndroid) {
      final String webClientId = requireGoogleClientId(
        _effectiveWebClientId,
        'Web',
      );
      try {
        if (_googleInitializedWebClientId == null) {
          await GoogleSignIn.instance.initialize(serverClientId: webClientId);
          _googleInitializedWebClientId = webClientId;
        } else if (_googleInitializedWebClientId != webClientId) {
          throw GoogleDriveSyncException(
            'The Web client ID changed after Google sign-in was '
            'initialized. Restart the app to use the new ID.',
          );
        }
        GoogleSignInAccount? account = _googleAndroidAccount;
        account ??= await GoogleSignIn.instance.authenticate(
          scopeHint: [scope],
        );
        _googleAndroidAccount = account;
        final GoogleSignInClientAuthorization? existing = forceRefresh
            ? null
            : await account.authorizationClient.authorizationForScopes([scope]);
        final GoogleSignInClientAuthorization authorization =
            existing ??
            await account.authorizationClient.authorizeScopes([scope]);
        if (mounted && _googleAccountLabel != account.email) {
          setState(() => _googleAccountLabel = account!.email);
          await context.read<AppStorage>().preferences.setString(
            GoogleDriveSyncPrefs.accountEmail,
            account.email,
          );
        }
        return authorization.accessToken;
      } on GoogleDriveSyncException {
        rethrow;
      } on GoogleSignInException catch (e) {
        throw GoogleDriveSyncException(
          'Google sign-in failed (${e.code.name}'
          '${e.description == null ? '' : ': ${e.description}'}). '
          'Check the Web client ID, the Android OAuth client for '
          'package net.e1547 with this build\'s SHA-1, and that the '
          'Drive/Calendar/Tasks APIs are enabled with their scopes '
          'added to the consent screen.',
        );
      }
    }
    if (Platform.isWindows || Platform.isLinux) {
      final preferences = context.read<AppStorage>().preferences;
      final String? refresh = preferences.getString(
        GoogleDriveSyncPrefs.refreshToken,
      );
      if (refresh == null || refresh.isEmpty) {
        throw GoogleDriveSyncException(
          'Sign in with Google first (button below).',
        );
      }
      final String? access = preferences.getString(
        GoogleDriveSyncPrefs.accessToken,
      );
      final DateTime? expiry = DateTime.tryParse(
        preferences.getString(GoogleDriveSyncPrefs.accessTokenExpiry) ?? '',
      );
      if (!forceRefresh &&
          access != null &&
          access.isNotEmpty &&
          expiry != null &&
          DateTime.now().toUtc().isBefore(
            expiry.subtract(const Duration(minutes: 1)),
          )) {
        return access;
      }
      final GoogleOAuthTokens tokens = await refreshGoogleDesktopToken(
        clientId: requireGoogleClientId(_effectiveDesktopClientId, 'Desktop'),
        clientSecret: _googleDesktopSecret.text,
        refreshToken: refresh,
      );
      await _storeDesktopTokens(tokens);
      return tokens.accessToken;
    }
    throw GoogleDriveSyncException(
      'Google Drive sign-in is available on Android and desktop '
      '(Windows/Linux) in this build.',
    );
  }

  Future<void> _storeDesktopTokens(GoogleOAuthTokens tokens) async {
    final preferences = context.read<AppStorage>().preferences;
    await preferences.setString(
      GoogleDriveSyncPrefs.accessToken,
      tokens.accessToken,
    );
    if (tokens.refreshToken != null) {
      await preferences.setString(
        GoogleDriveSyncPrefs.refreshToken,
        tokens.refreshToken!,
      );
    }
    await preferences.setString(
      GoogleDriveSyncPrefs.accessTokenExpiry,
      tokens.expiresAtUtc.toIso8601String(),
    );
  }

  Future<void> _googleSignIn() => _run(() async {
    await _saveGoogleSettingsQuiet();
    if (Platform.isAndroid) {
      await _googleAccessToken(forceRefresh: true);
      _showGoogle(
        'Connected to Google Drive as '
        '${_googleAccountLabel ?? 'your Google account'} '
        '(appDataFolder only).',
      );
      return;
    }
    if (Platform.isWindows || Platform.isLinux) {
      final GoogleOAuthTokens tokens = await signInGoogleDesktop(
        clientId: requireGoogleClientId(_effectiveDesktopClientId, 'Desktop'),
        clientSecret: _googleDesktopSecret.text,
        launchUrl: (Uri uri) =>
            urls.launchUrl(uri, mode: urls.LaunchMode.externalApplication),
      );
      await _storeDesktopTokens(tokens);
      if (!mounted) return;
      final preferences = context.read<AppStorage>().preferences;
      await preferences.setString(
        GoogleDriveSyncPrefs.accountEmail,
        'Google account (desktop)',
      );
      if (mounted) {
        setState(() => _googleAccountLabel = 'Google account (desktop)');
      }
      _showGoogle('Connected to Google Drive (appDataFolder only).');
      return;
    }
    throw GoogleDriveSyncException(
      'Google Drive sign-in is available on Android and desktop '
      '(Windows/Linux) in this build.',
    );
  });

  Future<void> _saveGoogleSettingsQuiet() async {
    final preferences = context.read<AppStorage>().preferences;
    await preferences.setString(
      GoogleDriveSyncPrefs.webClientId,
      _googleWebClientId.text.trim(),
    );
    await preferences.setString(
      GoogleDriveSyncPrefs.desktopClientId,
      _googleDesktopClientId.text.trim(),
    );
    await preferences.setString(
      GoogleDriveSyncPrefs.desktopClientSecret,
      _googleDesktopSecret.text,
    );
    await preferences.setBool(
      WebDavSyncPrefs.includeSessions,
      _includeSessions,
    );
    await preferences.setString(
      WebDavSyncPrefs.storageMode,
      _storageMode.storageValue,
    );
  }

  GoogleDriveClient _googleClient() =>
      GoogleDriveClient(accessToken: _googleAccessToken);

  Future<void> _googleSyncNow() => _run(() async {
    if (_passphrase.text.isEmpty) {
      throw GoogleDriveSyncException(
        'Enter a backup passphrase: uploads to Google Drive are '
        'always encrypted, and including sessions requires it too.',
      );
    }
    final preferences = context.read<AppStorage>().preferences;
    await _saveGoogleSettingsQuiet();
    final String? knownParent = preferences.getString(
      GoogleDriveSyncPrefs.lastGeneration,
    );
    final String generation = newGenerationId();
    final Uint8List bundle = await _buildBundle(
      generation: generation,
      parent: knownParent,
    );
    final Uint8List encrypted = encryptBundleBytes(bundle, _passphrase.text);
    final GoogleDriveUploadResult result = await _googleClient()
        .uploadGeneration(
          encryptedBytes: encrypted,
          generation: generation,
          parent: knownParent,
          knownParent: knownParent,
          device: webDavDeviceLabel(preferences),
        );
    await preferences.setString(
      GoogleDriveSyncPrefs.lastGeneration,
      result.pointer.generation,
    );
    await preferences.setString(
      GoogleDriveSyncPrefs.lastSyncAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    String modeNote = '';
    final Directory support = await getApplicationSupportDirectory();
    if (_storageMode.keepsLocalBackup) {
      await saveLocalBackupCopy(
        supportDir: support,
        generation: result.pointer.generation,
        encryptedBytes: encrypted,
      );
      modeNote =
          ' Encrypted local backup copy kept on this device '
          '(newest $webDavRetainedGenerations).';
    } else if (_storageMode.purgesLocalBackups) {
      final int removed = await purgeLocalBackupCopies(
        support,
        preservePreRestore: File(
          '${await getAppDatabasePath()}.new',
        ).existsSync(),
      );
      modeNote =
          ' Online database: removed $removed local backup '
          'cop${removed == 1 ? 'y' : 'ies'}; Google Drive holds the '
          'only backup.';
    }
    _showGoogle(
      'Uploaded generation ${result.pointer.generation} to Google '
      'Drive (${filesize(encrypted.length)} encrypted).$modeNote'
      '${result.warnings.isEmpty ? '' : ' ${result.warnings.join(' ')}'}',
    );
  });

  Future<void> _googleRestoreLatest() => _run(() async {
    if (_passphrase.text.isEmpty) {
      throw GoogleDriveSyncException(
        'Enter the backup passphrase (the one used when the backup '
        'was uploaded).',
      );
    }
    final ({LatestPointer pointer, Uint8List bytes}) downloaded =
        await _googleClient().downloadLatest();
    final ParsedBackup backup = parseBackupBundle(
      decryptBundleBytes(downloaded.bytes, _passphrase.text),
    );
    if (!mounted) return;
    final bool confirmed = await _confirmRestore(
      'generation ${downloaded.pointer.generation} from '
      '${downloaded.pointer.device} (Google Drive)',
    );
    if (!confirmed) return;
    await _applyBundle(
      backup,
      downloaded.pointer.generation,
      googleDrive: true,
    );
  });

  Future<void> _googleDisconnect() => _run(() async {
    final preferences = context.read<AppStorage>().preferences;
    if (Platform.isAndroid && _googleInitializedWebClientId != null) {
      try {
        await GoogleSignIn.instance.disconnect();
      } on Object {
        // Already disconnected / no account: local state still clears.
      }
      _googleAndroidAccount = null;
    }
    final String? refresh = preferences.getString(
      GoogleDriveSyncPrefs.refreshToken,
    );
    final String? access = preferences.getString(
      GoogleDriveSyncPrefs.accessToken,
    );
    if (refresh != null && refresh.isNotEmpty) {
      await revokeGoogleToken(refresh);
    } else if (access != null && access.isNotEmpty) {
      await revokeGoogleToken(access);
    }
    await preferences.remove(GoogleDriveSyncPrefs.refreshToken);
    await preferences.remove(GoogleDriveSyncPrefs.accessToken);
    await preferences.remove(GoogleDriveSyncPrefs.accessTokenExpiry);
    await preferences.remove(GoogleDriveSyncPrefs.accountEmail);
    if (mounted) setState(() => _googleAccountLabel = null);
    _showGoogle(
      'Disconnected from Google Drive. Backups already in Drive '
      'stay there; reconnect to restore them.',
    );
  });

  /// §317: the one backup passphrase field, shown in both
  /// the WebDAV and Google Drive cards over the exact same
  /// controller — typing or clearing it in either card is
  /// reflected in the other. It is never saved to
  /// preferences or into a bundle, and it is not the Google
  /// password.
  Widget _passphraseField() => TextField(
    controller: _passphrase,
    decoration: const InputDecoration(
      labelText: 'Backup passphrase (not stored)',
      helperText:
          'Same encrypted-backup passphrase for WebDAV and '
          'Google Drive — not your Google password. Never '
          'stored; you will need it to restore.',
    ),
    obscureText: true,
  );

  Widget _buildGoogleDriveCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('Google Drive backup'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Same encrypted generations as WebDAV, stored in Drive\'s hidden appDataFolder. FluffyHoofs only asks for the drive.appdata scope, so it cannot see your other Drive files. Uploads are always encrypted with the backup passphrase below — the same field as in WebDAV, not your Google password. Include sessions and the storage mode are shared with WebDAV too. Your Google password is never typed in the app: Android uses the system account picker, desktop opens your browser.',
              ),
            ),
            const SizedBox(height: 12),
            _passphraseField(),
            const SizedBox(height: 12),
            if (googleDriveOfficialWebClientId.isEmpty)
              TextField(
                controller: _googleWebClientId,
                decoration: const InputDecoration(
                  labelText: 'Web OAuth client ID (Android)',
                  hintText: '123456789012-….apps.googleusercontent.com',
                ),
              ),
            if (googleDriveOfficialDesktopClientId.isEmpty)
              TextField(
                controller: _googleDesktopClientId,
                decoration: const InputDecoration(
                  labelText: 'Desktop OAuth client ID (Windows/Linux)',
                  hintText: '123456789012-….apps.googleusercontent.com',
                ),
              ),
            if (Platform.isWindows || Platform.isLinux)
              TextField(
                controller: _googleDesktopSecret,
                decoration: const InputDecoration(
                  labelText: 'Desktop client secret (Windows/Linux)',
                  helperText:
                      'Google requires this for the Desktop client, '
                      'even with PKCE. Paste it only here, never in '
                      'chat or a backup.',
                ),
                obscureText: true,
              ),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(context.tr('Google Cloud setup')),
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    context.tr(
                      'The official FluffyHoofs Android, Web and Desktop OAuth client IDs are embedded in the app, so there is no client ID to paste.\n\nAndroid: tap Sign in with Google, approve drive.appdata, set a backup passphrase in this card, then Sync to Drive. The Android client is registered for package net.e1547 and this build\'s signing SHA-1.\n\nDesktop (Windows/Linux): the Desktop client ID is embedded too, but Google still requires its client secret at the token endpoint. Paste that secret in the field above, save settings, sign in, approve drive.appdata, set a passphrase, then Sync to Drive.',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy ? null : () => _run(_saveGoogleSettings),
                  child: Text(context.tr('Save Google settings')),
                ),
                FilledButton(
                  onPressed: _busy ? null : _googleSignIn,
                  child: Text(context.tr('Sign in with Google')),
                ),
                FilledButton(
                  onPressed: _busy ? null : _googleSyncNow,
                  child: Text(context.tr('Sync to Drive')),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : _googleRestoreLatest,
                  child: Text(context.tr('Restore from Drive')),
                ),
                OutlinedButton(
                  onPressed: _busy ? null : _googleDisconnect,
                  child: Text(context.tr('Disconnect')),
                ),
              ],
            ),
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 12),
            Text(_googleStatus),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // §310 Google Calendar + Tasks (no Workspace; Keep is Workspace-only)
  // ---------------------------------------------------------------------

  void _showGoogleSync(String message) {
    if (!mounted) return;
    setState(() => _googleSyncStatus = message);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Turning a switch on asks Google for that feature's scope
  /// only. Android authorizes incrementally; desktop re-runs the
  /// browser sign-in with every enabled scope (granted scopes are
  /// kept via include_granted_scopes).
  Future<void> _setGoogleSyncEnabled({
    required bool calendar,
    required bool value,
  }) => _run(() async {
    final preferences = context.read<AppStorage>().preferences;
    if (calendar) {
      _googleCalendarEnabled = value;
    } else {
      _googleTasksEnabled = value;
    }
    await preferences.setBool(
      calendar ? GoogleSyncPrefs.calendarEnabled : GoogleSyncPrefs.tasksEnabled,
      value,
    );
    if (mounted) setState(() {});
    if (!value) {
      _showGoogleSync(
        '${calendar ? 'Google Calendar' : 'Google Tasks'} sync off. '
        'Anything already synced stays in Google.',
      );
      return;
    }
    final String scope = calendar
        ? googleCalendarAppCreatedScope
        : googleTasksScope;
    if (Platform.isAndroid) {
      await _googleAccessTokenForScope(scope, forceRefresh: true);
    } else if (Platform.isWindows || Platform.isLinux) {
      await _saveGoogleSettingsQuiet();
      final GoogleOAuthTokens tokens = await signInGoogleDesktop(
        clientId: requireGoogleClientId(_effectiveDesktopClientId, 'Desktop'),
        clientSecret: _googleDesktopSecret.text,
        launchUrl: (Uri uri) =>
            urls.launchUrl(uri, mode: urls.LaunchMode.externalApplication),
        scopes: [
          googleDriveAppDataScope,
          if (_googleCalendarEnabled) googleCalendarAppCreatedScope,
          if (_googleTasksEnabled) googleTasksScope,
        ],
      );
      await _storeDesktopTokens(tokens);
    } else {
      throw GoogleDriveSyncException(
        'Google Calendar/Tasks sync is available on Android and '
        'desktop (Windows/Linux) in this build.',
      );
    }
    _showGoogleSync(
      '${calendar ? 'Google Calendar' : 'Google Tasks'} connected. '
      'Tap Sync Calendar / Tasks to push your Tasks / Events.',
    );
  });

  Future<void> _googleCalendarTasksSync() => _run(() async {
    if (!_googleCalendarEnabled && !_googleTasksEnabled) {
      throw GoogleDriveSyncException(
        'Turn on Google Calendar and/or Google Tasks first.',
      );
    }
    final AppStorage storage = context.read<AppStorage>();
    final preferences = storage.preferences;
    final StudioRepository repo = StudioRepository(database: storage.sqlite);
    final List<StudioTask> local = await repo.allTasks();
    final GoogleSyncResult result =
        await GoogleCalendarTasksClient(
          tokenForScope: _googleAccessTokenForScope,
        ).sync(
          local: local,
          mapping: GoogleSyncMapping.fromJsonString(
            preferences.getString(GoogleSyncPrefs.mapping),
          ),
          calendarEnabled: _googleCalendarEnabled,
          tasksEnabled: _googleTasksEnabled,
          storedCalendarId: preferences.getString(GoogleSyncPrefs.calendarId),
          storedTaskListId: preferences.getString(GoogleSyncPrefs.taskListId),
        );
    if (result.calendarId != null) {
      await preferences.setString(
        GoogleSyncPrefs.calendarId,
        result.calendarId!,
      );
    }
    if (result.taskListId != null) {
      await preferences.setString(
        GoogleSyncPrefs.taskListId,
        result.taskListId!,
      );
    }
    await preferences.setString(
      GoogleSyncPrefs.mapping,
      result.mapping.toJsonString(),
    );
    // Apply completions read back from Google Tasks, respecting
    // the local rules (activities first; a task linked to a
    // request/project finishes only when the work is Published,
    // so its pulled completion is reported, not forced).
    int applied = 0;
    final Set<int> pulledIds = {
      ...result.pulledDoneTaskIds,
      ...result.pulledDoneActivities.keys,
    };
    for (final int id in pulledIds) {
      final StudioTask? task = await repo.getTask(id);
      if (task == null || task.isEvent) continue;
      final List<int> doneIndexes = result.pulledDoneActivities[id] ?? const [];
      StudioTask updated = task.copyWith(
        activities: [
          for (int i = 0; i < task.activities.length; i++)
            doneIndexes.contains(i)
                ? task.activities[i].copyWith(done: true)
                : task.activities[i],
        ],
      );
      final bool wantDone = result.pulledDoneTaskIds.contains(id);
      if (wantDone && updated.canFinish && updated.linkedWorkId == null) {
        updated = updated.copyWith(done: true);
      } else if (wantDone && !updated.effectiveDone) {
        result.warnings.add(
          '"${task.title}" is completed in Google Tasks but stays '
          'open here (unchecked activities or linked work).',
        );
      }
      if (updated.activities.toString() != task.activities.toString() ||
          updated.done != task.done) {
        await repo.updateTask(updated);
        applied++;
      }
    }
    await preferences.setString(
      GoogleSyncPrefs.lastSyncAt,
      DateTime.now().toUtc().toIso8601String(),
    );
    _showGoogleSync(
      '${result.summary}'
      '${applied == 0 ? '' : ' $applied local task(s) updated from Google.'}',
    );
  });

  Widget _buildGoogleCalendarTasksCard(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Google Calendar + Tasks',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Optional, with the same Google account and project as Drive — no Google Workspace and no extra cost. Events go to a dedicated "FluffyHoofs" calendar (the app only asks for the calendar.app.created scope, so it cannot see your other calendars); tasks go to a "FluffyHoofs" list in Google Tasks, activities as subtasks. Google Tasks keeps only the due date, not the hour. Completions in Google Tasks are read back on sync; deleting here deletes the Google copy on the next sync. Google Keep cannot be used: its official API is Workspace-only, so a personal account cannot authorize it.',
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.tr('Sync events to Google Calendar')),
              value: _googleCalendarEnabled,
              onChanged: _busy
                  ? null
                  : (bool v) => _setGoogleSyncEnabled(calendar: true, value: v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(context.tr('Sync tasks to Google Tasks')),
              value: _googleTasksEnabled,
              onChanged: _busy
                  ? null
                  : (bool v) =>
                        _setGoogleSyncEnabled(calendar: false, value: v),
            ),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(context.tr('One-time Google Cloud setup')),
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    context.tr(
                      'Same project as Drive, no new client IDs: \n1. APIs & Services → Library → enable Google Calendar API and Google Tasks API.\n2. OAuth consent screen → Data access → add scopes https://www.googleapis.com/auth/calendar.app.created and https://www.googleapis.com/auth/tasks (keep drive.appdata).\n3. Turn the switches on here and approve each scope, then Sync Calendar / Tasks.',
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy ? null : _googleCalendarTasksSync,
                  child: Text(context.tr('Sync Calendar / Tasks')),
                ),
              ],
            ),
            if (_busy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            const SizedBox(height: 12),
            Text(_googleSyncStatus),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool plainHttp = _url.text.trim().toLowerCase().startsWith('http://');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.tr('WebDAV sync'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    'Encrypted backup generations on your WebDAV/Nextcloud server (folder FluffyHoof/). For Nextcloud use https://your-server/remote.php/dav/files/<user>/ with an app password. The app password is stored in app preferences (no secure storage yet) and only sent to that server. The passphrase is never stored.',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _url,
                  decoration: const InputDecoration(
                    labelText: 'WebDAV URL',
                    hintText:
                        'https://cloud.example.com/remote.php/dav/files/user/',
                  ),
                  keyboardType: TextInputType.url,
                  onChanged: (_) => setState(() {}),
                ),
                if (plainHttp)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      context.tr(
                        'Warning: plain HTTP is only accepted for localhost / private LAN, and credentials travel unencrypted.',
                      ),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                TextField(
                  controller: _username,
                  decoration: const InputDecoration(labelText: 'Username'),
                ),
                TextField(
                  controller: _password,
                  decoration: const InputDecoration(labelText: 'App password'),
                  obscureText: true,
                ),
                _passphraseField(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr('Include sessions')),
                  subtitle: Text(
                    context.tr(
                      'Keep login cookies/API keys in the backup. Only possible encrypted with a passphrase. Off: sources must reconnect after a restore.',
                    ),
                  ),
                  value: _includeSessions,
                  onChanged: _busy
                      ? null
                      : (bool v) => setState(() => _includeSessions = v),
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr('Where the database backup lives'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                RadioGroup<WebDavStorageMode>(
                  groupValue: _storageMode,
                  onChanged: (WebDavStorageMode? v) {
                    if (_busy) return;
                    setState(() => _storageMode = v ?? _storageMode);
                  },
                  child: Column(
                    children: [
                      RadioListTile<WebDavStorageMode>(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Manual'),
                        subtitle: Text(
                          context.tr(
                            'Upload or restore only when you tap. No local backup copy is kept automatically.',
                          ),
                        ),
                        value: WebDavStorageMode.manual,
                      ),
                      RadioListTile<WebDavStorageMode>(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          context.tr('Online database (WebDAV only)'),
                        ),
                        subtitle: Text(
                          context.tr(
                            'WebDAV holds the only backup copy: after a successful upload, local backup copies are removed from this device. The app still needs a live working copy while it runs (SQLite cannot run directly over WebDAV), so this avoids keeping backups on the device, not the working database itself.',
                          ),
                        ),
                        value: WebDavStorageMode.online,
                      ),
                      RadioListTile<WebDavStorageMode>(
                        contentPadding: EdgeInsets.zero,
                        title: Text(context.tr('Online + local backup')),
                        subtitle: Text(
                          context.tr(
                            'Uploads to WebDAV and also keeps the encrypted generation on this device (newest $webDavRetainedGenerations), restorable offline with "Restore local backup".',
                          ),
                        ),
                        value: WebDavStorageMode.onlineWithLocalBackup,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : () => _run(_saveSettings),
                      child: Text(context.tr('Save settings')),
                    ),
                    FilledButton(
                      onPressed: _busy ? null : _syncNow,
                      child: Text(context.tr('Sync now (upload)')),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _restoreLatest,
                      child: Text(context.tr('Restore latest')),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _restoreLocalBackup,
                      child: Text(context.tr('Restore local backup')),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _exportLocal,
                      child: Text(context.tr('Export bundle')),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _importLocal,
                      child: Text(context.tr('Import bundle')),
                    ),
                  ],
                ),
                if (_busy) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                const SizedBox(height: 12),
                Text(_status),
              ],
            ),
          ),
        ),
        const SizedBox(height: 32),
        _buildGoogleDriveCard(context),
        const SizedBox(height: 32),
        _buildGoogleCalendarTasksCard(context),
      ],
    );
  }
}
