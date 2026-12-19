import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'counters_repository.dart';

final countersRepositoryProvider = Provider<CountersRepository>((ref) {
  return CountersRepository();
});

/// Liste des guichets d'un établissement.
final countersByEstablishmentProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String>((
      ref,
      establishmentId,
    ) async {
      final repo = ref.watch(countersRepositoryProvider);
      return repo.listByEstablishment(establishmentId);
    });

/// Liste des associations service <-> guichet pour un établissement.
final serviceLinksByEstablishmentProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String>((
      ref,
      establishmentId,
    ) async {
      final repo = ref.watch(countersRepositoryProvider);
      return repo.listServiceLinks(establishmentId);
    });
