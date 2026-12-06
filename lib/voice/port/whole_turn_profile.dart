/// Whole-turn settings snapshotted at the start of each dictation.
final class WholeTurnProfile {
  const WholeTurnProfile({
    this.threads = 4,
    this.previewMs = 0,
    this.vad = false,
    this.vulkan = false,
    this.catalogHints = false,
    this.compactPauses = false,
    this.briefContext = false,
  });

  static const threadOptions = [2, 4, 6, 8];
  static const previewIntervals = [0, 1200, 2000, 3500];
  final int threads;
  final int previewMs;
  final bool vad;
  final bool vulkan;
  final bool catalogHints;
  final bool compactPauses;
  final bool briefContext;

  WholeTurnProfile copyWith({
    int? threads,
    int? previewMs,
    bool? vad,
    bool? vulkan,
    bool? catalogHints,
    bool? compactPauses,
    bool? briefContext,
  }) => WholeTurnProfile(
    threads: threads ?? this.threads,
    previewMs: previewMs ?? this.previewMs,
    vad: vad ?? this.vad,
    vulkan: vulkan ?? this.vulkan,
    catalogHints: catalogHints ?? this.catalogHints,
    compactPauses: compactPauses ?? this.compactPauses,
    briefContext: briefContext ?? this.briefContext,
  );

  Map<String, Object> get nativeSettings => {
    'wholeThreads': threads,
    'previewIntervalMs': previewMs,
    'wholeVad': vad,
    'wholeVulkan': vulkan,
    'wholeCatalogHints': catalogHints,
    if (compactPauses) 'wholeCompactPauses': true,
    if (briefContext) 'wholeBriefContext': true,
  };
}

/// Baseline terms are used to separate the authorized catalog names from the
/// fixed vocabulary delivered by the form.
const _baselineHintTerms = {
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
String wholeTurnCatalogHint(
  List<String> hints,
  int turn, {
  List<String>? priorityHints,
  int maxChars = 400,
}) {
  const referenceTerms = [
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
  final terms = priorityHints ?? referenceTerms;
  final excluded = priorityHints == null
      ? _baselineHintTerms
      : {for (final term in priorityHints) term.trim().toLowerCase()};
  final names = <String, String>{};
  for (final raw in hints) {
    final name = raw.trim().replaceAll(RegExp(r'[\x00-\x1F]'), ' ');
    final normalized = name.toLowerCase();
    if (name.isNotEmpty && !excluded.contains(normalized)) {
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
