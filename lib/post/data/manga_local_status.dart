import 'package:e1547/post/data/mangadex.dart';
import 'package:e1547/post/data/post.dart';

/// §1121 (Okami 2026-12-28): reading status for Manga
/// sources with no verified account Library route
/// (Hanimu Manga and siblings) is local on this
/// device, keyed by the selected source host so one
/// source's rows never show in another, and never
/// fakes account sync. MangaDex keeps its synced
/// Library and ToonKotsu its own local Library.
/// Row: `host|statusName|postId|title|cover|source`,
/// each field URI-encoded so titles keep their text.
class MangaLocalStatusRow {
  const MangaLocalStatusRow({
    required this.host,
    required this.status,
    required this.postId,
    required this.title,
    required this.cover,
    required this.source,
  });

  final String host;
  final MangaLibraryStatus status;
  final int postId;
  final String title;
  final String? cover;
  final String? source;
}

String _enc(String? value) => Uri.encodeComponent(value ?? '');
String _dec(String value) => Uri.decodeComponent(value);

List<MangaLocalStatusRow> mangaLocalStatusRows(List<String> rows) {
  final List<MangaLocalStatusRow> result = [];
  for (final String row in rows) {
    final List<String> parts = row.split('|');
    if (parts.length != 6) continue;
    final MangaLibraryStatus? status = MangaLibraryStatus.values
        .where((s) => s.name == parts[1])
        .firstOrNull;
    final int? postId = int.tryParse(parts[2]);
    if (status == null || postId == null) continue;
    result.add(
      MangaLocalStatusRow(
        host: _dec(parts[0]),
        status: status,
        postId: postId,
        title: _dec(parts[3]),
        cover: _dec(parts[4]).isEmpty ? null : _dec(parts[4]),
        source: _dec(parts[5]).isEmpty ? null : _dec(parts[5]),
      ),
    );
  }
  return result;
}

String _rowText(MangaLocalStatusRow row) => [
  _enc(row.host),
  row.status.name,
  '${row.postId}',
  _enc(row.title),
  _enc(row.cover),
  _enc(row.source),
].join('|');

/// Rows for one source host and status; [status] null
/// means every status (Updates).
List<MangaLocalStatusRow> mangaLocalStatusRowsFor(
  List<String> rows, {
  required String host,
  MangaLibraryStatus? status,
}) => [
  for (final MangaLocalStatusRow row in mangaLocalStatusRows(rows))
    if (row.host == host && (status == null || row.status == status)) row,
];

List<String> mangaLocalStatusRowsWith(
  List<String> rows, {
  required String host,
  required Post post,
  required MangaLibraryStatus status,
}) {
  final MangaLocalStatusRow next = MangaLocalStatusRow(
    host: host,
    status: status,
    postId: post.id,
    title: post.description.split('\n').first,
    cover: post.preview ?? post.sample ?? post.file,
    source: post.sources.firstOrNull,
  );
  return [
    for (final MangaLocalStatusRow row in mangaLocalStatusRows(rows))
      if (!(row.host == host && row.postId == post.id)) _rowText(row),
    _rowText(next),
  ];
}

Post mangaLocalStatusPost(MangaLocalStatusRow row) => Post(
  id: row.postId,
  file: row.cover,
  sample: row.cover,
  preview: row.cover,
  width: 0,
  height: 0,
  ext: '',
  size: 0,
  variants: null,
  tags: const {},
  uploaderId: 0,
  uploaderName: null,
  createdAt: DateTime.fromMillisecondsSinceEpoch(0),
  updatedAt: null,
  score: 0,
  vote: null,
  isDeleted: false,
  rating: Rating.e,
  favCount: 0,
  isFavorited: false,
  commentCount: 0,
  description: row.title,
  sources: [if (row.source != null) row.source!],
  pools: [row.postId],
  relationships: const Relationships(
    parentId: null,
    hasChildren: true,
    hasActiveChildren: true,
    children: [],
  ),
);
