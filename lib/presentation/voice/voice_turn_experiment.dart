/// Diagnóstico de la compra por voz en turno entero (F09): modelo del
/// próximo turno, decodificación y métricas de los turnos.
///
/// La compra usa siempre el turno entero con Whisper small y haz de 5
/// ([purchaseVoiceWholeTurn]); esta tarjeta sólo aparece en la compilación de
/// diagnóstico. Las métricas son números y códigos: nunca texto dictado ni
/// audio.
library;

import 'package:flutter/material.dart';

import '../../voice/port/whole_turn_profile.dart';
import '../../voice/port/voice_engine_diagnostics.dart';
import '../../voice/session/voice_session_controller.dart';
import '../../voice/session/voice_session_state.dart';
import 'voice_purchase_port.dart';

/// Tarjeta de diagnóstico en «Compra por voz»: modelo del próximo turno y
/// métricas de los turnos de esta sesión de la app. Sólo en la compilación de
/// diagnóstico ([enabled]).
class VoiceSingleTranscriberPanel extends StatefulWidget {
  const VoiceSingleTranscriberPanel({
    super.key,
    required this.session,
    this.enabled = voiceDiagnosticsBuild,
  });

  final VoiceSessionController session;
  final bool enabled;

  @override
  State<VoiceSingleTranscriberPanel> createState() =>
      _VoiceSingleTranscriberPanelState();
}

class _VoiceSingleTranscriberPanelState
    extends State<VoiceSingleTranscriberPanel> {
  @override
  Widget build(BuildContext context) {
    final experiment = VoiceExperiment.instance;
    if (!widget.enabled || !purchaseVoiceWholeTurn) {
      return const SizedBox.shrink();
    }
    final snapshot = widget.session.snapshot;
    final idle =
        !snapshot.status.microphoneMayBeOpen &&
        !snapshot.status.isTransition &&
        snapshot.status != VoiceSessionStatus.processing;
    final theme = Theme.of(context);
    final metrics = experiment.turnMetrics.reversed.take(6).toList();
    final profile = experiment.wholeTurnProfile;
    final processors = experiment.availableProcessors;
    final supportsVulkan =
        experiment.vulkanBuilt == true && experiment.vulkanDisabled != true;
    return Card(
      key: const Key('voz-experimento-panel'),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Diagnóstico de Compra por voz',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Whisper Small q5_1 · ${profile.threads} hilos solicitados · '
              'haz ${experiment.turnDecoding.beamSize} · ${profile.vulkan ? 'Vulkan' : 'CPU'}',
              style: theme.textTheme.bodySmall,
            ),
            if (idle)
              ExpansionTile(
                key: const Key('voz-experimento-opciones'),
                tilePadding: EdgeInsets.zero,
                title: const Text('Perfil del próximo dictado'),
                children: [
                  DropdownButton<int>(
                    key: const Key('voz-experimento-hilos'),
                    value: profile.threads,
                    isExpanded: true,
                    items: [
                      for (final threads in WholeTurnProfile.threadOptions)
                        DropdownMenuItem(
                          value: threads,
                          enabled:
                              processors == null ||
                              threads <= processors ||
                              threads == 4,
                          child: Text('$threads hilos'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null)
                        setState(
                          () => experiment.wholeTurnProfile = profile.copyWith(
                            threads: value,
                          ),
                        );
                    },
                  ),
                  DropdownButton<WholeTurnDecoding>(
                    key: const Key('voz-experimento-decodificacion'),
                    value: experiment.turnDecoding,
                    isExpanded: true,
                    items: [
                      for (final beam in WholeTurnDecoding.values)
                        DropdownMenuItem(
                          value: beam,
                          child: Text('Resultado final · haz ${beam.beamSize}'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null)
                        setState(() => experiment.turnDecoding = value);
                    },
                  ),
                  DropdownButton<int>(
                    key: const Key('voz-experimento-preview'),
                    value: profile.previewMs,
                    isExpanded: true,
                    items: [
                      for (final ms in WholeTurnProfile.previewIntervals)
                        DropdownMenuItem(
                          value: ms,
                          child: Text(
                            ms == 0
                                ? 'Sin vista previa'
                                : 'Vista previa cada $ms ms',
                          ),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null)
                        setState(
                          () => experiment.wholeTurnProfile = profile.copyWith(
                            previewMs: value,
                          ),
                        );
                    },
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Detección de voz Silero'),
                    value: profile.vad,
                    onChanged: experiment.vadPackaged != true
                        ? null
                        : (value) => setState(
                            () => experiment.wholeTurnProfile = profile
                                .copyWith(vad: value),
                          ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Comprimir pausas internas'),
                    value: profile.compactPauses,
                    onChanged: (value) => setState(
                      () => experiment.wholeTurnProfile = profile.copyWith(
                        compactPauses: value,
                      ),
                    ),
                  ),
                  if (voiceDiagnosticsBuild &&
                      const bool.fromEnvironment('AGRO_VOICE_BRIEF_CONTEXT'))
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('384 cuadros en dictados de hasta 5 s'),
                      value: profile.briefContext,
                      onChanged: (value) => setState(
                        () => experiment.wholeTurnProfile = profile.copyWith(
                          briefContext: value,
                        ),
                      ),
                    ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Pista de catálogo rotativa'),
                    value: profile.catalogHints,
                    onChanged: (value) => setState(
                      () => experiment.wholeTurnProfile = profile.copyWith(
                        catalogHints: value,
                      ),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Vulkan experimental'),
                    subtitle: !supportsVulkan
                        ? Text(
                            experiment.vulkanDisabled == true
                                ? 'Desactivado por recuperación'
                                : 'Librería Vulkan no disponible',
                          )
                        : null,
                    value: profile.vulkan,
                    onChanged: !supportsVulkan
                        ? null
                        : (value) => setState(
                            () => experiment.wholeTurnProfile = profile
                                .copyWith(vulkan: value),
                          ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      experiment.wholeTurnProfile = const WholeTurnProfile();
                      experiment.turnDecoding = WholeTurnDecoding.beam5;
                    }),
                    child: const Text('Restaurar perfil de referencia'),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    metrics.isEmpty
                        ? 'Todavía sin turnos en esta sesión.'
                        : 'Últimos turnos (sólo tiempos y códigos):',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                if (experiment.turnMetrics.isNotEmpty)
                  TextButton(
                    key: const Key('voz-experimento-borrar-metricas'),
                    onPressed: () => setState(experiment.clearTurnMetrics),
                    child: const Text('Borrar'),
                  ),
              ],
            ),
            for (final m in metrics)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  describeTurnMetric(m),
                  key: Key('voz-experimento-turno-${m.turn}'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            if (voiceRawQaEnabled) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Capturar transcripción cruda'),
                subtitle: const Text('Sólo el último dictado en memoria.'),
                value: experiment.captureRawQa,
                onChanged: idle
                    ? (value) => setState(() {
                        experiment.captureRawQa = value;
                        experiment.lastRawQa = null;
                      })
                    : null,
              ),
              if (experiment.lastRawQa case final raw?)
                SelectableText(raw.text),
            ],
          ],
        ),
      ),
    );
  }
}

