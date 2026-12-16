import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_confi.dart';

Future<void> initSupabase() async {
  //Charger la configuration
  await AppConfig.load();

  //Initialiser Supabase
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
  );
}

/// Raccourci pour acceder au client Supabase partout
SupabaseClient get supabase => Supabase.instance.client;
