import 'dart:async';

import 'package:e1547/client/client.dart';
import 'package:e1547/post/post.dart';
import 'package:e1547/settings/settings.dart';
import 'package:e1547/shared/shared.dart';
import 'package:flutter/material.dart';

class HotPage extends StatelessWidget {
  const HotPage({super.key});

  @override
  Widget build(BuildContext context) {
    final client = context.watch<Client>();
    if (!isPhilomenaHost(client.identity.host)) {
      return const RouterDrawerEntry<HotPage>(
        child: PostsPage(params: PostParams(tags: 'order:rank')),
      );
    }
    // Philomena Hot (Derpibooru/Tantabus/Furbooru): Wilson
    // score within a configurable first-seen window, default
    // 30 years. The Everything filter and the local NSFW
    // filter keep applying in the search itself. The window
    // control is a PostsPage header so it lives inside the
    // scaffold, below the app bar, in the Gallery chip style
    // (Okami, 2026-12-09: it used to wrap the page and render
    // huge over the status bar).
    //
    // No ValueKey on PostsPage: recreating the page on every
    // window change threw away the header's text field (and
    // its uncommitted edit) with it. The bar instead updates
    // the live PostParamsController, so Tags, the query and
    // the results all move together.
    final Settings settings = context.watch<Settings>();
    return RouterDrawerEntry<HotPage>(
      child: ValueListenableBuilder<int>(
        valueListenable: settings.hotWindowNumber,
        builder: (context, number, _) => ValueListenableBuilder<String>(
          valueListenable: settings.hotWindowUnit,
          builder: (context, unit, _) => PostsPage(
            params: PostParams(
              tags: philomenaHotWindowTags(null, number: number, unit: unit),
            ),
            header: HotWindowBar(
              number: number,
              unit: unit,
              onNumber: (value) => settings.hotWindowNumber.value = value,
              onUnit: (value) => settings.hotWindowUnit.value = value,
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact Hot window control in the Gallery chip language:
/// flame icon, label, number field, unit selector and an
/// apply check on one horizontally scrollable row, themed by
/// the active scheme.
///
/// The number applies on a short debounce while typing, on
/// keyboard submit, on the check button, on tapping outside
/// the field, and before a unit change — previously it only
/// applied on keyboard submit, so editing 30 to 5 and then
/// tapping the check/unit left Tags and results at 30 years
/// (Okami, 2026-12-09). Applying also rewrites the live
/// search tags through [philomenaHotWindowTags], preserving
/// any other tags the user added.
class HotWindowBar extends StatefulWidget {
  const HotWindowBar({
    super.key,
    required this.number,
    required this.unit,
    required this.onNumber,
    required this.onUnit,
  });

  final int number;
  final String unit;
  final ValueChanged<int> onNumber;
  final ValueChanged<String> onUnit;

  @override
  State<HotWindowBar> createState() => _HotWindowBarState();
}

class _HotWindowBarState extends State<HotWindowBar> {
  late final TextEditingController _controller = TextEditingController(
    text: '${widget.number}',
  );
  late String _unit = widget.unit;
  late int _appliedNumber = widget.number;
  late String _appliedUnit = widget.unit;
  Timer? _debounce;
  PostParamsController? _params;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final PostParamsController? params = context.read<PostParamsController?>();
    if (params != _params) {
      _params?.removeListener(_syncFromTags);
      _params = params;
      _params?.addListener(_syncFromTags);
    }
  }

  /// A manually written `hotwindow:<n><unit>` in Tags is the
  /// same window: reflect it in the control and persist it,
  /// instead of letting the stale control overwrite it later.
  void _syncFromTags() {
    final ({int number, String unit})? window = philomenaHotWindowFromTags(
      _params?.value.tags,
    );
    if (window == null ||
        (window.number == _appliedNumber && window.unit == _appliedUnit)) {
      return;
    }
    _debounce?.cancel();
    _appliedNumber = window.number;
    _appliedUnit = window.unit;
    _controller.text = '${window.number}';
    if (mounted) setState(() => _unit = window.unit);
    widget.onNumber(window.number);
    widget.onUnit(window.unit);
  }

  @override
  void didUpdateWidget(HotWindowBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.number != oldWidget.number &&
        int.tryParse(_controller.text.trim()) != widget.number) {
      _controller.text = '${widget.number}';
      _appliedNumber = widget.number;
    }
    if (widget.unit != oldWidget.unit && widget.unit != _unit) {
      _unit = widget.unit;
      _appliedUnit = widget.unit;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _params?.removeListener(_syncFromTags);
    _controller.dispose();
    super.dispose();
  }

  void _apply(int number, String unit) {
    _debounce?.cancel();
    if (number != _appliedNumber) {
      _appliedNumber = number;
      widget.onNumber(number);
    }
    if (unit != _appliedUnit) {
      _appliedUnit = unit;
      widget.onUnit(unit);
    }
    // Sync the live search even when the persisted window
    // already matches: Tags/results may still hold the old
    // token (the reported 5-in-the-field, 30-in-Tags state).
    final PostParamsController? params = _params;
    if (params != null) {
      final String tags = philomenaHotWindowTags(
        params.value.tags,
        number: number,
        unit: unit,
      );
      if (tags != params.value.tags) {
        params.update((value) => value.copyWith(tags: tags));
      }
    }
  }

  void _commit({String? unit}) {
    final int? parsed = int.tryParse(_controller.text.trim());
    if (parsed == null || parsed <= 0) {
      _controller.text = '$_appliedNumber';
      if (unit != null) _apply(_appliedNumber, unit);
      return;
    }
    _apply(parsed, unit ?? _unit);
  }

  void _onNumberChanged(String value) {
    _debounce?.cancel();
    final int? parsed = int.tryParse(value.trim());
    if (parsed == null || parsed <= 0) return;
    _debounce = Timer(const Duration(milliseconds: 600), () {
      if (mounted) _commit();
    });
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle labelStyle =
        theme.textTheme.labelLarge ?? const TextStyle();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Row(
        children: [
          Icon(
            Icons.local_fire_department,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 8),
          Text('Hot window', style: labelStyle),
          const SizedBox(width: 12),
          SizedBox(
            width: 64,
            child: TextField(
              controller: _controller,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
              ),
              onChanged: _onNumberChanged,
              onSubmitted: (_) => _commit(),
              onEditingComplete: _commit,
              onTapOutside: (_) {
                _commit();
                FocusScope.of(context).unfocus();
              },
            ),
          ),
          const SizedBox(width: 8),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _unit,
              isDense: true,
              style: theme.textTheme.bodyMedium,
              borderRadius: BorderRadius.circular(12),
              items: [
                for (final String option in philomenaHotWindowUnits)
                  DropdownMenuItem(value: option, child: Text(option)),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() => _unit = value);
                // Commit any uncommitted number with the new
                // unit instead of discarding the edit.
                _commit(unit: value);
              },
            ),
          ),
          const SizedBox(width: 4),
          Text('ago', style: labelStyle),
          IconButton(
            icon: const Icon(Icons.check),
            tooltip: 'Apply hot window',
            visualDensity: VisualDensity.compact,
            onPressed: _commit,
          ),
        ],
      ),
    );
  }
}
