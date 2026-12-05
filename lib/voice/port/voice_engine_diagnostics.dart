/// Diagnóstico de la selección entre Vosk y la revisión (F09, POCO
/// 2026-11-09).
///
/// Dos piezas separadas:
///
/// * [phraseDiagnosticLine]: una línea **sólo con códigos y números** por
///   frase —duración y nivel del audio, cómo se cerró, qué pasó con la
///   revisión, qué motor se eligió, por qué regla y qué tipo de diferencia
///   hubo—. Va al registro de la app. Nunca lleva texto, cifras dictadas,
///   nombres ni huellas del contenido.
/// * [VoiceProposalsInspector]: lo que propuso cada motor, **con texto**,
///   sólo en la compilación de diagnóstico ([voiceDiagnosticsBuild]) y sólo
///   en memoria, para que la persona que dicta lo revise en pantalla. No va
///   al registro, ni a archivos, ni a la evidencia; se borra al cerrar la
///   vista, al descartar o registrar el borrador y al salir de la pantalla.
library;

import 'package:flutter/foundation.dart';

import 'whole_turn_profile.dart';
import 'review_discrepancy.dart';
import 'review_selection.dart';

/// Compilación de diagnóstico: `--dart-define=AGRO_VOICE_DIAG=true`. En
/// cualquier otra compilación el inspector no guarda nada y la vista no
/// existe.
const voiceDiagnosticsBuild = bool.fromEnvironment('AGRO_VOICE_DIAG');

bool _rawQaEnabled = false;

/// Sólo la inicialización de una instalación aislada puede habilitar la vista.
bool get voiceRawQaEnabled => _rawQaEnabled;

void configureVoiceRawQa({required bool isolated}) {
  _rawQaEnabled =
      isolated &&
      voiceDiagnosticsBuild &&
      const bool.fromEnvironment('AGRO_VOICE_RAW_QA');
}

/// Diagnóstico activo: la compilación de diagnóstico o, sólo en pruebas, la
/// habilitación explícita de [VoiceExperiment.debugAllowOutsideDiagnostics].
bool get voiceDiagnosticsActive =>
    voiceDiagnosticsBuild ||
    VoiceExperiment.instance.debugAllowOutsideDiagnostics;

/// Línea de diagnóstico de una frase. [info] es lo que mandó el lado nativo
/// (`phraseInfo`): sólo números y códigos. Las claves desconocidas no se
/// copian, para que nada más pueda colarse.
String phraseDiagnosticLine({
  required int turn,
  required int? seq,
  required Map<Object?, Object?> info,
  required Object? reviewMs,
  required ReviewVerdict verdict,
  required bool revised,
  required List<FactDiscrepancy> discrepancies,
  bool late = false,
}) {
  String n(String key, [String unit = '']) {
    final v = info[key];
    return v is num || v is bool ? '$v$unit' : '-';
  }

  String code(String key) {
    final v = info[key];
    return v is String && RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(v) ? v : '-';
  }

  final diffs = discrepancies.isEmpty
      ? 'ninguna'
      : discrepancies.map((d) => d.code).join(',');
  final took = reviewMs is num ? '${reviewMs}ms' : '-';
  return 'voz diag: turno=$turn frase=${seq ?? '-'} '
      'audio=${n('audioMs', 'ms')} cierre=${code('closedBy')} '
      'nivelTotal=${n('rmsDbfs', 'dBFS')} '
      'nivelHabla=${n('speechRmsDbfs', 'dBFS')} '
      'nivelSilencio=${n('silenceRmsDbfs', 'dBFS')} '
      'habla=${n('speechMs', 'ms')} metodo=${code('levelMethod')} '
      'pico=${n('peakDbfs', 'dBFS')} '
      'suelo=${n('floorDbfs', 'dBFS')} max=${n('loudestDbfs', 'dBFS')} '
      'sat=${n('clipPermille', 'permil')} voz=${n('voiceDetected')} '
      'silencioInicial=${n('leadingQuietMs', 'ms')} '
      'silencioFinal=${n('trailingQuietMs', 'ms')} '
      'descartado=${n('droppedMs', 'ms')} '
      'turnoCapturado=${n('turnCapturedMs', 'ms')} '
      'audioRevision=${n('reviewAudioMs', 'ms')} '
      'entrega=${n('closeToDeliverMs', 'ms')} '
      'revision=${code('reviewOutcome')} carga=${n('loadMs', 'ms')} '
      'cola=${n('queuedMs', 'ms')} inferencia=$took '
      'elegido=${late ? 'vosk(tardio)' : (revised ? 'revision' : 'vosk')} '
      'motivo=${late ? 'timedOut' : verdict.name} diferencias=$diffs';
}

