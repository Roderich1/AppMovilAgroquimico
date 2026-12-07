import 'package:agroquimicos/voice/port/whole_turn_transcription_adapter.dart';
import 'package:agroquimicos/voice/voice_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'la fábrica común construye un transcriptor independiente por formulario',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final factory = container.read(speechPortFactoryProvider);
      final purchase = factory();
      final application = factory();
      final plan = factory();
      addTearDown(purchase.dispose);
      addTearDown(application.dispose);
      addTearDown(plan.dispose);

      expect([
        purchase,
        application,
        plan,
      ], everyElement(isA<WholeTurnTranscriptionAdapter>()));
      expect({purchase, application, plan}, hasLength(3));
    },
  );
}
