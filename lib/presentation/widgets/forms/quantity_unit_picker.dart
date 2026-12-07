import 'package:flutter/material.dart';

import '../../../domain/quantity_units.dart';

class QuantityUnitPicker extends StatelessWidget {
  const QuantityUnitPicker({
    super.key,
    required this.unit,
    required this.onChanged,
    this.perHectare = false,
  });

  final QuantityUnit unit;
  final ValueChanged<QuantityUnit> onChanged;
  final bool perHectare;

  String _label(QuantityUnit choice) =>
      '${choice.label}${perHectare ? '/ha' : ''}';

  @override
  Widget build(BuildContext context) => PopupMenuButton<QuantityUnit>(
    tooltip: perHectare ? 'Unidad de dosis' : 'Unidad de cantidad',
    initialValue: unit,
    onSelected: onChanged,
    itemBuilder: (_) => [
      for (final choice in QuantityUnit.compatible(unit.family.majorUnit))
        PopupMenuItem(value: choice, child: Text(_label(choice))),
    ],
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(_label(unit)),
          const Icon(Icons.arrow_drop_down, size: 16),
        ],
      ),
    ),
  );
}

void convertQuantityInput(
  TextEditingController controller,
  QuantityUnit from,
  QuantityUnit to,
) {
  final value = from.parse(controller.text).base;
  if (value != null) controller.text = to.input(value);
}
