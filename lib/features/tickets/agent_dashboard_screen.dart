import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/features/services/services_provider.dart';
import 'package:queue_flow/features/tickets/walk_in_ticket_screen.dart';

import '../../core/error_mapper.dart';
import '../counters/counters_providers.dart';
import 'tickets_providers.dart';

class AgentDashboardScreen extends ConsumerStatefulWidget {
  final String establishmentId;

  const AgentDashboardScreen({super.key, required this.establishmentId});

  @override
  ConsumerState<AgentDashboardScreen> createState() =>
      _AgentDashboardScreenState();
}

class _AgentDashboardScreenState extends ConsumerState<AgentDashboardScreen> {
  String? _selectedCounterId;
  String? _selectedServiceId;

  @override
  Widget build(BuildContext context) {
    final ticketsAsync = ref.watch(
      establishmentTicketsProvider(widget.establishmentId),
    );
    final countersAsync = ref.watch(
      countersByEstablishmentProvider(widget.establishmentId),
    );
    final servicesAsync = ref.watch(
      servicesByEstablishmentProvider(widget.establishmentId),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tableau de bord agent'),
        actions: [
          IconButton(
            icon: const Icon(Icons.person_add),
            tooltip: 'Nouveau walk-in',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => WalkInTicketScreen(
                    establishmentId: widget.establishmentId,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          // --- Sélection guichet + service ---
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                countersAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, _) => const Text('Erreur guichets'),
                  data: (counters) {
                    final activeCounters = counters
                        .where((c) => c['is_active'] == true)
                        .toList();
                    return DropdownButtonFormField<String>(
                      initialValue: _selectedCounterId,
                      decoration: const InputDecoration(
                        labelText: 'Guichet actif',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: activeCounters
                          .map(
                            (c) => DropdownMenuItem(
                              value: c['id'] as String,
                              child: Text(c['name'] as String? ?? '?'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _selectedCounterId = v),
                    );
                  },
                ),
                const SizedBox(height: 12),
                servicesAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (_, _) => const Text('Erreur services'),
                  data: (services) {
                    final activeServices = services
                        .where((s) => s['is_active'] == true)
                        .toList();
                    return DropdownButtonFormField<String>(
                      initialValue: _selectedServiceId,
                      decoration: const InputDecoration(
                        labelText: 'Service',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: activeServices
                          .map(
                            (s) => DropdownMenuItem(
                              value: s['id'] as String,
                              child: Text(s['name'] as String? ?? '?'),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setState(() => _selectedServiceId = v),
                    );
                  },
                ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed:
                      (_selectedCounterId == null || _selectedServiceId == null)
                      ? null
                      : _callNext,
                  icon: const Icon(Icons.campaign),
                  label: const Text('Appeler le suivant'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          // --- Liste des tickets ---
          Expanded(
            child: ticketsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, stack) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    mapErrorToMessage(err),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              data: (tickets) {
                // Filtrer par service sélectionné si présent.
                final filtered = _selectedServiceId == null
                    ? tickets
                    : tickets
                          .where((t) => t['service_id'] == _selectedServiceId)
                          .toList();

                // Trier : called > serving > waiting > autres.
                final sorted = [...filtered]
                  ..sort((a, b) {
                    final sa = _statusOrder(a['status'] as String? ?? '');
                    final sb = _statusOrder(b['status'] as String? ?? '');
                    if (sa != sb) return sa.compareTo(sb);
                    return ((a['ticket_number'] as int?) ?? 0).compareTo(
                      (b['ticket_number'] as int?) ?? 0,
                    );
                  });

                if (sorted.isEmpty) {
                  return const Center(
                    child: Text(
                      'Aucun ticket',
                      style: TextStyle(color: Colors.grey),
                    ),
                  );
                }

                return RefreshIndicator(
                  onRefresh: () async {
                    ref.invalidate(
                      establishmentTicketsProvider(widget.establishmentId),
                    );
                  },
                  child: ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: sorted.length,
                    itemBuilder: (context, index) {
                      return _AgentTicketCard(
                        ticket: sorted[index],
                        onRefresh: () {
                          ref.invalidate(
                            establishmentTicketsProvider(
                              widget.establishmentId,
                            ),
                          );
                        },
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  int _statusOrder(String s) {
    switch (s) {
      case 'called':
        return 1;
      case 'serving':
        return 2;
      case 'waiting':
        return 3;
      default:
        return 4;
    }
  }

  Future<void> _callNext() async {
    try {
      final repo = ref.read(ticketsRepositoryProvider);
      final ticket = await repo.callNextTicket(
        counterId: _selectedCounterId!,
        serviceId: _selectedServiceId!,
      );
      if (mounted) {
        ref.invalidate(establishmentTicketsProvider(widget.establishmentId));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Ticket #${ticket['ticket_number']} appelé !'),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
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

class _AgentTicketCard extends ConsumerStatefulWidget {
  final Map<String, dynamic> ticket;
  final VoidCallback onRefresh;

  const _AgentTicketCard({required this.ticket, required this.onRefresh});

  @override
  ConsumerState<_AgentTicketCard> createState() => _AgentTicketCardState();
}

class _AgentTicketCardState extends ConsumerState<_AgentTicketCard> {
  bool _loading = false;

  Future<void> _action(Future<void> Function() fn) async {
    setState(() => _loading = true);
    try {
      await fn();
      widget.onRefresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(mapErrorToMessage(e)),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ticketId = widget.ticket['id'] as String;
    final status = widget.ticket['status'] as String? ?? 'waiting';
    final number = widget.ticket['ticket_number'] as int? ?? 0;
    final source = widget.ticket['source'] as String? ?? 'remote';
    final customerName = widget.ticket['customer_name'] as String?;

    final repo = ref.read(ticketsRepositoryProvider);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  '#$number',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  source == 'walk_in' ? 'Sur place' : 'À distance',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _statusColor(status).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _statusLabel(status),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: _statusColor(status),
                    ),
                  ),
                ),
              ],
            ),
            if (customerName != null && customerName.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(customerName, style: TextStyle(color: Colors.grey[700])),
            ],
            const SizedBox(height: 12),
            // Actions selon le statut.
            if (status == 'called') ...[
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _loading
                          ? null
                          : () =>
                                _action(() async => repo.startTicket(ticketId)),
                      icon: const Icon(Icons.play_arrow, size: 18),
                      label: const Text('Démarrer'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _loading
                          ? null
                          : () => _action(
                              () async => repo.cancelTicket(ticketId),
                            ),
                      icon: const Icon(Icons.cancel, size: 18),
                      label: const Text('Annuler'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _loading
                          ? null
                          : () =>
                                _action(() async => repo.markNoShow(ticketId)),
                      icon: const Icon(Icons.person_off, size: 18),
                      label: const Text('Absent'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.orange,
                      ),
                    ),
                  ),
                ],
              ),
            ] else if (status == 'serving') ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _loading
                      ? null
                      : () =>
                            _action(() async => repo.completeTicket(ticketId)),
                  icon: const Icon(Icons.check),
                  label: const Text('Terminer'),
                  style: FilledButton.styleFrom(backgroundColor: Colors.green),
                ),
              ),
            ] else if (status == 'waiting') ...[
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _loading
                      ? null
                      : () => _action(() async => repo.cancelTicket(ticketId)),
                  icon: const Icon(Icons.cancel, size: 18),
                  label: const Text('Annuler'),
                  style: OutlinedButton.styleFrom(foregroundColor: Colors.red),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Color _statusColor(String s) {
    switch (s) {
      case 'waiting':
        return Colors.orange;
      case 'called':
        return Colors.blue;
      case 'serving':
        return Colors.green;
      case 'completed':
        return Colors.teal;
      case 'cancelled':
        return Colors.grey;
      case 'no_show':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  String _statusLabel(String s) {
    switch (s) {
      case 'waiting':
        return 'En attente';
      case 'called':
        return 'Appelé';
      case 'serving':
        return 'En cours';
      case 'completed':
        return 'Terminé';
      case 'cancelled':
        return 'Annulé';
      case 'no_show':
        return 'Absent';
      default:
        return s;
    }
  }
}
