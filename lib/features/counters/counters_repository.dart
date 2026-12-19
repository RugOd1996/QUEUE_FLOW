import '../../core/supabase_client.dart';

/// Repository pour les guichets.
class CountersRepository {
  /// Liste les guichets d'un établissement.
  /// RLS : membre ou admin uniquement.
  Future<List<Map<String, dynamic>>> listByEstablishment(
    String establishmentId,
  ) async {
    final result = await supabase
        .from('counters')
        .select()
        .eq('establishment_id', establishmentId)
        .order('name', ascending: true);
    return List<Map<String, dynamic>>.from(result);
  }

  /// Liste les associations service <-> guichet pour un établissement.
  /// Retourne une liste de { service_id, counter_id, is_active }.
  Future<List<Map<String, dynamic>>> listServiceLinks(
    String establishmentId,
  ) async {
    final result = await supabase
        .from('service_counters')
        .select('service_id, counter_id, is_active')
        .eq('establishment_id', establishmentId);
    return List<Map<String, dynamic>>.from(result);
  }

  /// Crée un guichet.
  Future<Map<String, dynamic>> create({
    required String establishmentId,
    required String name,
  }) async {
    final result = await supabase.rpc(
      'create_counter',
      params: {'p_establishment_id': establishmentId, 'p_name': name},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Modifie le nom d'un guichet.
  Future<Map<String, dynamic>> update({
    required String counterId,
    required String name,
  }) async {
    final result = await supabase.rpc(
      'update_counter',
      params: {'p_counter_id': counterId, 'p_name': name},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Active ou désactive un guichet.
  Future<Map<String, dynamic>> setActive({
    required String counterId,
    required bool isActive,
  }) async {
    final result = await supabase.rpc(
      'set_counter_active',
      params: {'p_counter_id': counterId, 'p_is_active': isActive},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Associe un guichet à un service.
  Future<Map<String, dynamic>> linkToService({
    required String counterId,
    required String serviceId,
  }) async {
    final result = await supabase.rpc(
      'link_counter_to_service',
      params: {'p_counter_id': counterId, 'p_service_id': serviceId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Dissocie un guichet d'un service.
  Future<void> unlinkFromService({
    required String counterId,
    required String serviceId,
  }) async {
    await supabase.rpc(
      'unlink_counter_from_service',
      params: {'p_counter_id': counterId, 'p_service_id': serviceId},
    );
  }
}
