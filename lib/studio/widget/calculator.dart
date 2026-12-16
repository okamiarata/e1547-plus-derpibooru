import 'package:e1547/app/app.dart';
import 'package:e1547/shared/shared.dart';
import 'package:e1547/studio/studio.dart';
import 'package:flutter/material.dart';

/// One editable quote line (a service/add-on or a material):
/// a name and a cost, each with its own controller.
class _EditableLine {
  _EditableLine({String label = '', double amount = 0, this.currency = ''})
    : labelController = TextEditingController(text: label),
      amountController = TextEditingController(
        text: amount == 0 ? '' : amount.toStringAsFixed(2),
      ),
      included = true;

  _EditableLine.fromLine(QuoteLine line)
    : labelController = TextEditingController(text: line.label),
      amountController = TextEditingController(
        text: line.amount == 0 ? '' : line.amount.toStringAsFixed(2),
      ),
      currency = line.currency,
      included = line.includeInTotal;

  final TextEditingController labelController;

  final TextEditingController amountController;

  /// The line's currency code, or '' for the quote's currency.
  final String currency;

  /// Whether the line counts towards the total (the per-material
  /// checkbox, round 24 E).
  bool included;

  QuoteLine get line => QuoteLine(
    label: labelController.text.trim(),
    amount:
        double.tryParse(amountController.text.trim().replaceAll(',', '.')) ?? 0,
    currency: currency,
    includeInTotal: included,
  );

  void dispose() {
    labelController.dispose();
    amountController.dispose();
  }
}

/// Suggested service/add-on lines the user can add from — the
/// amounts start at 0, the user prices each one.
const List<String> _serviceSuggestions = [
  'Additional character',
  'Background (simple)',
  'Background (detailed)',
  'Extra views / outfits',
  'Accessories',
  'NSFW fee',
];

/// Suggested material lines (for traditional work) — same idea.
const List<String> _materialSuggestions = [
  'Paper',
  'Paints',
  'Canvas',
  'Pencils',
  'Markers',
];

/// The price calculator (creator mode): builds a quote from a
/// base (a commission type, a saved template, or a custom
/// label + amount), service/add-on lines, material lines, a
/// rush/urgent fee (flat or a percentage of the subtotal) and
/// shipping — and shows the total live as lines change.
///
/// Opened with a [work], "Attach" saves the quote linked to that
/// work and sets the work's price (requests) or budget
/// (projects) to the total. Opened standalone, a work picker
/// chooses the request or project to attach to. Attaching again
/// updates the work's latest quote instead of piling up a new
/// one each time. The currency is an editable label only —
/// amounts are never converted.
class PriceCalculatorPage extends StatefulWidget {
  const PriceCalculatorPage({super.key, this.work});

  final StudioWork? work;

  @override
  State<PriceCalculatorPage> createState() => _PriceCalculatorPageState();
}

class _PriceCalculatorPageState extends State<PriceCalculatorPage> {
  late final StudioRepository _repository = StudioRepository(
    database: context.read<AppStorage>().sqlite,
  );

  /// The quote's currency (round 24, D3): a picker, not free
  /// text — the code is stored, the symbol + code is shown.
  late StudioCurrency _currency = widget.work?.currency ?? StudioCurrency.mxn;
  late final TextEditingController _baseLabelController =
      TextEditingController();
  late final TextEditingController _baseAmountController =
      TextEditingController();
  late final TextEditingController _rushValueController =
      TextEditingController();
  late final TextEditingController _shippingController =
      TextEditingController();

  final List<_EditableLine> _services = [];
  final List<_EditableLine> _materials = [];

  String _baseKey = 'custom';
  String _rushType = 'flat';

  late Future<List<StudioTemplate>> _templatesFuture = _repository
      .allTemplates();
  late Future<List<StudioWork>> _worksFuture = _repository.allWorks();

  /// The work picked in the standalone picker (null when opened
  /// with a work, or before picking one).
  int? _selectedWorkId;

  bool _saving = false;
  String? _message;

  /// True when the quote is for a project (its total becomes a
  /// budget, not a price).
  bool get _isProject =>
      widget.work?.kind == StudioWorkKind.project ||
      _selectedWork?.kind == StudioWorkKind.project;

  StudioWork? _selectedWork;

  @override
  void initState() {
    super.initState();
    StudioRepository.version.addListener(_refresh);
    _loadExistingQuote();
  }

