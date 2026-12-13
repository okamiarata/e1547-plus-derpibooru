import 'package:drift/native.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../_support/harness.dart';

/// §219: Tasks/Events link any app content like Journals.
/// §220: creating a project/request auto-creates its task
/// with phase activities.
void main() {
  late AppDatabase db;
  late StudioRepository repo;

  setUpAll(initializeTestApp);
  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = StudioRepository(database: db);
  });
  tearDown(() => db.close());

  test('§220 creating a work auto-creates its phase task', () async {
    final int workId = await repo.insertWork(
      StudioWork(
        title: 'Badge',
        kind: StudioWorkKind.project,
        description: 'For Juno',
        dueDate: DateTime(2026, 12, 20),
      ),
    );
    final List<StudioTask> tasks = await repo.allTasks();
    expect(tasks.length, 1);
    final StudioTask task = tasks.single;
    expect(task.title, 'Badge');
    expect(task.workId, workId);
    expect(task.linkedWorkId, workId);
    expect(task.dueDate, DateTime(2026, 12, 20));
    expect(task.activities.map((a) => a.title), [
      'Pending',
      'In progress',
      'Done',
      'Delivered',
      'Published',
    ]);
    expect(task.activitiesDone, 0);
    expect(task.done, isFalse);

    // The auto task follows the work to Published.
    final StudioWork work = (await repo.getWork(workId))!;
    await repo.setWorkStatus(work, StudioWorkStatus.published);
    final StudioTask done = (await repo.getTask(task.id!))!;
    expect(done.activitiesDone, 5);
    expect(done.done, isTrue);
  });

  test('§219 every link kind round-trips with its label', () async {
    const List<StudioTaskLink> links = [
      StudioTaskLink(kind: 'comic', ref: 'fiction:abc', title: 'Comic'),
      StudioTaskLink(kind: 'folder', ref: 'stories:xyz', title: 'Folder'),
      StudioTaskLink(kind: 'note', ref: '1', title: 'Journal'),
      StudioTaskLink(kind: 'character', ref: '2', title: 'Juno'),
      StudioTaskLink(kind: 'story', ref: '3', title: 'Story'),
      StudioTaskLink(kind: 'lore', ref: '4', title: 'Lore'),
      StudioTaskLink(
        kind: 'wiki',
        ref: 'https://fanlore.org/wiki/X',
        title: 'Wiki',
      ),
      StudioTaskLink(
        kind: 'post',
        ref: 'https://e621.net/posts/1',
        title: 'Post',
      ),
      StudioTaskLink(kind: 'image', ref: 'file:/tmp/a.png', title: 'a.png'),
      StudioTaskLink(kind: 'video', ref: 'https://x/v.mp4', title: 'Video'),
      StudioTaskLink(kind: 'music', ref: 'https://x/a.mp3', title: 'Music'),
      StudioTaskLink(kind: 'template', ref: '5', title: 'Template'),
      StudioTaskLink(kind: 'manual', ref: '6', title: 'Published'),
      StudioTaskLink(kind: 'service', ref: '7', title: 'Service'),
      StudioTaskLink(kind: 'wishlist', ref: '8', title: 'Wish'),
      StudioTaskLink(kind: 'shopList', ref: '9', title: 'Cart'),
      StudioTaskLink(kind: 'playlist', ref: '10', title: 'Playlist'),
      StudioTaskLink(kind: 'resource', ref: '11', title: 'Resource'),
      StudioTaskLink(kind: 'useful', ref: 'https://x', title: 'Site'),
      StudioTaskLink(kind: 'download', ref: '12', title: 'Download'),
      StudioTaskLink(kind: 'mission', ref: '13', title: 'Quest'),
    ];
    final int id = await repo.insertTask(
      StudioTask(title: 'Linked', linkedItems: links),
    );
    final StudioTask task = (await repo.getTask(id))!;
    expect(task.linkedItems, links);
    expect(task.linkedItems.map((l) => l.label), [
      'Comic',
      'Folder',
      'Note / Journal',
      'Character',
      'Story / Fanfic',
      'Wiki / Lore',
      'Wiki',
      'Post',
      'Image',
      'Video',
      'Music',
      'Custom Template',
      'Published work',
      'Service / Subscription',
      'Wishlist',
      'Shop List',
      'Playlist',
      'Resource',
      'Useful Site',
      'Download',
      'Mission / Quest',
    ]);
  });
}
