import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'port/speech_transcription_port.dart';
import 'port/whole_turn_transcription_adapter.dart';

typedef SpeechPortFactory = SpeechTranscriptionPort Function();

/// Cada pantalla recibe su propio puerto y lo libera al cerrar.
final speechPortFactoryProvider = Provider<SpeechPortFactory>(
  (ref) => WholeTurnTranscriptionAdapter.new,
);
