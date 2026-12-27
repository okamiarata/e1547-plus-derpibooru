import 'dart:async';
import 'dart:convert';

import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/data/note_draft.dart';
import 'package:flutter/material.dart';

/// §1083: the shared editor draft/autosave system (Okami,
/// 2026-12-26: journal first, then "ese sistema … hay que
/// usarlo para lore, stories y characters tambien, asi se
/// podra previsualizar el trabajo y se podra guardar en
/// borradores y tener autoguardado").
///
/// One mixin for every editor: each change schedules a
/// debounced autosave of the editor's raw state (JSON),
/// leaving the page or backgrounding the app flushes it at
/// once, reopening the same editor restores it with a visible
/// banner and a Discard back to the saved/initial state, and
/// a real save/delete clears it. The draft is device-local
/// working state — it never becomes a list/Feeds entry on
/// its own.
mixin EditorDraftMixin<T extends StatefulWidget>
    on State<T>, WidgetsBindingObserver {
  /// Identity of this editor's draft (existing entry by id,
  /// new entry by kind/parent).
  String get draftKey;

  /// True for a brand-new entry (an empty draft is cleared,
  /// never stored as a phantom).
  bool get draftIsNew;

  /// The editor's raw state as JSON.
  Map<String, dynamic> draftStateJson();

  /// Applies a restored/discarded state. Implementations set
  /// controllers and fields; [draftBlocksEpoch] changes so
  /// BlockEditors reload their blocks.
  void applyDraftStateJson(Map<String, dynamic> json);

  /// Nothing written yet in this state.
  bool draftStateIsEmpty(Map<String, dynamic> json);

  Timer? _autosaveTimer;
  Timer? _heartbeatTimer;
  String? _lastFlushedFingerprint;
  DateTime? _draftSavedAt;
  bool _draftRestored = false;
  bool _suppressAutosave = false;
  bool _draftFinished = false;
  int _blocksEpoch = 0;
  late Map<String, dynamic> _initialDraftState;
  late String _initialDraftFingerprint;

  /// Key epoch for BlockEditors: bumped on restore/discard so
  /// they reload the applied blocks.
  int get draftBlocksEpoch => _blocksEpoch;

  bool get draftRestored => _draftRestored;

  DateTime? get draftSavedAt => _draftSavedAt;

  /// Call from initState, after the fields/controllers exist.
  void initDraftAutosave() {
    WidgetsBinding.instance.addObserver(this);
    _initialDraftState = draftStateJson();
    _initialDraftFingerprint = jsonEncode(_initialDraftState);
    _lastFlushedFingerprint = _initialDraftFingerprint;
    // Heartbeat: catches mutations no callback scheduled
    // (pickers, switches, skill rows) within seconds.
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_suppressAutosave || _draftFinished) return;
      if (jsonEncode(draftStateJson()) != _lastFlushedFingerprint) {
        flushDraftAutosave();
      }
    });
    _restoreDraft();
  }

  /// Typing repaints the preview live and schedules autosave.
  void listenDraftControllers(List<TextEditingController> controllers) {
    for (final TextEditingController controller in controllers) {
      controller.addListener(_draftFieldChanged);
    }
  }

  void _draftFieldChanged() {
    if (mounted) setState(() {});
    scheduleDraftAutosave();
  }

  void scheduleDraftAutosave() {
    if (_suppressAutosave || _draftFinished) return;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(
      const Duration(milliseconds: 800),
      () => flushDraftAutosave(),
    );
  }

  Future<void> flushDraftAutosave() async {
    if (_suppressAutosave || _draftFinished) return;
    final Map<String, dynamic> state = draftStateJson();
    if (jsonEncode(state) == _initialDraftFingerprint ||
        (draftIsNew && draftStateIsEmpty(state))) {
      await EditorDraftStore.clear(draftKey);
      if (mounted && _draftSavedAt != null) {
        setState(() {
          _draftSavedAt = null;
          _draftRestored = false;
        });
      }
      return;
    }
    _lastFlushedFingerprint = jsonEncode(state);
    await EditorDraftStore.save(draftKey, state);
    if (mounted) setState(() => _draftSavedAt = DateTime.now());
  }

  Future<void> _restoreDraft() async {
    final EditorDraft? draft = await EditorDraftStore.load(draftKey);
    if (!mounted || draft == null) return;
    if (jsonEncode(draft.state) == _initialDraftFingerprint ||
        (draftIsNew && draftStateIsEmpty(draft.state))) {
      await EditorDraftStore.clear(draftKey);
      return;
    }
    _applyDraft(draft.state);
    if (!mounted) return;
    setState(() {
      _draftRestored = true;
      _draftSavedAt = draft.savedAt;
    });
  }

  void _applyDraft(Map<String, dynamic> state) {
    _suppressAutosave = true;
    applyDraftStateJson(state);
    setState(() => _blocksEpoch++);
    _suppressAutosave = false;
  }

  Future<void> discardDraft() async {
    _autosaveTimer?.cancel();
    await EditorDraftStore.clear(draftKey);
    if (!mounted) return;
    _applyDraft(_initialDraftState);
    setState(() {
      _draftRestored = false;
      _draftSavedAt = null;
    });
  }

  /// A real save/delete: clear the draft and never resurrect
  /// it from the dispose flush.
  Future<void> finishDraft() async {
    _draftFinished = true;
    _autosaveTimer?.cancel();
    _heartbeatTimer?.cancel();
    await EditorDraftStore.clear(draftKey);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.inactive) {
      _autosaveTimer?.cancel();
      flushDraftAutosave();
    }
  }

  /// Call from dispose, before disposing controllers.
  void disposeDraftAutosave() {
    _autosaveTimer?.cancel();
    _heartbeatTimer?.cancel();
    if (!_draftFinished) flushDraftAutosave();
    WidgetsBinding.instance.removeObserver(this);
  }

  /// The visible draft banner (restored/autosaved + Discard),
  /// or nothing when no draft is stored.
  Widget draftBanner(BuildContext context, {bool saving = false}) {
    if (_draftSavedAt == null) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        leading: const Icon(Icons.drafts),
        title: Text(
          context.tr(
            _draftRestored ? 'Draft restored — autosaved' : 'Draft autosaved',
          ),
        ),
        subtitle: Text(
          '${_draftSavedAt!.hour.toString().padLeft(2, '0')}:'
          '${_draftSavedAt!.minute.toString().padLeft(2, '0')} · '
          '${context.tr('It stays a draft until you save.')}',
        ),
        trailing: TextButton(
          onPressed: saving ? null : discardDraft,
          child: Text(context.tr('Discard draft')),
        ),
      ),
    );
  }
}

