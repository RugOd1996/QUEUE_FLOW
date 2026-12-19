import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error_mapper.dart';
import 'tickets_providers.dart';

class TicketTrackingScreen extends ConsumerStatefulWidget {
  final String ticketId;

  const TicketTrackingScreen({super.key, required this.ticketId});

  @override
  ConsumerState<TicketTrackingScreen> createState() =>
      _TicketTrackingScreenState();
}

class _TicketTrackingScreenState extends ConsumerState<TicketTrackingScreen> {
  bool _loading = false;

  Future<void> _cancel() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Annuler le ticket ?'),
        content: const Text(
          'Cette action est irréversible. Vous perdrez votre place dans la file.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Non'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Annuler le ticket'),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() => _loading = true);
    try {
      final repo = ref.read(ticketsRepositoryProvider);
      await repo.cancelTicket(widget.ticketId);
      if (mounted) {
        ref.invalidate(myTicketsProvider);
        ref.invalidate(ticketPositionProvider(widget.ticketId));
        // Rafraîchir l'écran.
        setState(() => _loading = false);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(mapErrorToMessage(e)),
            backgroundColor: Colors.red,
          ),
        );
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final positionAsync = ref.watch(ticketPositionProvider(widget.ticketId));

    return Scaffold(
      appBar: AppBar(title: const Text('Suivi du ticket')),
      body: positionAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(mapErrorToMessage(err), textAlign: TextAlign.center),
          ),
        ),
        data: (pos) {
          final status = pos['ticket_status'] as String? ?? 'waiting';
          final ticketNumber = pos['ticket_number'] as int? ?? 0;
          final peopleAhead = pos['people_ahead'] as int? ?? 0;
          final estimated = pos['estimated_wait_minutes'] as int?;
          final serviceName = pos['service_name'] as String? ?? '';
          final queueStatus = pos['queue_status'] as String? ?? 'open';

          final isActive =
              status == 'waiting' || status == 'called' || status == 'serving';

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(ticketPositionProvider(widget.ticketId));
              ref.invalidate(myTicketsProvider);
            },
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // --- En-tête : numéro de ticket ---
                Center(
                  child: Column(
                    children: [
                      Text(
                        'Votre ticket',
                        style: TextStyle(color: Colors.grey[600], fontSize: 14),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '#$ticketNumber',
                        style: const TextStyle(
                          fontSize: 64,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        serviceName,
                        style: TextStyle(color: Colors.grey[700], fontSize: 16),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 32),

                // --- Carte de statut ---
                _StatusSection(status: status),

                const SizedBox(height: 24),

                // --- Position et temps (si waiting) ---
                if (status == 'waiting') ...[
                  _PositionCard(peopleAhead: peopleAhead, estimated: estimated),
                  const SizedBox(height: 16),
                ],

                // --- File suspendue/fermée ---
                if (queueStatus == 'suspended' || queueStatus == 'closed') ...[
                  Card(
                    color: Colors.orange.shade50,
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Icon(Icons.warning_amber, color: Colors.orange[800]),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              queueStatus == 'suspended'
                                  ? 'La file est temporairement suspendue.'
                                  : 'La file est fermée.',
                              style: TextStyle(color: Colors.orange[900]),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],

                // --- Bouton annuler (si active) ---
                if (isActive && status != 'serving') ...[
                  OutlinedButton.icon(
                    onPressed: _loading ? null : _cancel,
                    icon: const Icon(Icons.cancel_outlined),
                    label: const Text('Annuler mon ticket'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                      minimumSize: const Size.fromHeight(48),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                // --- Message si terminal ---
                if (!isActive) ...[
                  Text(
                    status == 'completed'
                        ? 'Ce ticket a été traité avec succès.'
                        : status == 'cancelled'
                        ? 'Ce ticket a été annulé.'
                        : 'Ce ticket a expiré (client absent).',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.grey[600]),
                  ),
                ],

                const SizedBox(height: 16),

                // --- Info ---
                Text(
                  'Tirez vers le bas pour rafraîchir.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.grey[500],
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StatusSection extends StatelessWidget {
  final String status;

  const _StatusSection({required this.status});

  @override
  Widget build(BuildContext context) {
    final (icon, title, subtitle, color) = _info(status);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(icon, size: 40, color: color),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(color: Colors.grey[700], fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  (IconData, String, String, Color) _info(String s) {
    switch (s) {
      case 'waiting':
        return (
          Icons.hourglass_top,
          'En attente',
          'Vous êtes dans la file. Restez connecté.',
          Colors.orange,
        );
      case 'called':
        return (
          Icons.campaign,
          'Appelé !',
          'Présentez-vous au guichet.',
          Colors.blue,
        );
      case 'serving':
        return (
          Icons.support_agent,
          'En cours de traitement',
          'Votre demande est en cours.',
          Colors.green,
        );
      case 'completed':
        return (
          Icons.check_circle,
          'Terminé',
          'Merci d\'avoir utilisé QueueFlow.',
          Colors.teal,
        );
      case 'cancelled':
        return (Icons.cancel, 'Annulé', 'Ce ticket a été annulé.', Colors.grey);
      case 'no_show':
        return (
          Icons.person_off,
          'Absent',
          'Vous n\'avez pas répondu à l\'appel.',
          Colors.red,
        );
      default:
        return (Icons.help, s, '', Colors.grey);
    }
  }
}

class _PositionCard extends StatelessWidget {
  final int peopleAhead;
  final int? estimated;

  const _PositionCard({required this.peopleAhead, required this.estimated});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Expanded(
              child: Column(
                children: [
                  Text(
                    '$peopleAhead',
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    peopleAhead == 1 ? 'personne devant' : 'personnes devant',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
            Container(width: 1, height: 50, color: Colors.grey[300]),
            Expanded(
              child: Column(
                children: [
                  Text(
                    estimated != null ? '~$estimated' : '—',
                    style: const TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    estimated != null ? 'minutes' : 'indisponible',
                    style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
