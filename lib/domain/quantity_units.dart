import 'numeric_input.dart';
import 'sync/sync_types.dart' show BaseUnit;

/// Unidades de captura. El contrato y SQLite siguen usando BaseUnit.
enum QuantityUnit {
  liter('L', BaseUnit.ml, 1000),
  milliliter('mL', BaseUnit.ml, 1),
  cubicCentimeter('cc', BaseUnit.ml, 1),
  kilogram('kg', BaseUnit.g, 1000),
  gram('g', BaseUnit.g, 1);

  const QuantityUnit(this.label, this.family, this.factor);
  final String label;
  final BaseUnit family;
  final int factor;

  static QuantityUnit major(String unit) =>
      unit.toUpperCase() == 'KG' ? kilogram : liter;

  static List<QuantityUnit> compatible(String unit) =>
      unit.toUpperCase() == 'KG'
      ? const [kilogram, gram]
      : const [liter, milliliter, cubicCentimeter];

  BaseQuantityResult parse(String text) =>
      parseBaseQuantity(text, inBaseUnits: factor == 1);

  String input(int base) {
    final text = quantityDigits(base, factor);
    // «1,250» es ambiguo para la entrada es-BO. Un cero lo desambigua.
    return RegExp(r',\d{3}$').hasMatch(text) ? '${text}0' : text;
  }
}

/// Mantiene una escala común para cantidades que comparten la columna Unidad.
QuantityUnit displayQuantityUnit(String majorUnit, Iterable<int> quantities) {
  final major = QuantityUnit.major(majorUnit);
  if (quantities.any((base) => base != 0) &&
      quantities.every((base) => base > -1000 && base < 1000)) {
    return major.family == BaseUnit.ml
        ? QuantityUnit.milliliter
        : QuantityUnit.gram;
  }
  return major;
}

String quantityDigits(int base, int factor) {
  if (factor == 1) return base.toString();
  final whole = base ~/ factor;
  final fraction = base.remainder(factor).abs();
  if (fraction == 0) return whole.toString();
  final digits = fraction
      .toString()
      .padLeft(3, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  final sign = base < 0 && whole == 0 ? '-' : '';
  return '$sign$whole,$digits';
}

int? packageQuantity(int? count, int? contentBase) {
  if (count == null || contentBase == null || count <= 0 || contentBase <= 0) {
    return null;
  }
  if (count > maxBaseQuantity ~/ contentBase) return null;
  return count * contentBase;
}

/// Conserva el redondeo al entero base más cercano de la dosis por superficie.
int? quantityForArea(int doseBasePerHa, int areaM2) {
  if (doseBasePerHa < 0 || areaM2 < 0) return null;
  final result =
      (BigInt.from(doseBasePerHa) * BigInt.from(areaM2) + BigInt.from(5000)) ~/
      BigInt.from(10000);
  return result <= BigInt.from(maxBaseQuantity) ? result.toInt() : null;
}
