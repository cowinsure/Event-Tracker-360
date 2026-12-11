import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:sitelog/core/network/api_client.dart';
import 'package:sitelog/core/network/api_exception.dart';
import 'package:sitelog/core/theme/tokens.dart';
import 'package:sitelog/core/ui/common_widgets.dart';
import 'package:sitelog/features/items/data/item.dart';
import 'package:sitelog/features/items/data/item_repository.dart';
import 'package:sitelog/features/items/state/item_providers.dart';
import 'package:sitelog/features/updates/state/update_providers.dart';

const _commonUnits = ['pcs', 'set', 'sqft', 'rft', 'sqm', 'm', 'lot'];

/// Create a master item / sub-item, or edit one (team leaders and admins).
class ItemFormScreen extends ConsumerStatefulWidget {
  const ItemFormScreen({super.key, required this.projectId, this.itemId, this.parentId});

  final String projectId;
  final String? itemId;
  final String? parentId;

  bool get isEdit => itemId != null;

  @override
  ConsumerState<ItemFormScreen> createState() => _ItemFormScreenState();
}

class _ItemFormScreenState extends ConsumerState<ItemFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _placement = TextEditingController();
  final _quantity = TextEditingController(text: '1');
  final _unit = TextEditingController(text: 'pcs');
  final _weight = TextEditingController(text: '1');
  final _hours = TextEditingController();
  final _cost = TextEditingController();
  final _scope = TextEditingController();
  final _description = TextEditingController();
  final _directions = TextEditingController();
  Item? _original;
  bool _saving = false;
  Map<String, String> _serverErrors = const {};

  List<TextEditingController> get _all => [
    _name,
    _placement,
    _quantity,
    _unit,
    _weight,
    _hours,
    _cost,
    _scope,
    _description,
    _directions,
  ];

  @override
  void initState() {
    super.initState();
    if (widget.isEdit) {
      final item = ref.read(itemProvider(widget.itemId!)).asData?.value;
      if (item != null) _fill(item);
    }
  }

  void _fill(Item item) {
    _original = item;
    String n(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());
    _name.text = item.name;
    _placement.text = item.placement;
    _quantity.text = n(item.quantity);
    _unit.text = item.unit;
    _weight.text = n(item.weight);
    _hours.text = n(item.estimatedHours);
    _cost.text = n(item.cost);
    _scope.text = item.scope;
    _description.text = item.description;
    _directions.text = item.directions;
  }

  @override
  void dispose() {
    for (final c in _all) {
      c.dispose();
    }
    super.dispose();
  }

  Json _body() {
    String? dec(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    return {
      'name': _name.text.trim(),
      'placement': _placement.text.trim(),
      'quantity': dec(_quantity) ?? '1',
      'unit': _unit.text.trim(),
      'weight': dec(_weight) ?? '1',
      'estimated_hours': dec(_hours),
      'cost': dec(_cost),
      'scope': _scope.text.trim(),
      'description': _description.text.trim(),
      'directions': _directions.text.trim(),
    };
  }

  Future<void> _save() async {
    setState(() => _serverErrors = const {});
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = ref.read(itemRepositoryProvider);
    try {
      if (widget.isEdit) {
        await repo.edit(widget.itemId!, _body());
      } else {
        await repo.create({
          ..._body(),
          'project': widget.projectId,
          if (widget.parentId != null) 'parent': widget.parentId,
        });
      }
      ref.invalidate(timelineProvider);
      if (mounted) {
        showInfoSnack(context, widget.isEdit ? 'Saved' : 'Item added');
        context.pop();
      }
    } on ValidationException catch (e) {
      if (mounted) {
        setState(() => _serverErrors = e.fields);
        _form.currentState!.validate();
        showErrorSnack(context, e);
      }
    } on ApiException catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _numberValidator(String? v, String field, {bool required = false, bool positive = false}) {
    final server = _serverErrors[field];
    if (server != null) return server;
    final text = v?.trim() ?? '';
    if (text.isEmpty) return required ? 'Required' : null;
    final n = double.tryParse(text);
    if (n == null) return 'Enter a number';
    if (positive && n <= 0) return 'Must be more than 0';
    if (n < 0) return 'Cannot be negative';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final parent = widget.parentId == null ? null : ref.watch(itemProvider(widget.parentId!)).asData?.value;
    final title = widget.isEdit
        ? 'Edit ${_original?.name ?? 'item'}'
        : parent != null
        ? 'Add sub-item'
        : 'Add item';
    final numbers = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))];
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: Form(
        key: _form,
        child: ListView(
          padding: EdgeInsets.all(context.space.md),
          children: [
            if (parent != null)
              Padding(
                padding: EdgeInsets.only(bottom: context.space.md),
                child: Text('Part of: ${parent.name}', style: context.text.titleSmall),
              ),
            _Field(
              controller: _name,
              label: 'Name *',
              hint: parent == null ? 'e.g. Photo booth' : 'e.g. Board wall 10×10 ft',
              validator: (v) => _serverErrors['name'] ?? ((v == null || v.trim().isEmpty) ? 'Required' : null),
            ),
            _Field(controller: _placement, label: 'Placement', hint: 'Hall B, stall 12, left of stage…'),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: context.space.sm,
              children: [
                Expanded(
                  child: _Field(
                    controller: _quantity,
                    label: 'Quantity',
                    keyboard: const TextInputType.numberWithOptions(decimal: true),
                    formatters: numbers,
                    validator: (v) => _numberValidator(v, 'quantity', positive: true),
                  ),
                ),
                Expanded(
                  child: _Field(controller: _unit, label: 'Unit'),
                ),
              ],
            ),
            Padding(
              padding: EdgeInsets.only(bottom: context.space.md),
              child: Wrap(
                spacing: context.space.xs,
                children: [
                  for (final u in _commonUnits)
                    ActionChip(label: Text(u), onPressed: () => setState(() => _unit.text = u)),
                ],
              ),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: context.space.sm,
              children: [
                Expanded(
                  child: _Field(
                    controller: _weight,
                    label: 'Weight',
                    helper: 'Share of progress',
                    keyboard: const TextInputType.numberWithOptions(decimal: true),
                    formatters: numbers,
                    validator: (v) => _numberValidator(v, 'weight', positive: true),
                  ),
                ),
                Expanded(
                  child: _Field(
                    controller: _hours,
                    label: 'Estimated hours',
                    keyboard: const TextInputType.numberWithOptions(decimal: true),
                    formatters: numbers,
                    validator: (v) => _numberValidator(v, 'estimated_hours'),
                  ),
                ),
              ],
            ),
            _Field(
              controller: _cost,
              label: 'Cost (internal, hidden from client)',
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              formatters: numbers,
              validator: (v) => _numberValidator(v, 'cost'),
            ),
            _Field(controller: _directions, label: 'Directions for the field team', lines: 3),
            _Field(controller: _scope, label: 'Scope', lines: 3),
            _Field(controller: _description, label: 'Description', lines: 3),
            SizedBox(height: context.space.md),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : Text(widget.isEdit ? 'Save changes' : 'Add'),
            ),
            if (!widget.isEdit)
              Padding(
                padding: EdgeInsets.only(top: context.space.sm),
                child: Text(
                  'Needs a connection. Items are never deleted: you can disable them later with a reason.',
                  style: context.text.bodySmall?.copyWith(color: context.colors.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    this.hint,
    this.helper,
    this.lines = 1,
    this.keyboard,
    this.formatters,
    this.validator,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final String? helper;
  final int lines;
  final TextInputType? keyboard;
  final List<TextInputFormatter>? formatters;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: context.space.md),
      child: TextFormField(
        controller: controller,
        minLines: lines,
        maxLines: lines == 1 ? 1 : lines + 3,
        keyboardType: lines > 1 ? TextInputType.multiline : keyboard,
        inputFormatters: formatters,
        textCapitalization: keyboard == null ? TextCapitalization.sentences : TextCapitalization.none,
        decoration: InputDecoration(labelText: label, hintText: hint, helperText: helper),
        validator: validator,
      ),
    );
  }
}
