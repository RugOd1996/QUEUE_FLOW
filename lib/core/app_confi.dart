import 'package:flutter_dotenv/flutter_dotenv.dart';

class AppConfig {
  AppConfig._();

  static const String environment = String.fromEnvironment(
    "APP_ENV",
    defaultValue: "local",
  );

  static String get envFile {
    switch (environment) {
      case 'local':
        return '.env.local';

      case 'production':
        return '.env.production';
      default:
        throw Exception('Environnement Inconnu : $environment');
    }
  }

  static String get supabaseUrl => dotenv.env['SUPABASE_URL'] ?? '';

  static String get supabasePublishableKey =>
      dotenv.env['SUPABASE_PUBLISHABLE_KEY'] ?? '';

  static bool get isLocal => environment == 'local';

  static bool get isProduction => environment == 'production';

  static Future<void> load() async {
    await dotenv.load(fileName: envFile);

    if (supabaseUrl.isEmpty) {
      throw Exception('SUPABASE_URL manquante');
    }

    if (supabasePublishableKey.isEmpty) {
      throw Exception('SUPABASE_PUBLISHABLE_KEY manquante');
    }
  }
}
