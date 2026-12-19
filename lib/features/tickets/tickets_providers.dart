import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tickets_repository.dart';

final ticketsRepositoryProvider = Provider<TicketsRepository>((ref) {
  return TicketsRepository();
});

/// Tickets de l'utilisateur courant.
final myTicketsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final repo = ref.watch(ticketsRepositoryProvider);
  return repo.listMyTickets();
});

/// Tickets d'un établissement (agents).
/// Family par establishmentId.
final establishmentTicketsProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String>((
      ref,
      establishmentId,
    ) async {
      final repo = ref.watch(ticketsRepositoryProvider);
      return repo.listEstablishmentTickets(establishmentId: establishmentId);
    });

/// Position d'un ticket (pour le suivi).
/// Family par ticketId.
final ticketPositionProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, ticketId) async {
      final repo = ref.watch(ticketsRepositoryProvider);
      return repo.getTicketPosition(ticketId);
    });
