import 'package:agroquimicos/voice/port/voice_engine_diagnostics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('la métrica publica el modelo y los tiempos con códigos válidos', () {
    const metric = SingleTranscriberTurnMetric(
      turn: 1,
      variant: 'small',
      model: 'whisper-small-q5_1',
      outcome: 'ok',
      hadText: true,
      audioMs: 4500,
      speechMs: 3200,
      speechDbfs: -23,
      loadMs: 0,
      inferenceMs: 1200,
      closedBy: 'stoppedByUser',
      threads: 8,
      beamSize: 5,
      fallback: 'texto de prueba que no debe salir',
    );

    expect(metric.logLine, contains('modelo=whisper-small-q5_1'));
    expect(metric.logLine, contains('inferencia=1200ms'));
    expect(metric.logLine, contains('hilos=8'));
    expect(metric.logLine, contains('haz=5'));
    expect(metric.logLine, contains('recuperacion=-'));
    expect(metric.logLine, isNot(contains('texto de prueba')));
  });

  test('el diagnóstico crudo requiere una instalación aislada', () {
    configureVoiceRawQa(isolated: false);
    expect(voiceRawQaEnabled, isFalse);
  });
}
