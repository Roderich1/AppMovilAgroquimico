import '../money.dart';
import '../numeric_input.dart';
import '../quantity_units.dart';
import '../sync/sync_types.dart' show BaseUnit;

class PackageContent {
  const PackageContent(this.label, this.contentBase, this.family);

  final String label;
  final int contentBase;
  final BaseUnit family;

  @override
  bool operator ==(Object other) =>
      other is PackageContent &&
      label == other.label &&
      contentBase == other.contentBase &&
      family == other.family;

  @override
  int get hashCode => Object.hash(label, contentBase, family);
}

class ProductPresentation {
  const ProductPresentation({
    required this.id,
    required this.content,
    required this.isDefault,
    required this.isActive,
  });

  factory ProductPresentation.fromRow(
    Map<String, Object?> row,
    BaseUnit family,
  ) => ProductPresentation(
    id: row['id'] as int,
    content: PackageContent(
      row['label'] as String,
      row['content_base'] as int,
      family,
    ),
    isDefault: row['is_default'] == 1,
    isActive: row['is_active'] == 1,
  );

  final int id;
  final PackageContent content;
  final bool isDefault;
  final bool isActive;
}

typedef PackageQuantity = ({PackageContent content, int count});
typedef PackagePrice = ({PackageContent content, int minor, bool total});

class PurchasedPackage {
  const PurchasedPackage({
    required this.content,
    required this.count,
    required this.originalSubtotalMinor,
  });

  final PackageContent content;
  final int count;
  final int originalSubtotalMinor;

  int? get quantityBase => packageQuantity(count, content.contentBase);

  int? unitPrice({int? fx}) {
    final quantity = quantityBase;
    if (quantity == null) return null;
    return _roundedProduct([
      originalSubtotalMinor,
      baseUnitsPerMajor,
      fx ?? fxScale,
    ], BigInt.from(quantity) * BigInt.from(fxScale));
  }

  int? subtotalBob(int? fx) => _roundedProduct([
    originalSubtotalMinor,
    fx ?? fxScale,
  ], BigInt.from(fxScale));

  static int? subtotalFromPrice(int count, int priceMinor) =>
      _roundedProduct([count, priceMinor], BigInt.one);

  static int? _roundedProduct(List<int> parts, BigInt divisor) {
    if (parts.any((value) => value <= 0)) return null;
    final product = parts.fold(
      BigInt.one,
      (total, value) => total * BigInt.from(value),
    );
    final amount = (product + divisor ~/ BigInt.two) ~/ divisor;
    return amount <= BigInt.from(maxBaseQuantity) ? amount.toInt() : null;
  }
}

String? purchasedPackageLabel(Map<String, Object?> line) {
  final label = line['package_label'];
  final count = line['package_count'];
  return label is String && count is int ? '$count × $label' : null;
}
