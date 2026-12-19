import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:queue_flow/features/counters/counters_form_screen.dart';
import 'package:queue_flow/features/services/services_provider.dart';

import '../../core/error_mapper.dart';
import 'counters_providers.dart';

class CountersManagementScreen extends ConsumerWidget {
  final String establishmentId;

  const CountersManagementScreen({super.key, required this.establishmentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final countersAsync = ref.watch(
      countersByEstablishmentProvider(establishmentId),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Guichets'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Ajouter un guichet',
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      CounterFormScreen(establishmentId: establishmentId),
                ),
              );
            },
          ),
        ],
      ),
      body: countersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(mapErrorToMessage(err), textAlign: TextAlign.center),
          ),
        ),
        data: (counters) {
          if (counters.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.support_agent, size: 64, color: Colors.grey),
                    SizedBox(height: 16),
                    Text(
                      'Aucun guichet pour le moment.\n'
                      'Ajoutez-en avec le bouton +.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey),
                    ),
                  ],
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(countersByEstablishmentProvider(establishmentId));
              ref.invalidate(
                serviceLinksByEstablishmentProvider(establishmentId),
              );
            },
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: counters.length,
              itemBuilder: (context, index) {
                return _CounterCard(
                  counter: counters[index],
                  establishmentId: establishmentId,
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _CounterCard extends ConsumerStatefulWidget {
  final Map<String, dynamic> counter;
  final String establishmentId;

  const _CounterCard({required this.counter, required this.establishmentId});

  @override
  ConsumerState<_CounterCard> createState() => _CounterCardState();
}

class _CounterCardState extends ConsumerState<_CounterCard> {
  bool _loading = false;

  Future<void> _toggleActive(bool isActive) async {
    setState(() => _loading = true);
    try {
      final repo = ref.read(countersRepositoryProvider);
      await repo.setActive(
        counterId: widget.counter['id'] as String,
        isActive: isActive,
      );
      if (mounted) {
        ref.invalidate(countersByEstablishmentProvider(widget.establishmentId));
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
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final counterId = widget.counter['id'] as String;
    final name = widget.counter['name'] as String? ?? 'Sans nom';
    final isActive = widget.counter['is_active'] as bool? ?? true;

    // Récupérer les services de l'établissement.
    final servicesAsync = ref.watch(
      servicesByEstablishmentProvider(widget.establishmentId),
    );
    // Récupérer les liens service<->counter.
    final linksAsync = ref.watch(
      serviceLinksByEstablishmentProvider(widget.establishmentId),
    );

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
                Switch(
                  value: isActive,
                  onChanged: _loading ? null : _toggleActive,
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  tooltip: 'Modifier',
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CounterFormScreen(
                          establishmentId: widget.establishmentId,
                          existingCounter: widget.counter,
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
            if (!isActive)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Guichet inactif',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.orange[700],
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),
            const Text(
              'Services associés',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
            const SizedBox(height: 8),
            servicesAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => const Text(
                'Impossible de charger les services',
                style: TextStyle(color: Colors.red, fontSize: 12),
              ),
              data: (services) {
                if (services.isEmpty) {
                  return const Text(
                    'Aucun service. Créez-en un d\'abord.',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  );
                }

                final links = linksAsync.value ?? [];
                // Service IDs liés à CE counter.
                final linkedServiceIds = links
                    .where((l) => l['counter_id'] == counterId)
                    .map((l) => l['service_id'] as String)
                    .toSet();

                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: services.map((s) {
                    final serviceId = s['id'] as String;
                    final serviceName = s['name'] as String? ?? '?';
                    final isLinked = linkedServiceIds.contains(serviceId);

                    return FilterChip(
                      label: Text(serviceName),
                      selected: isLinked,
                      onSelected: _loading
                          ? null
                          : (selected) => _toggleLink(serviceId, selected),
                      selectedColor: Theme.of(context)
                          .colorScheme
                          .primaryContainer,
                    );
                  }).toList(),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleLink(String serviceId, bool link) async {
    setState(() => _loading = true);
    try {
      final repo = ref.read(countersRepositoryProvider);
      if (link) {
        await repo.linkToService(
          counterId: widget.counter['id'] as String,
          serviceId: serviceId,
        );
      } else {
        await repo.unlinkFromService(
          counterId: widget.counter['id'] as String,
          serviceId: serviceId,
        );
      }
      if (mounted) {
        ref.invalidate(
          serviceLinksByEstablishmentProvider(widget.establishmentId),
        );
        // Invalider le temps d'attente pour que le calcul se rafraîchisse.
        ref.invalidate(serviceWaitTimeProvider);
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
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }
}