/// Lo que propuso cada motor para una frase. Sólo vive en memoria.
@immutable
final class EngineProposal {
  const EngineProposal({
    required this.turn,
    required this.seq,
    required this.vosk,
    required this.review,
    required this.reviewOutcome,
    required this.verdict,
    required this.revised,
    required this.discrepancies,
    this.late = false,
    this.alternatives = const [],
    this.policyBUsedReview,
  });

  /// La misma propuesta, entregada con la política B.
  EngineProposal withPolicyB({required bool usedReview}) => EngineProposal(
    turn: turn,
    seq: seq,
    vosk: vosk,
    review: review,
    reviewOutcome: reviewOutcome,
    verdict: verdict,
    revised: revised,
    discrepancies: discrepancies,
    late: late,
    alternatives: alternatives,
    policyBUsedReview: usedReview,
  );

  /// La misma propuesta con una transcripción alternativa más.
  EngineProposal withAlternative(ReviewAlternative alternative) =>
      EngineProposal(
        turn: turn,
        seq: seq,
        vosk: vosk,
        review: review,
        reviewOutcome: reviewOutcome,
        verdict: verdict,
        revised: revised,
        discrepancies: discrepancies,
        late: late,
        alternatives: [...alternatives, alternative],
        policyBUsedReview: policyBUsedReview,
      );

  final int turn;
  final int? seq;
  final String vosk;

  /// Texto de la revisión, o `null` si no lo hubo.
  final String? review;

  /// Código del lado nativo (`ok`, `aborted`, `off`, `queue-full`…).
  final String reviewOutcome;
  final ReviewVerdict verdict;

  /// Se entregó el texto de la revisión.
  final bool revised;
  final List<FactDiscrepancy> discrepancies;

  /// La revisión llegó después del tope: se entregó Vosk.
  final bool late;

  /// Sólo diagnóstico: otras transcripciones de Whisper del mismo audio con
  /// otra pista. No llegan al formulario.
  final List<ReviewAlternative> alternatives;

  /// Con la política B activa: si se entregó la revisión (`true`) o Vosk
  /// (`false`). `null`: se entregó con la regla A.
  final bool? policyBUsedReview;
}

/// Otra transcripción de Whisper del mismo audio de la frase, con otra pista
/// (comparación de contextos, sólo diagnóstico).
@immutable
final class ReviewAlternative {
  const ReviewAlternative({
    required this.label,
    required this.text,
    required this.ms,
    required this.outcome,
    required this.discrepancies,
  });

  /// Qué pista se usó (`sin-pista`, `dominio`…).
  final String label;
  final String? text;
  final int ms;

  /// `ok`, `aborted`, `cancelled` o `error`.
  final String outcome;

  /// Diferencias de cifras frente a Vosk.
  final List<FactDiscrepancy> discrepancies;
}

/// Experimento de diagnóstico activo. Sólo tiene efecto en la compilación de
/// diagnóstico, sólo vive en memoria y vuelve a apagado al salir de la
/// pantalla.
final class VoiceExperiment {
  VoiceExperiment._();

  static final VoiceExperiment instance = VoiceExperiment._();

  /// Volver a transcribir cada frase con otras pistas, sobre el mismo audio
  /// en memoria, después de entregarla.
  bool compareContexts = false;

