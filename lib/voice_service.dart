
import 'package:record/record.dart';
import 'package:path_provider/path_provider.dart';

class VoiceService {
  final AudioRecorder _recorder = AudioRecorder();

  String? _audioPath;

  // Démarrer l'enregistrement
  Future<void> startRecording() async {
    final autorise = await _recorder.hasPermission();

    if (!autorise) {
      throw Exception('Permission microphone refusée');
    }

    final dossier = await getTemporaryDirectory();

    _audioPath =
        '${dossier.path}/interlog_${DateTime.now().millisecondsSinceEpoch}.m4a';

    await _recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.aacLc,
        bitRate: 128000,
        sampleRate: 44100,
      ),
      path: _audioPath!,
    );
  }

  // Arrêter et récupérer le fichier audio
  Future<String?> stopRecording() async {
    return await _recorder.stop();
  }

  // Vérifier si l'enregistrement est actif
  Future<bool> isRecording() async {
    return await _recorder.isRecording();
  }

  // Libérer le microphone
  Future<void> dispose() async {
    await _recorder.dispose();
  }
}
