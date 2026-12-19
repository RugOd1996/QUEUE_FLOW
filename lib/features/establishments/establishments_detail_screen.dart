import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/features/services/services_form_screen.dart';

import '../../core/error_mapper.dart';
import '../services/services_list_widget.dart';
import '../counters/counters_management_screen.dart';
import '../tickets/agent_dashboard_screen.dart';
import 'establishments_providers.dart';
import 'role_helpers.dart';

class EstablishmentDetailScreen extends ConsumerWidget {
  final String establishmentId;

  const EstablishmentDetailScreen({super.key, required this.establishmentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(establishmentByIdProvider(establishmentId));
    final membershipAsync = ref.watch(myMembershipProvider(establishmentId));

    return Scaffold(
      appBar: AppBar(title: const Text('Établissement')),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(mapErrorToMessage(err), textAlign: TextAlign.center),
          ),
        ),
        data: (e) {
          final membership = membershipAsync.value;
          final canManage = RoleHelpers.canManage(membership);
          final canOperate = RoleHelpers.canOperate(membership);

          final name = e['name'] as String? ?? 'Sans nom';
          final description = e['description'] as String?;
          final category = e['category'] as String?;
          final address = e['address'] as String?;
          final status = e['status'] as String?;

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Row(
                children: [
                  CircleAvatar(
                    radius: 32,
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .primaryContainer,
                    child: Text(
                      name.isNotEmpty ? name[0].toUpperCase() : '?',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.bold,
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        if (status != null && status != 'approved')
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Chip(
                              label: Text(
                                status == 'pending' ? 'En attente' : 'Rejeté',
                              ),
                              backgroundColor: status == 'pending'
                                  ? Colors.orange.shade100
                                  : Colors.red.shade100,
                              side: BorderSide.none,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              if (category != null && category.isNotEmpty) ...[
                _InfoRow(
                  icon: Icons.category,
                  label: 'Catégorie',
                  value: category,
                ),
                const SizedBox(height: 12),
              ],
              if (address != null && address.isNotEmpty) ...[
                _InfoRow(
                  icon: Icons.location_on,
                  label: 'Adresse',
                  value: address,
                ),
                const SizedBox(height: 12),
              ],
              if (description != null && description.isNotEmpty) ...[
                const Text(
                  'Description',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(description),
                const SizedBox(height: 24),
              ],

              // Bouton "Dashboard agent" si membre actif.
              if (canOperate) ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => AgentDashboardScreen(
                            establishmentId: establishmentId,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.support_agent),
                    label: const Text('Ouvrir le dashboard agent'),
                  ),
                ),
                const SizedBox(height: 24),
              ],

              const Divider(),
              const SizedBox(height: 16),

              // --- Section Guichets ---
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Guichets',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  if (canManage)
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CountersManagementScreen(
                              establishmentId: establishmentId,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.support_agent, size: 18),
                      label: const Text('Gérer'),
                    ),
                ],
              ),
              if (canManage)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Les guichets sont nécessaires pour appeler les tickets et calculer le temps d\'attente.',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ),
              const SizedBox(height: 16),

              const Divider(),
              const SizedBox(height: 16),

              // --- Section Services ---
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Services',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  if (canManage)
                    FilledButton.tonalIcon(
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ServiceFormScreen(
                              establishmentId: establishmentId,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Ajouter'),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              ServicesListWidget(
                establishmentId: establishmentId,
                canManage: canManage,
              ),
            ],
          );
        },
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
              const SizedBox(height: 2),
              Text(value, style: const TextStyle(fontSize: 15)),
            ],
          ),
        ),
      ],
    );
  }
}
