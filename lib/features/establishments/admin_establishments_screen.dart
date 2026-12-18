import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error_mapper.dart';
import 'establishments_providers.dart';

class AdminEstablishmentsScreen extends ConsumerWidget {
  const AdminEstablishmentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendingAsync = ref.watch(pendingEstablishmentsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Établissements en attente')),
      body: pendingAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(mapErrorToMessage(err), textAlign: TextAlign.center),
          ),
        ),
        data: (pending) {
          if (pending.isEmpty) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.check_circle_outline,
                    size: 64,
                    color: Colors.green,
                  ),
                  SizedBox(height: 16),
                  Text('Aucun établissement en attente'),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(pendingEstablishmentsProvider);
            },
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: pending.length,
              itemBuilder: (context, index) {
                final e = pending[index];
                return _PendingCard(establishment: e);
              },
            ),
          );
        },
      ),
    );
  }
}

class _PendingCard extends ConsumerStatefulWidget {
  final Map<String, dynamic> establishment;

  const _PendingCard({required this.establishment});

  @override
  ConsumerState<_PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends ConsumerState<_PendingCard> {
  bool _loading = false;

  Future<void> _approve() async {
    await _review('approved', null);
  }

  Future<void> _reject() async {
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) {
        final ctrl = TextEditingController();
        return AlertDialog(
          title: const Text('Motif du rejet'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              hintText: 'Expliquez pourquoi...',
              border: OutlineInputBorder(),
            ),
            maxLines: 3,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Annuler'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('Rejeter'),
            ),
          ],
        );
      },
    );
    if (reason == null || reason.isEmpty) return;
    await _review('rejected', reason);
  }

  Future<void> _review(String status, String? reason) async {
    setState(() => _loading = true);
    try {
      final repo = ref.read(establishmentsRepositoryProvider);
      await repo.review(
        establishmentId: widget.establishment['id'] as String,
        newStatus: status,
        rejectionReason: reason,
      );
      if (mounted) {
        ref.invalidate(pendingEstablishmentsProvider);
        ref.invalidate(approvedEstablishmentsProvider);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(mapErrorToMessage(e))));
        setState(() => _loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.establishment;
    final name = e['name'] as String? ?? 'Sans nom';
    final description = e['description'] as String?;
    final category = e['category'] as String?;
    final address = e['address'] as String;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            if (category != null && category.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                category,
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
            if (address.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                address,
                style: TextStyle(fontSize: 13, color: Colors.grey[600]),
              ),
            ],
            if (description != null && description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(description, style: TextStyle(color: Colors.grey[700])),
            ],
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loading ? null : _reject,
                    icon: const Icon(Icons.close),
                    label: const Text('Rejeter'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.red,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _loading ? null : _approve,
                    icon: const Icon(Icons.check),
                    label: const Text('Approuver'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
