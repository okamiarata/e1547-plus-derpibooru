import 'dart:io';

import 'package:dio/dio.dart';
import 'package:e1547/app/app.dart';
import 'package:e1547/identity/identity.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/tag/tag.dart';
import 'package:e1547/upload/upload.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_sub/flutter_sub.dart';

String _formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

enum _TargetStatus { pending, uploading, done, failed, cancelled }

class _TargetUpload {
  _TargetUpload({required this.status});

  _TargetStatus status;
  double? progress;
  Uri? resultUrl;
  Uri? duplicateUrl;
  String? error;
  CancelToken? cancelToken;
}

/// Uploads one image to Philomena sites (Derpibooru, Tantabus,
/// Furbooru, Ponybooru) and Danbooru sites (e621, e926, blep.art),
/// by hand.
///
/// Manual uploads only, one file at a time: pick a file, fill in the
/// tags, description and sources, choose which of your accounts to
/// post to, review, then tap Upload. Philomena asks that automated
/// tools never use the upload endpoint, so there is no scheduling,
/// no queue and no auto-posting here.
class UploadPage extends StatefulWidget {
  const UploadPage({super.key});

  @override
  State<UploadPage> createState() => _UploadPageState();
}

class _UploadPageState extends State<UploadPage> {
  PlatformFile? _file;
  String _rating = philomenaUploadRatings.first;
  bool _anonymous = false;
  bool _uploading = false;

  final TextEditingController _tagsController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  final TextEditingController _sourcesController = TextEditingController();

  final Set<int> _selectedTargets = {};
  final Map<int, _TargetUpload> _targets = {};
  List<String> _formErrors = [];
  bool _cancellingAll = false;

  @override
  void dispose() {
    for (final _TargetUpload target in _targets.values) {
      target.cancelToken?.cancel();
    }
    _tagsController.dispose();
    _descriptionController.dispose();
    _sourcesController.dispose();
    super.dispose();
  }

  List<Identity> _eligibleTargets(List<Identity> identities) => identities
      .where(
        (identity) =>
            (isPhilomenaHost(identity.host) &&
                philomenaApiKey(identity.headers) != null) ||
            (isDanbooruUploadHost(identity.host) &&
                parseBasicAuth(
                      identity.headers?[HttpHeaders.authorizationHeader],
                    ) !=
                    null),
      )
      .toList();