  /// Pre-fills the calculator from the work's latest saved quote,
  /// so re-opening it edits the same estimate instead of starting
  /// blank.
  Future<void> _loadExistingQuote() async {
    final int? workId = widget.work?.id;
    if (workId == null) return;
    final List<StudioQuote> quotes = await _repository.allQuotes(
      workId: workId,
    );
    if (quotes.isEmpty || !mounted) return;
    final StudioQuote quote = quotes.first;
    setState(() {
      _currency = StudioCurrency.fromCode(quote.currency);
      _baseLabelController.text = quote.baseLabel;
      _baseAmountController.text = quote.baseAmount == 0
          ? ''
          : quote.baseAmount.toStringAsFixed(2);
      _services.addAll(quote.services.map(_EditableLine.fromLine));
      _materials.addAll(quote.materials.map(_EditableLine.fromLine));
      _rushType = quote.rushType;
      _rushValueController.text = quote.rushValue == 0
          ? ''
          : quote.rushValue.toStringAsFixed(2);
      _shippingController.text = quote.shipping == 0
          ? ''
          : quote.shipping.toStringAsFixed(2);
    });
  }

  @override
  void dispose() {
    StudioRepository.version.removeListener(_refresh);
    _baseLabelController.dispose();
    _baseAmountController.dispose();
    _rushValueController.dispose();
    _shippingController.dispose();
    for (final _EditableLine line in [..._services, ..._materials]) {
      line.dispose();
    }
    super.dispose();
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {
      _templatesFuture = _repository.allTemplates();
      _worksFuture = _repository.allWorks();
    });
  }

  double _parse(TextEditingController controller) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.')) ?? 0;

  /// The quote as it stands right now — rebuilt on every change,
  /// so the total below is always live.
  StudioQuote get _currentQuote => StudioQuote(
    workId: widget.work?.id ?? _selectedWorkId,
    kind: _isProject ? 'project' : 'request',
    currency: _currency.code,
    baseLabel: _baseLabelController.text.trim(),
    baseAmount: _parse(_baseAmountController),
    services: _services.map((line) => line.line).toList(),
    materials: _materials.map((line) => line.line).toList(),
    rushType: _rushType,
    rushValue: _parse(_rushValueController),
    shipping: _parse(_shippingController),
  );

  void _pickBase(String? key, List<StudioTemplate> templates) {
    if (key == null) return;
    setState(() {
      _baseKey = key;
      if (key.startsWith('template:')) {
        final int id = int.tryParse(key.substring('template:'.length)) ?? -1;
        final StudioTemplate? template = templates
            .where((template) => template.id == id)
            .firstOrNull;
        if (template != null) {
          _baseLabelController.text = template.name;
          _baseAmountController.text = template.cost.toStringAsFixed(2);
          _currency = template.currency;
        }
      } else if (key.startsWith('type:')) {
        final StudioTemplateType type = StudioTemplateType.fromName(
          key.substring('type:'.length),
        );
        _baseLabelController.text = type.label;
      }
    });
  }

  void _addLine(List<_EditableLine> lines, String label) {
    setState(() => lines.add(_EditableLine(label: label)));
  }

  /// Adds a material from the library, priced in its own
  /// currency and included in the total by default (round 24, E).
  Future<void> _addLibraryMaterial() async {
    final List<StudioMaterial> materials = await _repository.allMaterials();
    if (!mounted) return;
    final StudioMaterial? picked = await showDialog<StudioMaterial>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Add a material from the library')),
        content: SizedBox(
          width: double.maxFinite,
          child: materials.isEmpty
              ? Text(context.tr('No materials in the library yet — add them from the Materials page first.'),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: materials.length,
                  itemBuilder: (context, index) {
                    final StudioMaterial material = materials[index];
                    return ListTile(
                      leading: const Icon(Icons.inventory_2),
                      title: Text(material.name),
                      subtitle: Text(
                        formatCurrencyAmount(
                          material.price,
                          material.currency.code,
                        ),
                      ),
                      onTap: () => Navigator.of(context).pop(material),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.tr('Cancel')),
          ),
        ],
      ),
    );
    if (picked == null) return;
    setState(
      () => _materials.add(
        _EditableLine(
          label: picked.name,
          amount: picked.price,
          currency: picked.currency.code,
        ),
      ),
    );
  }

  void _removeLine(List<_EditableLine> lines, _EditableLine line) {
    setState(() {
      lines.remove(line);
      line.dispose();
    });
  }

  Future<void> _attach() async {
    final StudioWork? work = widget.work ?? _selectedWork;
    if (work == null || work.id == null) {
      setState(() => _message = 'Pick a request or project to attach this to.');
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      final StudioQuote quote = _currentQuote;
      final double total = quote.total;
      // Attach again updates the work's latest quote instead of
      // piling up a new one each time.
      final List<StudioQuote> existing = await _repository.allQuotes(
        workId: work.id,
      );
      if (existing.isNotEmpty) {
        await _repository.updateQuote(
          quote.copyWith(id: existing.first.id, workId: work.id),
        );
      } else {
        await _repository.insertQuote(quote.copyWith(workId: work.id));
      }
      // Requests take the total as their price, projects as
      // their budget.
      if (work.kind == StudioWorkKind.project) {
        await _repository.updateWork(work.copyWith(budget: total));
      } else {
        await _repository.updateWork(work.copyWith(price: total));
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            work.kind == StudioWorkKind.project
                ? 'Budget set to ${formatAmount(total, quote.currency)}.'
                : 'Price set to ${formatAmount(total, quote.currency)}.',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Could not attach the quote: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final StudioQuote quote = _currentQuote;
    final StudioWork? work = widget.work ?? _selectedWork;
    final double? budget = _isProject ? work?.budget : null;
    return Scaffold(
      appBar: TransparentAppBar(
        child: DefaultAppBar(title: Text(context.tr('Price calculator'))),
      ),
      // Sections keep the menu button: the drawer lives on this page.
      drawer: routerDrawerFor(context),
      body: LimitedWidthLayout.builder(
        builder: (context) => ListView(
          padding: LimitedWidthLayout.of(
            context,
          ).padding.add(defaultActionListPadding),
          children: [
            if (widget.work == null) ...[
              FutureBuilder<List<StudioWork>>(
                future: _worksFuture,
                builder: (context, snapshot) {
                  final List<StudioWork> works = snapshot.data ?? [];
                  return DropdownButtonFormField<int>(
                    initialValue: _selectedWorkId,
                    decoration: InputDecoration(
                      labelText: 'Attach to',
                      hintText: context.tr('Pick a request or project (optional)'),
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final StudioWork item in works)
                        DropdownMenuItem(
                          value: item.id,
                          child: Text(
                            '${item.title} (${item.kind.label})',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (int? value) => setState(() {
                      _selectedWorkId = value;
                      _selectedWork = works
                          .where((work) => work.id == value)
                          .firstOrNull;
                    }),
                  );
                },
              ),
              const SizedBox(height: 16),
            ] else if (widget.work != null)
              Text(
                'For ${widget.work!.title} (${widget.work!.kind.label})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            const SizedBox(height: 16),
            DropdownButtonFormField<StudioCurrency>(
              initialValue: _currency,
              decoration: InputDecoration(
                labelText: 'Currency',
                hintText: context.tr('Symbol + code — a label only, never converted'),
                border: OutlineInputBorder(),
              ),
              items: [
                for (final StudioCurrency currency in StudioCurrency.values)
                  DropdownMenuItem(
                    value: currency,
                    child: Text(currency.displayLabel),
                  ),
              ],
              onChanged: (StudioCurrency? value) =>
                  setState(() => _currency = value ?? StudioCurrency.mxn),
            ),
            const SizedBox(height: 16),
            const Text('Base', style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            FutureBuilder<List<StudioTemplate>>(
              future: _templatesFuture,
              builder: (context, snapshot) {
                final List<StudioTemplate> templates = snapshot.data ?? [];
                return DropdownButtonFormField<String>(
                  initialValue: _baseKey,
                  decoration: const InputDecoration(
                    labelText: 'Commission type or template',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'custom',
                      child: Text(context.tr('Custom base')),
                    ),
                    for (final StudioTemplate template in templates)
                      DropdownMenuItem(
                        value: 'template:${template.id}',
                        child: Text(
                          'Template: ${template.name} '
                          '(${formatCurrencyAmount(template.cost, template.currency.code)})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    for (final StudioTemplateType type
                        in StudioTemplateType.values)
                      DropdownMenuItem(
                        value: 'type:${type.name}',
                        child: Text(type.label),
                      ),
                  ],
                  onChanged: (String? value) => _pickBase(value, templates),
                );
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _baseLabelController,
                    decoration: const InputDecoration(
                      labelText: 'Base label',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 130,
                  child: TextField(
                    controller: _baseAmountController,
                    decoration: const InputDecoration(
                      labelText: 'Amount',
                      border: OutlineInputBorder(),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _linesSection(
              title: context.tr('Services / add-ons'),
              lines: _services,
              suggestions: _serviceSuggestions,
              addLabel: 'Add service',
            ),
            const SizedBox(height: 16),
            _linesSection(
              title: context.tr('Materials (traditional work)'),
              lines: _materials,
              suggestions: _materialSuggestions,
              addLabel: 'Add material',
              onAddLibrary: _addLibraryMaterial,
            ),
            const SizedBox(height: 16),
            Text(context.tr('Rush / urgent fee'),
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'flat', label: Text(context.tr('Flat amount'))),
                ButtonSegment(value: 'percent', label: Text(context.tr('% of subtotal'))),
              ],
              selected: {_rushType},
              onSelectionChanged: (Set<String> value) =>
                  setState(() => _rushType = value.single),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _rushValueController,
              decoration: InputDecoration(
                labelText: _rushType == 'percent' ? 'Rush fee (%)' : 'Rush fee',
                border: const OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _shippingController,
              decoration: InputDecoration(
                labelText: 'Shipping',
                hintText: context.tr('For physical / traditional work'),
                border: OutlineInputBorder(),
              ),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _totalRow(
                      'Subtotal',
                      formatCurrencyAmount(quote.subtotal, quote.currency),
                    ),
                    _totalRow(
                      'Rush fee',
                      formatCurrencyAmount(quote.rushAmount, quote.currency),
                    ),
                    _totalRow(
                      'Shipping',
                      formatCurrencyAmount(quote.shipping, quote.currency),
                    ),
                    const Divider(),
                    _totalRow(
                      'Total',
                      formatCurrencyAmount(quote.total, quote.currency),
                      bold: true,
                    ),
                    if (quote.hasMixedCurrencies) ...[
                      const SizedBox(height: 8),
                      Text(context.tr('Mixed currencies — totals are grouped by currency, nothing is converted:'),
                      ),
                      for (final MapEntry<String, double> entry
                          in quote.totalsByCurrency.entries)
                        _totalRow(
                          'Total (${entry.key})',
                          formatCurrencyAmount(entry.value, entry.key),
                          bold: entry.key == quote.currency,
                        ),
                    ],
                    if (_isProject) ...[
                      const Divider(),
                      _totalRow(
                        'Budget',
                        budget == null
                            ? 'Not set yet'
                            : formatAmount(budget, quote.currency),
                        bold: true,
                      ),
                      if (budget != null)
                        _totalRow(
                          budget >= quote.total
                              ? 'Remaining'
                              : 'Over budget by',
                          formatAmount(
                            (budget - quote.total).abs(),
                            quote.currency,
                          ),
                          bold: true,
                        )
                      else
                        Text(context.tr('Attach will set the budget to this total.')),
                    ],
                  ],
                ),
              ),
            ),
            if (_message != null) ...[
              const SizedBox(height: 16),
              Card(
                color: Theme.of(context).colorScheme.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('• $_message'),
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _saving ? null : _attach,
              icon: const Icon(Icons.link),
              label: Text(
                _saving
                    ? 'Attaching…'
                    : _isProject
                    ? 'Attach to project (set budget)'
                    : 'Attach to request (set price)',
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _totalRow(String label, String value, {bool bold = false}) {
    final TextStyle style = bold
        ? const TextStyle(fontWeight: FontWeight.bold)
        : const TextStyle();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }

  Widget _linesSection({
    required String title,
    required List<_EditableLine> lines,
    required List<String> suggestions,
    required String addLabel,
    VoidCallback? onAddLibrary,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        for (final _EditableLine line in lines)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: line.labelController,
                        decoration: const InputDecoration(
                          labelText: 'Name',
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 110,
                      child: TextField(
                        controller: line.amountController,
                        decoration: const InputDecoration(
                          labelText: 'Cost',
                          border: OutlineInputBorder(),
                        ),
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete),
                      tooltip: context.tr('Remove line'),
                      onPressed: () => _removeLine(lines, line),
                    ),
                  ],
                ),
                if (line.currency.isNotEmpty)
                  Row(
                    children: [
                      Checkbox(
                        value: line.included,
                        onChanged: (bool? value) =>
                            setState(() => line.included = value ?? true),
                      ),
                      Expanded(
                        child: Text(
                          line.included
                              ? 'Included in the total — priced in '
                                    '${line.currency}'
                              : 'Not charged — priced in ${line.currency}',
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final String suggestion in suggestions)
              ActionChip(
                label: Text('+ $suggestion'),
                onPressed: () => _addLine(lines, suggestion),
              ),
            ActionChip(
              label: Text('+ $addLabel'),
              onPressed: () => _addLine(lines, ''),
            ),
            if (onAddLibrary != null)
              ActionChip(
                label: Text(context.tr('+ From the materials library')),
                onPressed: onAddLibrary,
              ),
          ],
        ),
      ],
    );
  }
}
