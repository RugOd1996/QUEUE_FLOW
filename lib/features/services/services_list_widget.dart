import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/features/services/services_form_screen.dart';
import 'package:queue_flow/features/services/services_provider.dart';
import 'package:queue_flow/features/tickets/tickets_providers.dart';

import '../../core/error_mapper.dart';

/// Liste des services d'un établissement.
/// Utilisée dans EstablishmentDetailScreen.
class ServicesListWidget extends ConsumerWidget {
  final String establishmentId;
  final bool canManage;

  const ServicesListWidget({
    super.key,
    required this.establishmentId,
    this.canManage = false,
  }); // NOUVEAU — défaut false

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(
      servicesByEstablishmentProvider(establishmentId),
    );

    return servicesAsync.when(
      loading: () => const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: CircularProgressIndicator(),
        ),
      ),
      error: (err, stack) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          mapErrorToMessage(err),
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.red),
        ),
      ),
      data: (services) {
        if (services.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: Text(
                'Aucun service pour le moment.',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          );
        }

        return Column(
          children: [
            for (var i = 0; i < services.length; i++) ...[
              _ServiceCard(
                service: services[i],
                establishmentId: establishmentId,
                canManage: canManage,
              ),
              if (i < services.length - 1) const SizedBox(height: 12),
            ],
          ],
        );
      },
    );
  }
}

class _ServiceCard extends ConsumerWidget {
  final Map<String, dynamic> service;
  final String establishmentId;
  final bool canManage; // NOUVEAU

  const _ServiceCard({
    required this.service,
    required this.establishmentId,
    required this.canManage,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final serviceId = service['id'] as String;
    final name = service['name'] as String? ?? 'Sans nom';
    final description = service['description'] as String?;
    final duration = service['average_service_duration_minutes'] as int? ?? 0;
    final isActive = service['is_active'] as bool? ?? true;

    final waitAsync = ref.watch(serviceWaitTimeProvider(serviceId));

    // Vérifier si l'utilisateur est owner/manager de l'établissement.
    // (Amélioration : provider canManage )

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (!isActive)
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Chip(
                      label: const Text(
                        'Inactif',
                        style: TextStyle(fontSize: 11),
                      ),
                      backgroundColor: Colors.grey.shade200,
                      side: BorderSide.none,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                if (canManage)
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    tooltip: 'Modifier',
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ServiceFormScreen(
                            establishmentId: establishmentId,
                            existingService: service,
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),

            if (description != null && description.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                description,
                style: TextStyle(color: Colors.grey[700], fontSize: 13),
              ),
            ],

            const SizedBox(height: 12),

            Row(
              children: [
                Icon(Icons.timer_outlined, size: 16, color: Colors.grey[600]),
                const SizedBox(width: 4),
                Text('Durée moyenne : $duration min'),
              ],
            ),

            const SizedBox(height: 8),

            waitAsync.when(
              loading: () => const LinearProgressIndicator(),

              error: (_, _) => const Text(
                "Temps d'attente indisponible",
                style: TextStyle(fontSize: 12, color: Colors.grey),
              ),

              data: (data) {
                final waiting = data['waiting_count'] as int? ?? 0;
                final estimated = data['estimated_wait_minutes'] as int?;
                final activeCounters = data['active_counters'] as int? ?? 0;

                final queueStatus =
                    data['queue_status'] as String? ?? 'not_created';

                final isQueueUnavailable =
                    queueStatus == 'suspended' || queueStatus == 'closed';

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.people_outline,
                          size: 16,
                          color: Colors.grey[600],
                        ),
                        const SizedBox(width: 4),
                        Text('$waiting en attente'),

                        const SizedBox(width: 16),

                        Icon(Icons.schedule, size: 16, color: Colors.grey[600]),
                        const SizedBox(width: 4),
                        Text(
                          activeCounters == 0
                              ? 'Aucun guichet actif'
                              : estimated != null
                              ? '~$estimated min'
                              : 'Indisponible',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey[600],
                          ),
                        ),
                      ],
                    ),

                    if (queueStatus == 'suspended' ||
                        queueStatus == 'closed') ...[
                      const SizedBox(height: 8),
                      Text(
                        queueStatus == 'suspended'
                            ? 'File suspendue'
                            : 'File fermée',
                        style: const TextStyle(
                          color: Colors.orange,
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                        ),
                      ),
                    ],

                    const SizedBox(height: 12),

                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: (!isActive || isQueueUnavailable)
                            ? null
                            : () => _takeTicket(context, ref, serviceId),
                        icon: const Icon(Icons.confirmation_number),
                        label: const Text('Prendre un ticket'),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _takeTicket(
    BuildContext context,
    WidgetRef ref,
    String serviceId,
  ) async {
    try {
      // Appel RPC take_ticket
      final ticketRepo = ref.read(ticketsRepositoryProvider);
      final result = await ticketRepo.takeTicket(serviceId);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Ticket n°${result['ticket_number']} pris avec succès !',
            ),
            backgroundColor: Colors.green,
          ),
        );
        // Rafraîchir le temps d'attente
        ref.invalidate(serviceWaitTimeProvider(serviceId));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(mapErrorToMessage(e)),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }
}
