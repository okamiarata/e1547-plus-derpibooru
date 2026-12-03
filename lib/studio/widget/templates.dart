import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// The Custom Requests page (creator mode): the artist's saved
/// commission templates — one reusable price per commission type
/// and medium.
///
/// Each template lists its name, type, cost and medium. Add, edit
/// and delete from here; "Use as new Request" opens the work
/// editor pre-filled from the template (title, price, technique,
/// template link), and "Use as new Project" does the same for a
/// project — with the cost as the project's budget instead of a
/// price. The artist sets every cost; no price is hard-coded.
class CustomRequestsPage extends StatefulWidget {
  const CustomRequestsPage({super.key});

  @override
  State<CustomRequestsPage> createState() => _CustomRequestsPageState();
}

class _CustomRequestsPageState extends State<CustomRequestsPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  late Future<List<StudioTemplate>> _templatesFuture = _load();

  Future<List<StudioTemplate>> _load() => _repository.allTemplates();

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() => _templatesFuture = _load());
  }

  Future<void> _editTemplate([StudioTemplate? template]) async {
    final StudioTemplate? saved = await showDialog<StudioTemplate>(
      context: context,
      builder: (context) => _TemplateDialog(template: template),
    );
    if (saved == null) return;
    if (saved.id == null) {
      await _repository.insertTemplate(saved);
    } else {
      await _repository.updateTemplate(saved);
    }
    _refresh();
  }

  Future<void> _confirmDelete(StudioTemplate template) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${template.name}?'),
        content: const Text(
          'This deletes the template. Works created from it keep '
          'their price or budget — only the link is lost.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await _repository.deleteTemplate(template.id!);
      _refresh();
    }
  }

  /// Opens the work editor pre-filled from [template]: the
  /// template's name as the title, its cost as the price (or the
  /// budget, for a project), its medium as the technique, and the
  /// template link kept on the new work.
  Future<void> _useAsWork(StudioTemplate template, StudioWorkKind kind) async {
    final bool isProject = kind == StudioWorkKind.project;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => WorkEditorPage(
          work: StudioWork(
            title: template.name,
            kind: kind,
            technique: template.medium.label,
            price: isProject ? null : template.cost,
            budget: isProject ? template.cost : null,
            templateId: template.id,
          ),
          allowedKinds: [kind],
        ),
      ),
    );
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const TransparentAppBar(
        child: DefaultAppBar(title: Text('Custom Requests')),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _editTemplate(),
        tooltip: 'Add template',
        child: const Icon(Icons.add),
      ),
      body: LimitedWidthLayout.builder(
        builder: (context) => ValueListenableBuilder<int>(
          valueListenable: StudioRepository.version,
          builder: (context, _, _) => FutureBuilder<List<StudioTemplate>>(
            future: _templatesFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: HexagonalLoadingIndicator());
              }
              if (snapshot.hasError) {
                return const IconMessage(
                  icon: Icon(Icons.warning_amber),
                  title: Text('Failed to load templates'),
                );
              }
              final List<StudioTemplate> templates = snapshot.data ?? [];
              if (templates.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.request_page, size: 48),
                        const SizedBox(height: 16),
                        Text(
                          'No custom requests yet',
                          style: Theme.of(context).textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Save a price for each kind of commission '
                          'you offer, then start a new request or '
                          'project from it in one tap.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => _editTemplate(),
                          icon: const Icon(Icons.add),
                          label: const Text('Add one'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              return ListView.builder(
                padding: LimitedWidthLayout.of(
                  context,
                ).padding.add(defaultActionListPadding),
                itemCount: templates.length,
                itemBuilder: (context, index) =>
                    _templateTile(templates[index]),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _templateTile(StudioTemplate template) {
    return Card(
      child: ListTile(
        leading: const Icon(Icons.request_page),
        title: Text(template.name),
        subtitle: Text(
          [template.type.label, template.medium.label].join(' • '),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              formatAmount(template.cost, 'USD'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            PopupMenuButton<String>(
              tooltip: 'Template actions',
              onSelected: (String action) {
                switch (action) {
                  case 'edit':
                    _editTemplate(template);
                  case 'delete':
                    _confirmDelete(template);
                  case 'request':
                    _useAsWork(template, StudioWorkKind.request);
                  case 'project':
                    _useAsWork(template, StudioWorkKind.project);
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(
                  value: 'request',
                  child: Text('Use as new Request'),
                ),
                PopupMenuItem(
                  value: 'project',
                  child: Text('Use as new Project'),
                ),
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
        onTap: () => _editTemplate(template),
      ),
    );
  }
}

/// Add/edit dialog for one template: name, commission type,
/// cost and medium. The cost is the artist's own price — the
/// field starts at 0 and is never pre-filled from anywhere else.
class _TemplateDialog extends StatefulWidget {
  const _TemplateDialog({this.template});

  final StudioTemplate? template;

  @override
  State<_TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends State<_TemplateDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.template?.name ?? '',
  );
  late final TextEditingController _costController = TextEditingController(
    text: widget.template == null
        ? ''
        : widget.template!.cost.toStringAsFixed(2),
  );

  late StudioTemplateType _type =
      widget.template?.type ?? StudioTemplateType.iconHeadshot;
  late StudioTemplateMedium _medium =
      widget.template?.medium ?? StudioTemplateMedium.digital;

  String? _error;

  @override
  void dispose() {
    _nameController.dispose();
    _costController.dispose();
    super.dispose();
  }

  void _save() {
    final String name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give the template a name.');
      return;
    }
    final double? cost = double.tryParse(
      _costController.text.trim().replaceAll(',', '.'),
    );
    if (cost == null || cost < 0) {
      setState(() => _error = 'The cost must be a number (0 or more).');
      return;
    }
    Navigator.of(context).pop(
      StudioTemplate(
        id: widget.template?.id,
        name: name,
        type: _type,
        cost: cost,
        medium: _medium,
        createdAt: widget.template?.createdAt,
        updatedAt: widget.template?.updatedAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.template == null ? 'New template' : 'Edit template'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Name *',
                  hintText: 'e.g. Fullbody digital',
                  border: OutlineInputBorder(),
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<StudioTemplateType>(
                initialValue: _type,
                decoration: const InputDecoration(
                  labelText: 'Type',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final StudioTemplateType type
                      in StudioTemplateType.values)
                    DropdownMenuItem(value: type, child: Text(type.label)),
                ],
                onChanged: (StudioTemplateType? value) =>
                    setState(() => _type = value ?? _type),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _costController,
                decoration: const InputDecoration(
                  labelText: 'Cost',
                  hintText: 'Your price for this commission',
                  border: OutlineInputBorder(),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 16),
              const Text(
                'Medium',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              SegmentedButton<StudioTemplateMedium>(
                segments: [
                  for (final StudioTemplateMedium medium
                      in StudioTemplateMedium.values)
                    ButtonSegment(value: medium, label: Text(medium.label)),
                ],
                selected: {_medium},
                onSelectionChanged: (Set<StudioTemplateMedium> value) =>
                    setState(() => _medium = value.single),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