  /// Política experimental B: si la revisión es válida, se entrega su texto
  /// entero y sólo los campos afectados quedan por revisar. Apagada, la regla
  /// A de siempre. Sólo en la compilación de diagnóstico.
  bool policyB = false;

  bool get policyBActive =>
      (voiceDiagnosticsBuild || debugAllowOutsideDiagnostics) && policyB;

  /// Sólo pruebas: permite la política B fuera de la compilación de
  /// diagnóstico.
  @visibleForTesting
  bool debugAllowOutsideDiagnostics = false;

  /// Pistas alternativas por etiqueta (lista de nombres o términos; vacía =
  /// sin pista). La pista principal sigue siendo la del catálogo.
  Map<String, List<String>> comparisonHints = const {};

  /// Lo que se manda al motor al abrir un turno: vacío salvo en la
  /// compilación de diagnóstico con la comparación encendida.
  Map<String, List<String>> get activeComparisons =>
      voiceDiagnosticsBuild && compareContexts ? comparisonHints : const {};

  /// Variante del modelo de revisión del próximo turno entero (`base` o
  /// `small`). Un solo modelo por turno; nunca se combinan resultados.
  ///
  /// **small** desde el 2026-11-10, por decisión del autor (prioridad de
  /// precisión sobre la espera; no es una superioridad demostrada). base
  /// sigue empaquetado y elegible para volver atrás.
  String turnVariant = defaultTurnVariant;

  static const defaultTurnVariant = 'small';

  /// Decodificación del turno entero. Desde el 2026-11-10, haz de 5 a
  /// temperatura 0 y sin reintentos; la anterior ([WholeTurnDecoding.greedy])
  /// queda para volver atrás.
  WholeTurnDecoding turnDecoding = voiceDiagnosticsBuild
      ? switch (const int.fromEnvironment('AGRO_VOICE_DIAG_BEAM')) {
          1 => WholeTurnDecoding.greedy,
          2 => WholeTurnDecoding.beam2,
          3 => WholeTurnDecoding.beam3,
          _ => defaultTurnDecoding,
        }
      : defaultTurnDecoding;

  static const defaultTurnDecoding = WholeTurnDecoding.beam5;
  static const _diagnosticThreads = int.fromEnvironment(
    'AGRO_VOICE_DIAG_THREADS',
  );
  WholeTurnProfile wholeTurnProfile = WholeTurnProfile(
    threads:
        voiceDiagnosticsBuild &&
            WholeTurnProfile.threadOptions.contains(_diagnosticThreads)
        ? _diagnosticThreads
        : 4,
  );
  int? availableProcessors;
  bool? vulkanBuilt;
  bool? vulkanDisabled;
  bool? vadPackaged;

  /// Variantes que se pueden elegir (las que empaqueta
  /// `fetch_voice_models.sh both`).
  static const singleTranscriberVariants = ['base', 'small'];

  /// Métricas de los turnos enteros de esta sesión de la app: sólo números y
  /// códigos, nunca texto. En memoria, con tope; se borran a mano o al cerrar.
  final List<SingleTranscriberTurnMetric> turnMetrics = [];

  static const maxTurnMetrics = 50;

  bool captureRawQa = false;
  ({int turn, String text})? lastRawQa;

  void recordRawQa(int turn, String? text) {
    if (!voiceRawQaEnabled || !captureRawQa) return;
    lastRawQa = text == null ? null : (turn: turn, text: text);
  }

  void noteTurn(SingleTranscriberTurnMetric metric) {
    turnMetrics.add(metric);
    while (turnMetrics.length > maxTurnMetrics) {
      turnMetrics.removeAt(0);
    }
  }

  void clearTurnMetrics() => turnMetrics.clear();

  void reset() {
    compareContexts = false;
    policyB = false;
    debugAllowOutsideDiagnostics = false;
    comparisonHints = const {};
    captureRawQa = false;
    lastRawQa = null;
  }
}

