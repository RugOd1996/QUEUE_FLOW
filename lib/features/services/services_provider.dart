import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services_repository.dart';

final servicesRepositoryProvider = Provider<ServicesRepository>((ref) {
  return ServicesRepository();
});

/// Liste des services d'un établissement.
final servicesByEstablishmentProvider =
    FutureProvider.family<List<Map<String, dynamic>>, String>((
      ref,
      establishmentId,
    ) async {
      final repo = ref.watch(servicesRepositoryProvider);
      return repo.listByEstablishment(establishmentId);
    });

/// Temps d'attente pour un service.
/// Key : service_id.
final serviceWaitTimeProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, serviceId) async {
      final repo = ref.watch(servicesRepositoryProvider);
      return repo.getWaitTime(serviceId);
    });