/// §1082/§1083: editor with live preview on PC/tablet — form
/// left, «Vista previa» right with independent scroll; phone
/// (short side < 600) and narrow windows keep one column.
class EditorPreviewLayout extends StatelessWidget {
  const EditorPreviewLayout({
    super.key,
    required this.form,
    required this.preview,
  });

  final Widget form;
  final Widget preview;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final bool wide =
            constraints.maxWidth >= 900 &&
            MediaQuery.sizeOf(context).shortestSide >= 600;
        if (!wide) return form;
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: form),
            const VerticalDivider(width: 1),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: Text(
                      context.tr('Preview'),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      children: [preview],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// §1083 helpers for editor draft states.
Map<String, dynamic> draftControllersJson(
  Map<String, TextEditingController> controllers,
) => {
  for (final MapEntry<String, TextEditingController> e in controllers.entries)
    e.key: e.value.text,
};

void applyDraftControllers(
  Map<String, TextEditingController> controllers,
  Map<String, dynamic> json,
) {
  final Map<String, dynamic> texts = (json['controllers'] as Map? ?? const {})
      .map((k, v) => MapEntry('$k', v));
  for (final MapEntry<String, TextEditingController> e in controllers.entries) {
    e.value.text = texts[e.key] as String? ?? '';
  }
}

bool draftControllersEmpty(Map<String, dynamic> json) =>
    ((json['controllers'] as Map?) ?? const {}).values.every(
      (v) => '$v'.trim().isEmpty,
    );

T draftEnum<T extends Enum>(List<T> values, Object? name, T fallback) =>
    values.firstWhere((v) => v.name == name, orElse: () => fallback);

T? draftEnumOrNull<T extends Enum>(List<T> values, Object? name) {
  for (final T v in values) {
    if (v.name == name) return v;
  }
  return null;
}
