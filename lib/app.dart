import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/features/authentification/auth_provider.dart';
import 'package:queue_flow/features/authentification/auth_screen.dart';
import 'package:queue_flow/features/establishments/create_establichments_screen.dart';
import 'package:queue_flow/features/tickets/agent_dashboard_screen.dart';
import 'package:queue_flow/features/tickets/my_tickets_screen.dart';

import 'features/establishments/establishments_list_screen.dart';
import 'features/establishments/admin_establishments_screen.dart';

class QueueFlowApp extends ConsumerWidget {
  const QueueFlowApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'QueueFlow',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.blue),
        useMaterial3: true,
      ),
      home: const _HomeScreen(),
    );
  }
}

class _HomeScreen extends ConsumerWidget {
  const _HomeScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);
    final isLoggedIn = user != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('QueueFlow'),

        actions: [
          if (!isLoggedIn)
            TextButton.icon(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AuthScreen()),
                );
              },
              icon: const Icon(Icons.login),
              label: const Text('Connexion'),
            ),
        ],
      ),

      body: const EstablishmentsListScreen(),

      floatingActionButton: isLoggedIn
          ? FloatingActionButton.extended(
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const CreateEstablishmentScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.add),
              label: const Text('Créer'),
            )
          : null,

      drawer: isLoggedIn
          ? Drawer(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  const DrawerHeader(
                    decoration: BoxDecoration(color: Colors.blue),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Icon(Icons.queue, color: Colors.white, size: 40),
                        SizedBox(height: 8),
                        Text(
                          'QueueFlow',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),

                  ListTile(
                    leading: const Icon(Icons.store),
                    title: const Text('Établissements'),
                    onTap: () => Navigator.pop(context),
                  ),

                  ListTile(
                    leading: const Icon(Icons.confirmation_number),
                    title: const Text('Mes tickets'),
                    onTap: () {
                      Navigator.pop(context);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const MyTicketsScreen(),
                        ),
                      );
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.support_agent),
                    title: const Text('Espace agent'),
                    onTap: () {
                      Navigator.pop(context);
                      _selectEstablishmentAndOpenAgentDashboard(context, ref);
                    },
                  ),

                  ListTile(
                    leading: const Icon(Icons.admin_panel_settings),
                    title: const Text('Administration'),
                    onTap: () {
                      Navigator.pop(context);

                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const AdminEstablishmentsScreen(),
                        ),
                      );
                    },
                  ),

                  const Divider(),

                  ListTile(
                    leading: const Icon(Icons.logout),
                    title: const Text('Se déconnecter'),
                    onTap: () async {
                      Navigator.pop(context);
                      await ref.read(authRepositoryProvider).signOut();
                    },
                  ),
                ],
              ),
            )
          : null,
    );
  }

  Future<void> _selectEstablishmentAndOpenAgentDashboard(
    BuildContext context,
    WidgetRef ref,
  ) async {
    // Pour le MVP : on ouvre un dialog qui demande l'ID de l'établissement.
    // (En Phase 11.5+, on listera les établissements où l'utilisateur est
    // membre via un provider dédié.)
    final ctrl = TextEditingController();
    final id = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Établissement'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'ID de l\'établissement',
            hintText: 'Copiez l\'ID depuis Supabase',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Annuler'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Ouvrir'),
          ),
        ],
      ),
    );
    if (id == null || id.isEmpty) return;
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AgentDashboardScreen(establishmentId: id),
      ),
    );
  }
}
