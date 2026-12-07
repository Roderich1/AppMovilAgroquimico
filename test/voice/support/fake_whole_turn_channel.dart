import 'package:agroquimicos/voice/port/whole_turn_transcription_adapter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Simula el puente Android y conserva el adaptador Dart real del formulario.
final class FakeWholeTurnChannel {
  FakeWholeTurnChannel(this._tester) {
    _messenger.setMockMethodCallHandler(_events, (_) async => null);
    _messenger.setMockMethodCallHandler(_commands, (call) async {
      switch (call.method) {
        case 'describe':
          return {'model': 'whisper-small-q5_1'};
        case 'start':
          _starts.add((call.arguments as Map).cast<Object?, Object?>());
      }
      return null;
    });
    addTearDown(() {
      _messenger.setMockMethodCallHandler(_commands, null);
      _messenger.setMockMethodCallHandler(_events, null);
    });
  }

  static const _commands = MethodChannel(
    WholeTurnTranscriptionAdapter.methodChannelName,
  );
  static const _events = MethodChannel(
    WholeTurnTranscriptionAdapter.eventChannelName,
  );

  final WidgetTester _tester;
  final _starts = <Map<Object?, Object?>>[];

  TestDefaultBinaryMessenger get _messenger =>
      _tester.binding.defaultBinaryMessenger;

  Map<Object?, Object?> get start => _starts.single;

  void expectOperationalProfile() {
    expect(start['beamSize'], 5);
    expect(start['wholeThreads'], 8);
    expect(start['previewIntervalMs'], 0);
    expect(start['wholeVad'], isTrue);
    expect(start['wholeCompactPauses'], isTrue);
    expect(start['wholeVulkan'], isFalse);
    expect(start['wholeCatalogHints'], isTrue);
    expect(start.containsKey('wholeBriefContext'), isFalse);
  }

  Future<void> send(Map<String, Object?> event) async {
    await _messenger.handlePlatformMessage(
      _events.name,
      const StandardMethodCodec().encodeSuccessEnvelope({
        'gen': start['gen'],
        ...event,
      }),
      (_) {},
    );
    await _tester.pump();
  }
}
