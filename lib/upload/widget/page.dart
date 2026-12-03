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
  PhilomenaUploadResult? result;
  String? error;
  CancelToken? cancelToken;
}

/// Uploads one image to Philomena sites (Derpibooru, Tantabus,
/// Furbooru, Ponybooru) by hand.
///
/// Manual uploads only, one file at a time: pick a file, fill in the
/// tags, description and sources, choose which of your Philomena
/// accounts to post to, review, then tap Upload. Philomena asks that
/// automated tools never use the upload endpoint, so there is no
/// scheduling, no queue and no auto-posting here.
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
            isPhilomenaHost(identity.host) &&
            philomenaApiKey(identity.headers) != null,
      )
      .toList();

  Future<void> _pickFile() async {
    final FilePickerResult? result = await FilePicker.platform.pickFiles(
      dialogTitle: 'Pick an image to upload',
      type: FileType.custom,
      allowedExtensions: philomenaUploadAllowedExtensions.toList(),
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
    if (file == null) {
      errors.add('Pick a file first.');
    } else {
      final String? fileError = validatePhilomenaUploadFile(
        fileName: file.name,
        fileSize: file.size,
      );
      if (fileError != null) errors.add(fileError);
    }
    if (targets.isEmpty) {
      errors.add('Choose at least one site to upload to.');
    }
    final List<String> tags = _tagsWithRating();
    final String? tagsError = validatePhilomenaUploadTags(tags);
    if (tagsError != null) errors.add(tagsError);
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
    for (final Identity target in targets) {
      if (_cancellingAll || !mounted) break;
      final _TargetUpload state = _targets[target.id]!;
      // A target cancelled while it was still waiting must not be
      // uploaded when its turn comes.
      if (state.status == _TargetStatus.cancelled) continue;
      final CancelToken token = CancelToken();
      setState(() {
        state.status = _TargetStatus.uploading;
        state.progress = 0;
        state.cancelToken = token;
      });
      try {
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
          state.result = result;
        });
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
      } on Object catch (e) {
        // Anything else (including the client's UnsupportedError for a
        // host that stopped being Philomena) fails this target only.
        if (!mounted) return;
        setState(() {
          state.status = _TargetStatus.failed;
          state.error = e.toString();
        });
      }
    }
    if (mounted) setState(() => _uploading = false);
  }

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
            'JPG, PNG, GIF, SVG, WebP or WebM, up to 100 MB.',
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
              state.result != null) ...[
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green, size: 20),
                const SizedBox(width: 8),
                Expanded(child: Text('Uploaded to $host')),
                TextButton(
                  onPressed: () => launch(state.result!.url.toString()),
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
                    'At least 3 tags. Separate tags with spaces; use _ '
                    'inside a tag name (pinkie_pie). The rating is added '
                    'automatically when it is missing.',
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
                    hintText: 'One URL per line, up to 15',
                    border: OutlineInputBorder(),
                  ),
                  maxLines: 3,
                  enabled: !_uploading,
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  title: const Text('Post anonymously'),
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
                            'Tantabus, Furbooru or Ponybooru account with '
                            'an API key first.',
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
                  'automated tools never use the upload endpoint.',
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
