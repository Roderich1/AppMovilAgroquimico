import 'package:agroquimicos/voice/port/whole_turn_transcription_adapter.dart';
import 'package:agroquimicos/voice/port/native_event_hub.dart';
import 'package:agroquimicos/voice/session/voice_session_controller.dart';
import 'package:agroquimicos/voice/session/voice_session_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const method = MethodChannel(WholeTurnTranscriptionAdapter.methodChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late List<MethodCall> calls;

  late Map<String, Object?> describe;

  setUp(() {
    calls = <MethodCall>[];
    describe = {'model': 'whisper-small-q5_1', 'airplaneMode': false};
    messenger.setMockMethodCallHandler(method, (call) async {
      calls.add(call);
      return call.method == 'describe' ? describe : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(method, null));
  });

  WholeTurnTranscriptionAdapter adapter() {
    final a = WholeTurnTranscriptionAdapter();
    addTearDown(a.dispose);
    return a;
  }

  void native(Map<String, Object?> payload) {
    messenger.handlePlatformMessage(
      WholeTurnTranscriptionAdapter.eventChannelName,
      const StandardMethodCodec().encodeSuccessEnvelope(payload),
      (_) {},
    );
  }

  Future<void> settle([int turns = 12]) async {
    for (var i = 0; i < turns; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  int lastGen() =>
      (calls.lastWhere((c) => c.method == 'start').arguments as Map)['gen']
          as int;

  Iterable<String> methods() => calls.map((c) => c.method);

  group('modelo ausente o inválido', () {
    test('sin modelo en el APK: no disponible, sin micrófono, y se puede '
        'escribir', () async {
      describe = {'unavailableReason': 'small-not-packaged'};
      final session = VoiceSessionController(port: adapter());
      addTearDown(session.dispose);

      await session.startListening();
      await settle();

      expect(session.snapshot.status, VoiceSessionStatus.recognizerUnavailable);
      expect(session.snapshot.errorDetail, 'small-not-packaged');
      expect(methods(), isNot(contains('start')));
      session.editText('dos litros de glifosato');
      expect(session.deliver()?.text, 'dos litros de glifosato');
    });

    for (final code in const [
      'model-integrity',
      'model-copy',
      'model-load',
      'native-lib',
    ]) {
      test('modelo declarado pero inválido ($code): no disponible antes de '
          'abrir el micrófono', () async {
        describe = {'unavailableReason': code};
        final port = adapter();
        final a = await port.checkAvailability('es-US');
        expect(a.recognizerAvailable, isFalse);
        expect(a.detail, code);
        expect(a.installedLocales, isEmpty);

        final session = VoiceSessionController(port: port);
        addTearDown(session.dispose);
        await session.startListening();
        await settle();
        expect(
          session.snapshot.status,
          VoiceSessionStatus.recognizerUnavailable,
        );
        expect(methods(), isNot(contains('start')));
        expect(session.snapshot.status.microphoneMayBeOpen, isFalse);
      });
    }

    test('si el modelo falla al cargar ya en el turno, el turno termina con '
        'su código y nada queda abierto', () async {
      final port = adapter();
      final session = VoiceSessionController(port: port);
      addTearDown(session.dispose);
      await session.startListening();
      await settle();
      expect(methods(), contains('start'));

      native({
        'type': 'error',
        'gen': lastGen(),
        'code': 'recognizerUnavailable',
        'detail': 'model-load',
      });
      native({'type': 'ended', 'gen': lastGen(), 'reason': 'error'});
      await settle();

      expect(session.snapshot.status, VoiceSessionStatus.recognizerUnavailable);
      expect(session.snapshot.errorDetail, 'model-load');
      expect(port.isTurnOpen, isFalse);
      session.editText('a mano');
      expect(session.deliver()?.text, 'a mano');
    });
  });

  group('#119 en el motor local', () {
    test('la baja de la pantalla anterior no deja sorda a la nueva', () async {
      final old = adapter();
      final fresh = adapter();
      final session = VoiceSessionController(port: fresh);
      addTearDown(session.dispose);

      // Flutter libera la ruta anterior después de montar la nueva.
      await old.dispose();
      expect(
        NativeEventHub.listenersOf(
          WholeTurnTranscriptionAdapter.eventChannelName,
        ),
        1,
      );

      await session.startListening();
      await settle();
      native({'type': 'stage', 'gen': lastGen(), 'stage': 'listening'});
      await settle();
      expect(session.snapshot.status, VoiceSessionStatus.listening);

      // Cerrar el adaptador anterior no cancela el turno nuevo.
      final released = calls.firstWhere((c) => c.method == 'dispose');
      expect((released.arguments as Map)['gen'], isNot(lastGen()));
    });

    test('denegar, reintentar y conceder con el motor local', () async {
      final port = adapter();
      final session = VoiceSessionController(port: port);
      addTearDown(session.dispose);

      await session.startListening();
      await settle();
      final first = lastGen();
      native({'type': 'stage', 'gen': first, 'stage': 'awaitingPermission'});
      await settle();
      expect(session.snapshot.status, VoiceSessionStatus.requestingPermission);
      native({
        'type': 'error',
        'gen': first,
        'code': 'permissionDenied',
        'detail': null,
      });
      await settle();
      expect(session.snapshot.status, VoiceSessionStatus.permissionDenied);

      await session.retry();
      await settle();
      final second = lastGen();
      expect(second, greaterThan(first));
      // Una denegación repetida del primer turno no cuenta para el segundo.
      native({
        'type': 'error',
        'gen': first,
        'code': 'permissionDenied',
        'detail': null,
      });
      native({'type': 'stage', 'gen': second, 'stage': 'listening'});
      await settle();
      expect(session.snapshot.status, VoiceSessionStatus.listening);
      expect(session.snapshot.errorCode, isNull);
    });
  });
}
