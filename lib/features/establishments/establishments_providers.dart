import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'establishments_repository.dart';

/// Provider singleton du repository.
final establishmentsRepositoryProvider = Provider<EstablishmentsRepository>((
  ref,
) {
  return EstablishmentsRepository();
});

/// Liste des établissements approuvés.
/// Le paramètre searchQuery permet de filtrer.
/// Utilise FutureProvider.family pour paramétrer par query.
final approvedEstablishmentsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, searchQuery) async {
      final repo = ref.watch(establishmentsRepositoryProvider);
      return repo.listApproved(searchQuery: searchQuery);
    });

/// Détail d'un établissement par id.
final establishmentByIdProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, id) async {
      final repo = ref.watch(establishmentsRepositoryProvider);
      return repo.getById(id);
    });

/// Liste des établissements en attente (admin).
final pendingEstablishmentsProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
      final repo = ref.watch(establishmentsRepositoryProvider);
      return repo.listPending();
    });

/// Liste des établissements où l'utilisateur est membre.
final myEstablishmentsProvider = FutureProvider<List<Map<String, dynamic>>>((
  ref,
) async {
  final repo = ref.watch(establishmentsRepositoryProvider);
  return repo.listMyEstablishments();
});