/// Cómo decodifica Whisper el turno entero. Idioma `es`, sin traducción,
/// temperatura 0 y sin reintentos; sólo cambia el ancho del haz.
enum WholeTurnDecoding {
  /// Voraz: lo que se usó hasta el 2026-11-10 (y la revisión por frases).
  greedy(1, 'voraz'),

  /// Comparación en una compilación de diagnóstico.
  beam2(2, 'haz2'),

  /// Comparación en una compilación de diagnóstico.
  beam3(3, 'haz3'),

  /// Búsqueda en haz de ancho 5.
  beam5(5, 'haz5');

  const WholeTurnDecoding(this.beamSize, this.code);
  final int beamSize;
  final String code;
}

/// Métrica de un turno entero (experimento de un solo transcriptor): qué
/// modelo corrió, cómo terminó y cuánto tardó. Sin texto ni audio.
final class SingleTranscriberTurnMetric {
  const SingleTranscriberTurnMetric({
    required this.turn,
    required this.variant,
    required this.model,
    required this.outcome,
    required this.hadText,
    required this.audioMs,
    required this.speechMs,
    required this.speechDbfs,
    required this.loadMs,
    required this.inferenceMs,
    required this.closedBy,
    this.beamSize = 1,
    this.leadingQuietMs,
    this.trailingQuietMs,
    this.droppedMs = 0,
    this.processedAudioMs,
    this.preprocessUs,
    this.threads,
    this.threadsRequested,
    this.processors,
    this.firstPreviewMs,
    this.previewWaitMs,
    this.requestedBackend,
    this.backend,
    this.fallback,
    this.audioProfile,
    this.vadOutcome,
    this.promptProfile,
    this.previewIntervalMs,
    this.memoryPssKb,
    this.thermal,
    this.closeToReviewMs,
  });

  /// Ancho del haz con que se decodificó (1 = voraz), según el motor.
  final int beamSize;

  /// Silencio antes de la primera voz y después de la última, en el audio
  /// capturado (`null` si no se detectó voz). Un final cerca de 0 al pulsar
  /// «Terminar» indicaría que la última sílaba pudo quedar cortada.
  final int? leadingQuietMs;
  final int? trailingQuietMs;

  /// Audio que se perdió por la cola llena (debería ser 0).
  final int droppedMs;

  final int turn;

  /// `base`, `small` o `-` si el motor no la informó.
  final String variant;

  /// Nombre del modelo que realmente cargó el motor (`whisper-small-q5_1`…).
  final String model;

  /// `ok`, `aborted`, `error`, `unavailable`.
  final String outcome;

  /// Hubo texto (no vacío). No dice si fue correcto.
  final bool hadText;
  final int audioMs;
  final int speechMs;
  final int? speechDbfs;
  final int loadMs;
  final int inferenceMs;
  final int? processedAudioMs;
  final int? preprocessUs;
  final int? threads;
  final int? threadsRequested;
  final int? processors;
  final int? firstPreviewMs;
  final int? previewWaitMs;
  final int? previewIntervalMs;
  final int? memoryPssKb;
  final int? thermal;
  final int? closeToReviewMs;
  final String? requestedBackend;
  final String? backend;
  final String? fallback;
  final String? audioProfile;
  final String? vadOutcome;
  final String? promptProfile;

  /// `stoppedByUser`, `maxDuration`, `error`.
  final String closedBy;

