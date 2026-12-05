/// Purchase evaluation settings snapshotted at the start of each dictation.
final class PurchaseVoiceProfile {
  const PurchaseVoiceProfile({
    this.threads = 4,
    this.previewMs = 0,
    this.vad = false,
    this.vulkan = false,
    this.catalogHints = false,
  });

  static const threadOptions = [2, 4, 6, 8];
  static const previewIntervals = [0, 1200, 2000, 3500];
  final int threads;
  final int previewMs;
  final bool vad;
  final bool vulkan;
  final bool catalogHints;

  PurchaseVoiceProfile copyWith({
    int? threads,
    int? previewMs,
    bool? vad,
    bool? vulkan,
    bool? catalogHints,
  }) => PurchaseVoiceProfile(
    threads: threads ?? this.threads,
    previewMs: previewMs ?? this.previewMs,
    vad: vad ?? this.vad,
    vulkan: vulkan ?? this.vulkan,
    catalogHints: catalogHints ?? this.catalogHints,
  );

  Map<String, Object> get nativeSettings => {
    'wholeThreads': threads,
    'previewIntervalMs': previewMs,
    'wholeVad': vad,
    'wholeVulkan': vulkan,
    'wholeCatalogHints': catalogHints,
  };
}

/// Baseline terms are used to separate the authorized catalog names from the
/// fixed vocabulary delivered by the purchase form.
const purchaseBaselineTerms = {
  'bolivianos',
  'dólares',
  'litro',
  'litros',
  'kilo',
  'kilos',
  'por litro',
  'el litro',
  'por kilo',
  'el kilo',
  'en total',
  'por un total de',
};

/// Prices and amounts from the utterance never enter this list. Rotate the
/// sorted unique names and keep complete entries within the character budget.
String purchaseEvaluationHint(
  List<String> hints,
  int turn, {
  int maxChars = 400,
}) {
  const terms = [
    'bolivianos',
    'dólares',
    'litros',
    'mililitros',
    'kilos',
    'gramos',
    'precio unitario',
    'por litro',
    'cada litro',
    'por kilo',
    'cada kilo',
    'en total',
    'total de la línea',
    'herbicida',
    'fertilizante',
  ];
  final names = <String, String>{};
  for (final raw in hints) {
    final name = raw.trim().replaceAll(RegExp(r'[\x00-\x1F]'), ' ');
    final normalized = name.toLowerCase();
    if (name.isNotEmpty && !purchaseBaselineTerms.contains(normalized)) {
      names.putIfAbsent(normalized, () => name);
    }
  }
  final keys = names.keys.toList()..sort();
  final buffer = StringBuffer();
  void add(String term) {
    final separator = buffer.isEmpty ? '' : ', ';
    if (buffer.length + separator.length + term.length <= maxChars) {
      buffer.write(separator);
      buffer.write(term);
    }
  }

  for (final term in terms) {
    add(term);
  }
  for (var i = 0; i < keys.length; i++) {
    add(names[keys[(turn + i) % keys.length]]!);
  }
  return buffer.toString();
}
