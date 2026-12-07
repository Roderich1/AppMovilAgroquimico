import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/local_data_providers.dart';
import '../../../domain/catalogs/product_presentation.dart';
import '../../../domain/money.dart';
import '../../../domain/quantity_units.dart';
import '../../widgets/forms/quantity_unit_picker.dart';
import '../../widgets/layout/common.dart' show showError;

Future<({PackageContent content, bool isDefault})?> showPresentationEditor(
  BuildContext context, {
  required String unit,
  ProductPresentation? presentation,
}) => showDialog(
  context: context,
  builder: (_) => _PresentationEditor(unit: unit, presentation: presentation),
);

Future<void> showProductPresentations(
  BuildContext context,
  Map<String, Object?> product,
) => showDialog<void>(
  context: context,
  builder: (_) => _PresentationsDialog(product: product),
);

class _PresentationsDialog extends ConsumerStatefulWidget {
  const _PresentationsDialog({required this.product});
  final Map<String, Object?> product;

  @override
  ConsumerState<_PresentationsDialog> createState() =>
      _PresentationsDialogState();
}

class _PresentationsDialogState extends ConsumerState<_PresentationsDialog> {
  int get productId => widget.product['id'] as int;
  String get unit => widget.product['unit'] as String;
  late var _rows = _load();

  Future<List<ProductPresentation>> _load() => ref
      .read(repositoryProvider)
      .productPresentations(productId, includeInactive: true);

  Future<void> _edit([ProductPresentation? row]) async {
    final value = await showPresentationEditor(
      context,
      unit: unit,
      presentation: row,
    );
    if (value == null || !mounted) return;
    await _save(
      value.content,
      id: row?.id,
      isDefault: value.isDefault,
      isActive: row?.isActive ?? true,
    );
  }

  Future<void> _save(
    PackageContent content, {
    int? id,
    bool isDefault = false,
    bool isActive = true,
  }) async {
    try {
      await ref
          .read(repositoryProvider)
          .saveProductPresentation(
            productId: productId,
            content: content,
            id: id,
            isDefault: isDefault,
            isActive: isActive,
          );
      if (!mounted) return;
      final rows = _load();
      setState(() => _rows = rows);
    } catch (error) {
      if (mounted) showError(context, error);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Presentaciones de ${widget.product['name']}'),
    content: SizedBox(
      width: 420,
      child: FutureBuilder<List<ProductPresentation>>(
        future: _rows,
        builder: (context, snapshot) {
          if (snapshot.hasError)
            return const Text('No se pudieron consultar las presentaciones.');
          final rows = snapshot.data;
          if (rows == null) return const LinearProgressIndicator();
          if (rows.isEmpty) return const Text('Todavía no hay presentaciones.');
          return SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final row in rows)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(row.content.label),
                    subtitle: Text(
                      [
                        formatQuantity(row.content.contentBase, unit),
                        if (!row.isActive) 'Archivada',
                        if (row.isDefault) 'Predeterminada',
                      ].join(' · '),
                    ),
                    onTap: () => _edit(row),
                    trailing: IconButton(
                      tooltip: row.isActive
                          ? 'Archivar presentación'
                          : 'Reactivar presentación',
                      icon: Icon(
                        row.isActive
                            ? Icons.archive_outlined
                            : Icons.unarchive_outlined,
                      ),
                      onPressed: () => _save(
                        row.content,
                        id: row.id,
                        isActive: !row.isActive,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cerrar'),
      ),
      FilledButton(
        onPressed: () => _edit(),
        child: const Text('Nueva presentación'),
      ),
    ],
  );
}

class _PresentationEditor extends StatefulWidget {
  const _PresentationEditor({required this.unit, this.presentation});
  final String unit;
  final ProductPresentation? presentation;

  @override
  State<_PresentationEditor> createState() => _PresentationEditorState();
}

class _PresentationEditorState extends State<_PresentationEditor> {
  late QuantityUnit unit = QuantityUnit.major(widget.unit);
  late final label = TextEditingController(
    text: widget.presentation?.content.label,
  );
  late final content = TextEditingController(
    text: widget.presentation == null
        ? ''
        : unit.input(widget.presentation!.content.contentBase),
  );
  late bool isDefault = widget.presentation?.isDefault ?? false;
  String? labelError;
  String? contentError;

  @override
  void dispose() {
    label.dispose();
    content.dispose();
    super.dispose();
  }

  void _submit() {
    final name = label.text.trim();
    final amount = unit.parse(content.text);
    if (name.isEmpty || (amount.base ?? 0) <= 0) {
      setState(() {
        labelError = name.isEmpty ? 'Indique un nombre para el envase.' : null;
        contentError = (amount.base ?? 0) <= 0
            ? amount.message ?? 'El contenido debe ser mayor que cero.'
            : null;
      });
      return;
    }
    Navigator.pop(context, (
      content: PackageContent(name, amount.base!, unit.family),
      isDefault: isDefault,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.presentation == null
          ? 'Nueva presentación'
          : 'Editar presentación',
    ),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: label,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: 'Nombre del envase',
              errorText: labelError,
            ),
          ),
          TextField(
            controller: content,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Contenido por envase',
              errorText: contentError,
              suffixIcon: QuantityUnitPicker(
                unit: unit,
                onChanged: (next) => setState(() {
                  convertQuantityInput(content, unit, next);
                  unit = next;
                  contentError = null;
                }),
              ),
            ),
          ),
          CheckboxListTile(
            value: isDefault,
            contentPadding: EdgeInsets.zero,
            title: const Text('Presentación predeterminada'),
            onChanged: (value) => setState(() => isDefault = value ?? false),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Guardar')),
    ],
  );
}