  /// Línea de registro con códigos y números; ningún dato dictado.
  String get logLine =>
      'voz turno: turno=$turn variante=${_safe(variant)} modelo=${_safe(model)} '
      'resultado=${_safe(outcome)} texto=${hadText ? 'si' : 'no'} '
      'audio=${audioMs}ms habla=${speechMs}ms '
      'nivelHabla=${speechDbfs == null ? '-' : '${speechDbfs}dBFS'} '
      'carga=${loadMs}ms inferencia=${inferenceMs}ms cierre=${_safe(closedBy)} '
      'audioProcesadoMs=${processedAudioMs ?? '-'} preprocesoUs=${preprocessUs ?? '-'} hilos=${threads ?? '-'} '
      'haz=$beamSize silencioInicio=${leadingQuietMs ?? '-'}ms '
      'silencioFin=${trailingQuietMs ?? '-'}ms perdido=${droppedMs}ms '
      'hilosSolicitados=${threadsRequested ?? '-'} procesadores=${processors ?? '-'} '
      'backendSolicitado=${_safe(requestedBackend ?? '-')} backend=${_safe(backend ?? '-')} '
      'recuperacion=${_safe(fallback ?? '-')} audioPerfil=${_safe(audioProfile ?? '-')} '
      'vad=${_safe(vadOutcome ?? '-')} pista=${_safe(promptProfile ?? '-')} '
      'previewIntervalMs=${previewIntervalMs ?? '-'} primerTextoMs=${firstPreviewMs ?? '-'} '
      'previewEsperaMs=${previewWaitMs ?? '-'} cierreARevisionMs=${closeToReviewMs ?? '-'} '
      'pssKb=${memoryPssKb ?? '-'} termico=${thermal ?? '-'}';

  static String _safe(String value) =>
      RegExp(r'^[a-zA-Z0-9_.-]+$').hasMatch(value) ? value : '-';
}

/// Línea de diagnóstico de una transcripción alternativa: sólo códigos.
String comparisonDiagnosticLine({
  required int turn,
  required int? seq,
  required String label,
  required int ms,
  required String outcome,
  required List<FactDiscrepancy> discrepancies,
}) {
  final safeLabel = RegExp(r'^[a-zA-Z0-9-]+$').hasMatch(label) ? label : '-';
  final safeOutcome = RegExp(r'^[a-zA-Z-]+$').hasMatch(outcome) ? outcome : '-';
  final diffs = discrepancies.isEmpty
      ? 'ninguna'
      : discrepancies.map((d) => d.code).join(',');
  return 'voz diag comparar: turno=$turn frase=${seq ?? '-'} '
      'pista=$safeLabel resultado=$safeOutcome inferencia=${ms}ms '
      'diferenciasConVosk=$diffs';
}

/// Propuestas de los motores, en memoria, para la vista de diagnóstico.
///
/// Fuera de la compilación de diagnóstico [add] no guarda nada.
final class VoiceProposalsInspector extends ChangeNotifier {
  VoiceProposalsInspector._();

  static final VoiceProposalsInspector instance = VoiceProposalsInspector._();

  /// Tope: las frases más viejas salen primero.
  static const maxItems = 20;

  final List<EngineProposal> _items = <EngineProposal>[];

  List<EngineProposal> get items => List.unmodifiable(_items);

  void add(EngineProposal proposal) {
    if (!voiceDiagnosticsBuild) return;
    _items.add(proposal);
    while (_items.length > maxItems) {
      _items.removeAt(0);
    }
    notifyListeners();
  }

  /// Añade una transcripción alternativa a la propuesta de esa frase.
  void attach(int turn, int? seq, ReviewAlternative alternative) {
    final i = _items.indexWhere((p) => p.turn == turn && p.seq == seq);
    if (i < 0) return;
    _items[i] = _items[i].withAlternative(alternative);
    notifyListeners();
  }

  /// Anota qué entregó la política B para esa frase.
  void notePolicyB(int turn, int? seq, {required bool usedReview}) {
    final i = _items.indexWhere((p) => p.turn == turn && p.seq == seq);
    if (i < 0) return;
    _items[i] = _items[i].withPolicyB(usedReview: usedReview);
    notifyListeners();
  }

  /// Borra todo lo guardado.
  void clear() {
    if (_items.isEmpty) return;
    _items.clear();
    notifyListeners();
  }

  /// Sólo para pruebas: guarda aunque no sea la compilación de diagnóstico.
  @visibleForTesting
  void addForTest(EngineProposal proposal) {
    _items.add(proposal);
    notifyListeners();
  }
}