/// Una línea legible por turno. Sin texto dictado.
String describeTurnMetric(SingleTranscriberTurnMetric m) {
  String s(int ms) => (ms / 1000).toStringAsFixed(1).replaceAll('.', ',');
  final result = switch (m.outcome) {
    'ok' => m.hadText ? 'texto' : 'sin texto',
    'noSignal' => 'sin señal',
    'aborted' => 'tope agotado',
    'unavailable' => 'modelo no disponible',
    _ => 'error',
  };
  final close = switch (m.closedBy) {
    'maxDuration' => ' · cortado a los 30 s',
    'error' => ' · micrófono con error',
    _ => '',
  };
  final processed = m.processedAudioMs;
  final prepUs = m.preprocessUs;
  return 'Turno ${m.turn} · ${m.variant} · $result · audio ${s(m.audioMs)} s '
      '(habla ${s(m.speechMs)} s) · carga ${m.loadMs} ms · '
      '${processed == null ? '' : 'procesado ${s(processed)} s · '}'
      '${prepUs == null ? '' : 'preparación $prepUs µs · '}'
      'transcripción ${m.inferenceMs} ms$close'
      '${m.backend == null ? '' : ' · ${m.backend} · ${m.threads}/${m.threadsRequested} hilos'}'
      '${m.firstPreviewMs == null ? '' : ' · primer texto ${m.firstPreviewMs} ms'}'
      '${m.previewWaitMs == null ? '' : ' · espera de vista previa ${m.previewWaitMs} ms'}'
      '${m.fallback == null ? '' : ' · recuperación ${m.fallback}'}';
}
