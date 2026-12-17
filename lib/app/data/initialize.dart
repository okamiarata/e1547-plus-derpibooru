import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_flutter/drift_flutter.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/client/client.dart';
import 'package:e1547/files/files.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/logs/logs.dart';
import 'package:e1547/query/query.dart';
import 'package:e1547/shared/data/last_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:notified_preferences/notified_preferences.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';

export 'package:e1547/logs/logs.dart' show LogErrors, Logs;
export 'package:e1547/settings/settings.dart' show AppInfo;
export 'package:window_manager/window_manager.dart' show WindowManager;

/// Initializes an AppInfo with default production values.
Future<void> initializeAppInfo() => AppInfo.initializePlatform(
  developer: 'binaryfloof',
  github: 'clragon/e1547',
  forkGithub: 'okamiarata/e1547-plus-derpibooru',
  discord: 'MRwKGqfmUz',
  website: 'e1547.clynamic.net',
  kofi: 'binaryfloof',
  email: 'support@clynamic.net',
  forumTopicId: 25854,
);

Future<String> getTemporaryAppDirectory() => getTemporaryDirectory().then(
  (dir) => join(dir.path, AppInfo.instance.appName),
);

Future<String> getAppDatabasePath() async {
  final Directory dir = await getApplicationSupportDirectory();
  await migrateLegacyLinuxData(dir);
  return join(dir.path, 'app.db');
}

/// §608: FluffyHoofs now has its own Linux identity
/// (xyz.okamiarata.fluffyhoofs / binary fluffyhoofs),
/// distinct from the original e1547, so the taskbar
/// new-window action opens FluffyHoofs. The support
/// directory follows the identity, so on first launch
/// copy the previous e1547-named data over (never move,
/// never overwrite): no accounts or local data are lost,
/// and the original app keeps its own directory.
Future<void> migrateLegacyLinuxData(Directory support) async {
  if (!Platform.isLinux) return;
  try {
    if (File(join(support.path, 'app.db')).existsSync()) return;
    final Directory parent = support.parent;
    for (final String legacy in ['net.e1547', 'e1547']) {
      final Directory old = Directory(join(parent.path, legacy));
      if (!File(join(old.path, 'app.db')).existsSync()) continue;
      await support.create(recursive: true);
      await for (final FileSystemEntity entity in old.list(recursive: true)) {
        final String relative = entity.path.substring(old.path.length + 1);
        final String target = join(support.path, relative);
        if (entity is Directory) {
          await Directory(target).create(recursive: true);
        } else if (entity is File && !File(target).existsSync()) {
          await Directory(dirname(target)).create(recursive: true);
          await entity.copy(target);
        }
      }
      return;
    }
  } on Object {
    // Migration is best-effort; a fresh database still opens.
  }
}

/// Initializes the logger used by the app with default production values.
Future<Logs> initializeLogger({
  String? path,
  String? postfix,
  List<LogPrinter>? printers,
  LogLevel? level,
}) async {
  setLogLevel(level ?? verboseLogLevel(verbose: false));
  path ??= await getTemporaryAppDirectory();

  final logFile = createLogFile(path, postfix);
  final logs = Logs(
    printers: [
      ...?printers,
      JsonLogPrinter(logFile),
      const ConsoleLogPrinter(),
    ],
  );

  logs.connect();

  registerFlutterErrorHandler(
    (error, trace) =>
        Logger('Flutter').error('Uncaught framework error', null, error, trace),
  );
  return logs;
}

LogLevel verboseLogLevel({required bool verbose}) {
  if (verbose) return LogLevel.trace;
  return kDebugMode ? LogLevel.debug : LogLevel.info;
}

File createLogFile(String directoryPath, String? postfix) {
  File logFile = File(
    join(
      directoryPath,
      '${logFileDateFormat.format(DateTime.now())}${postfix != null ? '.$postfix' : ''}$logFileExtension',
    ),
  );

  Directory dir = Directory(directoryPath);
  if (!dir.existsSync()) {
    dir.createSync(recursive: true);
  }
  List<({File file, DateTime date})> logFiles = [];
  for (final entity in dir.listSync().whereType<File>()) {
    if (!entity.path.endsWith(logFileExtension)) continue;
    try {
      logFiles.add((file: entity, date: LogFileInfo.parse(entity.path).date));
    } on FormatException {
      continue;
    }
  }

  logFiles.sort((a, b) => b.date.compareTo(a.date));

  if (logFiles.length > 50) {
    for (final old in logFiles.sublist(10)) {
      try {
        old.file.deleteSync();
      } on FileSystemException {
        continue;
      }
    }
  }

  return logFile;
}

