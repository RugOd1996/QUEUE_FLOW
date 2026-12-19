import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/features/establishments/establishments_detail_screen.dart';

import '../../core/error_mapper.dart';
import '../tickets/agent_dashboard_screen.dart';
import 'establishments_providers.dart';

class MyEstablishmentsScreen extends ConsumerWidget {
  const MyEstablishmentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(myEstablishmentsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Mes établissements')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(mapErrorToMessage(err), textAlign: TextAlign.center),
          ),
        ),
        data: (establishments) {
          if (establishments.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.business, size: 64, color: Colors.grey),
                    SizedBox(height: 16),
                    Text(
                      'Vous n\'êtes membre d\'aucun établissement.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Créez-en un depuis l\'accueil ou demandez à un owner de vous ajouter.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(myEstablishmentsProvider),
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: establishments.length,
              itemBuilder: (context, index) {
                final e = establishments[index];
                return _MyEstablishmentCard(establishment: e);
              },
            ),
          );
        },
      ),
    );
  }
}

class _MyEstablishmentCard extends StatelessWidget {
  final Map<String, dynamic> establishment;

  const _MyEstablishmentCard({required this.establishment});

  @override
  Widget build(BuildContext context) {
    final id = establishment['id'] as String;
    final name = establishment['name'] as String? ?? 'Sans nom';
    final status = establishment['status'] as String? ?? 'pending';
    final role = establishment['my_role'] as String? ?? '?';
    final canOperate = role == 'owner' || role == 'manager' || role == 'agent';
    final canManage = role == 'owner' || role == 'manager';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => EstablishmentDetailScreen(establishmentId: id),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 22,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .primaryContainer,
                    child: Text(
                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            _RoleChip(role: role),
                            const SizedBox(width: 6),
                            if (status != 'approved')
                              _StatusChip(status: status),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (canOperate) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  AgentDashboardScreen(establishmentId: id),
                            ),
                          );
                        },
                        icon: const Icon(Icons.support_agent, size: 18),
                        label: const Text('Dashboard agent'),
                      ),
                    ),
                    if (canManage) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => EstablishmentDetailScreen(
                                  establishmentId: id,
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.settings, size: 18),
                          label: const Text('Gérer'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleChip extends StatelessWidget {
  final String role;

  const _RoleChip({required this.role});

  @override
  Widget build(BuildContext context) {
    final (label, color) = _info(role);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  (String, Color) _info(String r) {
    switch (r) {
      case 'owner':
        return ('Propriétaire', Colors.purple);
      case 'manager':
        return ('Gestionnaire', Colors.blue);
      case 'agent':
        return ('Agent', Colors.green);
      default:
        return (r, Colors.grey);
    }
  }
}

class _StatusChip extends StatelessWidget {
  final String status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final (label, color) = _info(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: color,
        ),
      ),
    );
  }

  (String, Color) _info(String s) {
    switch (s) {
      case 'pending':
        return ('En attente', Colors.orange);
      case 'rejected':
        return ('Rejeté', Colors.red);
      case 'approved':
        return ('Approuvé', Colors.teal);
      default:
        return (s, Colors.grey);
    }
  }
}
