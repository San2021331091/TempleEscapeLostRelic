import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

import 'app/app.dart';
import 'screens/menu_screens.dart';
import 'services/audio_service.dart';
import 'services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // App env asset contains ONLY the backend URL (never secrets).
  // If it is missing the game still starts; the AI service falls back
  // to the emulator default URL.
  try {
    await dotenv.load(fileName: 'assets/env/app.env');
  } catch (_) {
    // Non-fatal: AI assistant uses its fallback BACKEND_URL.
  }
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  final storage = await StorageService.load();
  final audio = AudioService(storage);
  runApp(TempleEscapeApp(services: AppServices(storage, audio)));
}