  Future<void> _pickFile() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pick an image to upload',
      type: FileType.custom,
      // The union of both families' accepted types; each target
      // validates the file against its own limits before sending.
      allowedExtensions: {
        ...philomenaUploadAllowedExtensions,
        ...danbooruUploadAllowedExtensions,
      }.toList(),
    );
    final List<PlatformFile> picked = result?.files ?? <PlatformFile>[];
    if (picked.isEmpty) return;
    final PlatformFile file = picked.single;
    if (!mounted) return;
    setState(() {
      _file = file;
      _formErrors = [];
    });
  }

  Future<MultipartFile> _multipartFile() async {
    final PlatformFile file = _file!;
    if (file.path != null) {
      return MultipartFile.fromFile(file.path!, filename: file.name);
    }
    return MultipartFile.fromBytes(file.bytes ?? <int>[], filename: file.name);
  }

  List<String> _tagsWithRating() => philomenaUploadTagsWithRating(
    parsePhilomenaUploadTags(_tagsController.text),
    _rating,
  );

  Future<void> _upload(List<Identity> targets) async {
    final PlatformFile? file = _file;
    final List<String> errors = [];
    final bool hasPhilomena = targets.any(
      (target) => isPhilomenaHost(target.host),
    );
    final bool hasDanbooru = targets.any(
      (target) => isDanbooruUploadHost(target.host),
    );
    if (file == null) {
      errors.add('Pick a file first.');
    } else {
      // The file only needs to be valid for at least one selected
      // target; each target re-validates it before its own upload,
      // so a file one site rejects (say, an MP4 for Derpibooru)
      // still reaches the sites that accept it.
      final String? philomenaFileError = hasPhilomena
          ? validatePhilomenaUploadFile(
              fileName: file.name,
              fileSize: file.size,
            )
          : null;
      final String? danbooruFileError = hasDanbooru
          ? validateDanbooruUploadFile(fileName: file.name, fileSize: file.size)
          : null;
      if (philomenaFileError != null && danbooruFileError != null) {
        errors.add(philomenaFileError);
        errors.add(danbooruFileError);
      }
    }
    if (targets.isEmpty) {
      errors.add('Choose at least one site to upload to.');
    }
    if (hasDanbooru &&
        targets.any((target) => isE926Host(target.host)) &&
        _rating != 'safe') {
      errors.add('e926 only allows safe uploads: choose Safe to upload there.');
    }
    final List<String> tags = _tagsWithRating();
    if (hasPhilomena) {
      final String? tagsError = validatePhilomenaUploadTags(tags);
      if (tagsError != null) errors.add(tagsError);
    } else if (hasDanbooru) {
      final List<String> danbooruTags = _danbooruTags();
      final String? tagsError = validateDanbooruUploadTags(danbooruTags);
      if (tagsError != null) errors.add(tagsError);
    }
    if (errors.isNotEmpty) {
      setState(() => _formErrors = errors);
      return;
    }

    final List<String> sources = parsePhilomenaUploadSources(
      _sourcesController.text,
    );
    final String description = _descriptionController.text.trim();
    _cancellingAll = false;
    setState(() {
      _formErrors = [];
      _uploading = true;
      for (final Identity target in targets) {
        _targets[target.id] = _TargetUpload(status: _TargetStatus.pending);
      }
    });
    // Uploads run one target after another, at least 5 seconds
    // apart: Philomena allows one upload every 5 seconds, and
    // blep.art caps at 2 requests per second, so the same spacing
    // keeps both happy. (e621 allows new uploaders only one post
    // per minute until their first post is approved — that one is
    // not waited out here; the site's 422 answer says so when it
    // happens.)
    DateTime? lastUploadStarted;
    for (final Identity target in targets) {
      if (_cancellingAll || !mounted) break;
      final _TargetUpload state = _targets[target.id]!;
      // A target cancelled while it was still waiting must not be
      // uploaded when its turn comes.
      if (state.status == _TargetStatus.cancelled) continue;
      if (lastUploadStarted != null) {
        final Duration waited = DateTime.now().difference(lastUploadStarted);
        if (waited < const Duration(seconds: 5)) {
          await Future.delayed(const Duration(seconds: 5) - waited);
        }
        if (_cancellingAll || !mounted) break;
        if (state.status == _TargetStatus.cancelled) continue;
      }
      lastUploadStarted = DateTime.now();
      final CancelToken token = CancelToken();
      setState(() {
        state.status = _TargetStatus.uploading;
        state.progress = 0;
        state.cancelToken = token;
      });
      try {
        if (isPhilomenaHost(target.host)) {
          final PhilomenaUploadResult result =
              await UploadClient.forIdentity(target).uploadPhilomena(
                file: await _multipartFile(),
                tags: tags,
                description: description,
                sources: sources,
                anonymous: _anonymous,
                onSendProgress: (int sent, int total) {
                  if (!mounted || total <= 0) return;
                  setState(() => state.progress = sent / total);
                },
                cancelToken: token,
              );
          if (!mounted) return;
          setState(() {
            state.status = _TargetStatus.done;
            state.progress = 1;
            state.resultUrl = result.url;
          });
        } else {
          // Danbooru-family target: re-validate the file for this
          // site (a file valid for another selected target may not
          // be valid here) instead of failing the whole batch.
          final String? fileError = validateDanbooruUploadFile(
            fileName: file!.name,
            fileSize: file.size,
          );
          if (fileError != null) {
            setState(() {
              state.status = _TargetStatus.failed;
              state.error = fileError;
            });
            continue;
          }
          final DanbooruUploadResult result =
              await UploadClient.forIdentity(target).uploadDanbooru(
                file: await _multipartFile(),
                tags: _danbooruTags(),
                rating: danbooruRatingLetter(_rating),
                description: description,
                sources: sources,
                onSendProgress: (int sent, int total) {
                  if (!mounted || total <= 0) return;
                  setState(() => state.progress = sent / total);
                },
                cancelToken: token,
              );
          if (!mounted) return;
          setState(() {
            state.status = _TargetStatus.done;
            state.progress = 1;
            state.resultUrl = result.url;
          });
        }
      } on DioException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = CancelToken.isCancel(e)
              ? _TargetStatus.cancelled
              : _TargetStatus.failed;
          state.error = CancelToken.isCancel(e) ? 'Cancelled.' : e.message;
        });
      } on PhilomenaUploadException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.message;
        });
      } on DanbooruUploadException catch (e) {
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.message;
          state.duplicateUrl = e.duplicateUrl;
        });
      } on Object catch (e) {
        // Anything else (including the client's UnsupportedError for a
        // host that stopped being an upload target) fails this target
        // only.
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.toString();
        });
      }
    }
    if (mounted) setState(() => _uploading = false);
  }

  /// The form's tags as Danbooru tags: underscores kept, Philomena
  /// rating words stripped (the rating travels separately).
  List<String> _danbooruTags() => danbooruUploadTagsWithoutRating(
    parseDanbooruUploadTags(_tagsController.text),
  );

  void _cancelTarget(Identity target) {
    final _TargetUpload? state = _targets[target.id];
    if (state == null) return;
    if (state.status == _TargetStatus.uploading) {
      state.cancelToken?.cancel();
    } else if (state.status == _TargetStatus.pending) {
      setState(() => state.status = _TargetStatus.cancelled);
    }
  }

  void _cancelAll() {
    _cancellingAll = true;
    for (final _TargetUpload state in _targets.values) {
      if (state.status == _TargetStatus.uploading) {
        state.cancelToken?.cancel();
      } else if (state.status == _TargetStatus.pending) {
        state.status = _TargetStatus.cancelled;
      }
    }
    setState(() {});
  }

  Widget _fileCard() {
    final PlatformFile? file = _file;
    if (file == null) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.image_outlined),
          title: const Text('No file picked'),
          subtitle: const Text(
            'JPG, PNG, GIF, APNG, SVG, WebP, WebM or MP4. Size limits '
            'depend on the site (100 MB, 20 MB for GIF/APNG on '
            'e621/blep.art).',
          ),
          trailing: FilledButton.tonalIcon(
            onPressed: _uploading ? null : _pickFile,
            icon: const Icon(Icons.attach_file),
            label: const Text('Pick a file'),
          ),
        ),
      );
    }
    final String extension = file.name.split('.').last.toLowerCase();
    final bool previewable = {
      'jpg',
      'jpeg',
      'png',
      'gif',
      'webp',
    }.contains(extension);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (previewable && file.path != null)
            Image.file(File(file.path!), height: 220, fit: BoxFit.cover)
          else
            Container(
              height: 120,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: const Icon(Icons.movie_outlined, size: 48),
            ),
          ListTile(
            title: Text(file.name, overflow: TextOverflow.ellipsis),
            subtitle: Text(_formatBytes(file.size)),
            trailing: IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Remove file',
              onPressed: _uploading ? null : () => setState(() => _file = null),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: FilledButton.tonalIcon(
              onPressed: _uploading ? null : _pickFile,
              icon: const Icon(Icons.attach_file),
              label: const Text('Pick a different file'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _targetTile(Identity identity, bool isCurrent) {
    final bool selected = _selectedTargets.contains(identity.id);
    final _TargetUpload? state = _targets[identity.id];
    return Column(
      children: [
        CheckboxListTile(
          value: selected,
          onChanged: _uploading
              ? null
              : (bool? value) => setState(() {
                  if (value ?? false) {
                    _selectedTargets.add(identity.id);
                  } else {
                    _selectedTargets.remove(identity.id);
                  }
                }),
          title: Text(
            identity.username ?? identity.host,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            isCurrent ? '${identity.host} (current)' : identity.host,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (state != null) _targetProgress(identity, state),
      ],
    );
  }

  Widget _targetProgress(Identity identity, _TargetUpload state) {
    final String host = identity.host;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (state.status == _TargetStatus.uploading) ...[
            LinearProgressIndicator(value: state.progress),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.progress == null
                        ? 'Uploading to $host…'
                        : 'Uploading to $host… '
                              '${(state.progress! * 100).round()}%',
                  ),
                ),
                TextButton(
                  onPressed: () => _cancelTarget(identity),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ] else if (state.status == _TargetStatus.done &&
              state.resultUrl != null) ...[
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text('Uploaded to $host')),
                TextButton(
                  onPressed: () => launch(state.resultUrl!.toString()),
                  child: const Text('View'),
                ),
              ],
            ),
          ] else if (state.status == _TargetStatus.failed) ...[
            Row(
              children: [
                const Icon(Icons.error, color: Colors.red, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text(state.error ?? 'Upload failed.')),
                if (state.duplicateUrl != null)
                  TextButton(
                    onPressed: () => launch(state.duplicateUrl!.toString()),
                    child: const Text('View original'),
                  ),
                TextButton(
                  onPressed: _uploading ? null : () => _upload([identity]),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ] else if (state.status == _TargetStatus.cancelled) ...[
            Row(
              children: [
                const Icon(Icons.cancel_outlined, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text('Cancelled on $host.')),
                TextButton(
                  onPressed: _uploading ? null : () => _upload([identity]),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ] else ...[
            Row(
              children: [
                Expanded(child: Text('Waiting to upload to $host…')),
                TextButton(
                  onPressed: () => _cancelTarget(identity),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SubStream(
      create: () => context.watch<IdentityClient>().all().stream,
      builder: (context, snapshot) => Scaffold(
        appBar: const TransparentAppBar(
          child: DefaultAppBar(title: Text('Upload')),
        ),
        body: LimitedWidthLayout.builder(
          builder: (context) {
            final List<Identity>? identities = snapshot.data;
            final Identity? current = identities == null
                ? null
                : context.watch<IdentityClient>().identity;
            final List<Identity> eligible = identities == null
                ? []
                : _eligibleTargets(identities);
            return ListView(
              padding: LimitedWidthLayout.of(
                context,
              ).padding.add(defaultActionListPadding),
              children: [
                _fileCard(),
                const SizedBox(height: 16),
                const Text(
                  'Rating',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: [
                    for (final String rating in philomenaUploadRatings)
                      ButtonSegment(
                        value: rating,
                        label: Text(
                          rating[0].toUpperCase() + rating.substring(1),
                        ),
                      ),
                  ],
                  selected: {_rating},
                  onSelectionChanged: _uploading
                      ? null
                      : (Set<String> value) =>
                            setState(() => _rating = value.single),
                ),
                const SizedBox(height: 16),
                TagInput(controller: _tagsController, labelText: 'Tags'),
                const Padding(
                  padding: EdgeInsets.only(top: 4),
                  child: Text(
                    'At least 3 tags for Derpibooru (1 for e621 and '
                    'blep.art). Separate tags with spaces; use _ '
                    'inside a tag name (pinkie_pie). The rating picker '
                    'sets the rating on each site.',
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _descriptionController,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 4,
                  enabled: !_uploading,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _sourcesController,
                  decoration: const InputDecoration(
                    labelText: 'Sources (optional)',
                    hintText:
                        'One URL per line, up to 15 (10 on e621/blep.art)',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                  enabled: !_uploading,
                ),
                const SizedBox(height: 8),
                // Anonymous posting only exists on Philomena sites;
                // e621 and blep.art always post under the account.
                if (_selectedTargets.isEmpty ||
                    eligible
                        .where(
                          (identity) => _selectedTargets.contains(identity.id),
                        )
                        .any((identity) => isPhilomenaHost(identity.host)))
                  SwitchListTile(
                    title: const Text('Post anonymously'),
                    subtitle: const Text(
                      'Philomena sites only — e621 and blep.art always '
                      'post under your account.',
                    ),
                    value: _anonymous,
                    onChanged: _uploading
                        ? null
                        : (bool value) => setState(() => _anonymous = value),
                  ),
                const Divider(),
                const Text(
                  'Upload to',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                if (identities == null)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: HexagonalLoadingIndicator()),
                  )
                else if (snapshot.hasError)
                  const IconMessage(
                    icon: Icon(Icons.warning_amber),
                    title: Text('Failed to load accounts'),
                  )
                else if (eligible.isEmpty)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'No account can upload yet. Add a Derpibooru, '
                            'Tantabus, Furbooru, Ponybooru, e621, e926 or '
                            'blep.art account with an API key first.',
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (context) => const IdentitiesPage(),
                              ),
                            ),
                            child: const Text('Manage accounts'),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (final Identity identity in eligible)
                    _targetTile(identity, identity == current),
                if (_formErrors.isNotEmpty)
                  Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final String error in _formErrors)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text('• $error'),
                            ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                if (_uploading)
                  FilledButton.tonalIcon(
                    onPressed: _cancelAll,
                    icon: const Icon(Icons.cancel),
                    label: const Text('Cancel all'),
                  )
                else
                  FilledButton.icon(
                    onPressed: eligible.isEmpty
                        ? null
                        : () => _upload(
                            eligible
                                .where(
                                  (identity) =>
                                      _selectedTargets.contains(identity.id),
                                )
                                .toList(),
                          ),
                    icon: const Icon(Icons.cloud_upload),
                    label: const Text('Upload'),
                  ),
                const SizedBox(height: 16),
                const Text(
                  'Uploads are manual, one file at a time — review '
                  'everything before you post. Philomena asks that '
                  'automated tools never use the upload endpoint, and '
                  'e621/blep.art uploads go through their official API '
                  'the same way.',
                  style: TextStyle(fontStyle: FontStyle.italic),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