/// Registers an error callback for uncaught exceptions and flutter errors.
void registerFlutterErrorHandler(
  void Function(Object error, StackTrace? trace) handler,
) {
  WidgetsFlutterBinding.ensureInitialized();
  WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
    // §468: an uncaught error means this session must not be
    // restored on the next launch.
    markLastScreenErrorClose();
    handler(error, stack);
    return false;
  };
  FlutterError.onError = (details) {
    markLastScreenErrorClose();
    handler(details.exception, details.stack);
  };
  // §404 anti-grey: a build/layout crash in release used to
  // paint Flutter's plain grey ErrorWidget, and in the
  // bottom player bar its box expanded over the whole
  // screen. Show a small honest error surface instead; the
  // exception itself still goes to the log handler above.
  ErrorWidget.builder = (details) => ColoredBox(
    color: const Color(0xFF2A2A2E),
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFFFC107),
              ),
              alignment: Alignment.center,
              child: const Text(
                '!',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF2A2A2E),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This part could not be shown.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 14),
            ),
            const SizedBox(height: 4),
            Text(
              '${details.exception}'.split('\n').first,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFBDBDBD), fontSize: 11),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Initializes the storages used by the app with default production values.
Future<AppStorage> initializeAppStorage() async {
  final String temporaryFiles = await getTemporaryAppDirectory();
  await completeDbImport();
  final AppDatabase sqlite = AppDatabase(
    driftDatabase(
      name: 'app',
      native: const DriftNativeOptions(
        shareAcrossIsolates: true,
        databasePath: getAppDatabasePath,
      ),
    ),
  );
  // §608/§609: detached tab windows are separate processes
  // sharing this database; WAL + a busy timeout keep
  // concurrent windows from locking each other out.
  try {
    await sqlite.customStatement('PRAGMA journal_mode=WAL');
    await sqlite.customStatement('PRAGMA busy_timeout=5000');
  } on Object {
    // In-memory/test databases may not accept pragmas.
  }
  await discardLegacyFileCache();
  return AppStorage(
    preferences: await SharedPreferences.getInstance(),
    temporaryFiles: temporaryFiles,
    // TODO: query storage is disabled because a page of writes costs a frame
    queryCache: CachedQuery.asNewInstance()
      ..configFlutter(
        config: const GlobalQueryConfig(
          staleDuration: Duration(minutes: 5),
          refetchOnResume: false,
          refetchOnConnection: false,
        ),
      ),
    sqlite: sqlite,
  );
}

Future<void> backfillOnboardingSeen(AppStorage storage) async {
  if (storage.preferences.getBool('onboardingSeen') ?? false) return;
  final identities = await IdentityRepository(storage.sqlite).all();
  final defaultHost = ClientFactory().createDefaultIdentity().host;
  final existing =
      identities.length > 1 ||
      identities.any((identity) => identity.host != defaultHost);
  if (existing) {
    await storage.preferences.setBool('onboardingSeen', true);
  }
}

class DatabaseImportException implements Exception {
  DatabaseImportException.from(this.inner);

  final Object inner;

  @override
  String toString() => '$runtimeType: $inner';
}

Future<void> stageDbImport(String source, String target) async {
  final File copy = await File(source).copy('$target.tmp');
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final AppDatabase staged = AppDatabase(
    driftDatabase(
      name: 'import',
      native: DriftNativeOptions(databasePath: () async => copy.path),
    ),
  );
  try {
    await staged.customSelect('SELECT 1').get();
  } on Exception catch (e) {
    await staged.close();
    await copy.delete();
    throw DatabaseImportException.from(e);
  } finally {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = false;
  }
  await staged.close();
  await copy.rename(target);
}

Future<void> completeDbImport() async {
  final dbPath = await getAppDatabasePath();
  final newDbPath = '$dbPath.new';
  final newDbFile = File(newDbPath);

  if (newDbFile.existsSync()) {
    final oldDbFile = File(dbPath);
    try {
      if (oldDbFile.existsSync()) {
        await oldDbFile.delete();
      }
      await newDbFile.rename(dbPath);
    } on Exception {
      await newDbFile.copy(dbPath);
      await newDbFile.delete();
    }
  }
}

/// Returns an initialized WindowManager or null the current Platform is unsupported.
Future<WindowManager?> initializeWindowManager() async {
  if ([Platform.isWindows, Platform.isLinux, Platform.isMacOS].any((e) => e)) {
    WindowManager manager = WindowManager.instance;
    await manager.ensureInitialized();
    return manager;
  }
  return null;
}
