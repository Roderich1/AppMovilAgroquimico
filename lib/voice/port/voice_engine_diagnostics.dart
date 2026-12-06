/// Métricas y perfiles del turno completo de Whisper Small.
library;

import 'package:flutter/foundation.dart';

import 'whole_turn_profile.dart';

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

final class VoiceExperiment {
  VoiceExperiment._();

  static final VoiceExperiment instance = VoiceExperiment._();

  @visibleForTesting
  bool debugAllowOutsideDiagnostics = false;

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
    debugAllowOutsideDiagnostics = false;
    captureRawQa = false;
    lastRawQa = null;
  }
}

/// Cómo decodifica Whisper el turno entero. Idioma `es`, sin traducción,
/// temperatura 0 y sin reintentos; sólo cambia el ancho del haz.
enum WholeTurnDecoding {
  /// Voraz: perfil de diagnóstico.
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

  /// Variante del modelo empaquetado.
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
