import 'package:flutter_tts/flutter_tts.dart';

/// Device text-to-speech, French. Interrupts the previous phrase so the
/// most recent (most relevant) instruction always wins.
class VoiceService {
  final FlutterTts _tts = FlutterTts();
  bool _ready = false;
  bool muted = false;

  Future<void> init() async {
    if (_ready) return;
    try {
      await _tts.setLanguage('fr-FR');
      await _tts.setSpeechRate(0.5);
      await _tts.awaitSpeakCompletion(false);
      _ready = true;
    } catch (_) {
      // TTS unavailable: navigation keeps working visually.
    }
  }

  Future<void> say(String text) async {
    if (muted || text.trim().isEmpty) return;
    await init();
    try {
      await _tts.stop();
      await _tts.speak(text);
    } catch (_) {}
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
