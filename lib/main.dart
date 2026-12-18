import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/app.dart';
import 'package:queue_flow/core/supabase_client.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  //Initialisation Supabase
  await initSupabase();

  //Lancer l'app dans un ProviderScope
  runApp(const ProviderScope(child: QueueFlowApp()));
}
