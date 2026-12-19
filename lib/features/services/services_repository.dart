import '../../core/supabase_client.dart';

/// Repository pour les services d'un établissement.
class ServicesRepository {
  /// Liste les services d'un établissement.
  /// RLS filtre selon le rôle :
  ///   - public : services actifs d'établissements approved
  ///   - membre : tous les services de son établissement
  ///   - admin : tous
  Future<List<Map<String, dynamic>>> listByEstablishment(
    String establishmentId,
  ) async {
    final result = await supabase
        .from('services')
        .select()
        .eq('establishment_id', establishmentId)
        .order('name', ascending: true);
    return List<Map<String, dynamic>>.from(result);
  }

  /// Récupère un service par id.
  Future<Map<String, dynamic>> getById(String id) async {
    final result = await supabase
        .from('services')
        .select()
        .eq('id', id)
        .single();
    return result;
  }

  /// Crée un service (owner/manager).
  Future<Map<String, dynamic>> create({
    required String establishmentId,
    required String name,
    String? description,
    required int averageServiceDurationMinutes,
  }) async {
    final result = await supabase.rpc(
      'create_service',
      params: {
        'p_establishment_id': establishmentId,
        'p_name': name,
        'p_description': description,
        'p_average_service_duration_minutes': averageServiceDurationMinutes,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Met à jour un service (owner/manager).
  /// Pattern patch : NULL = pas modifié.
  Future<Map<String, dynamic>> update({
    required String serviceId,
    String? name,
    String? description,
    int? averageServiceDurationMinutes,
  }) async {
    final result = await supabase.rpc(
      'update_service',
      params: {
        'p_service_id': serviceId,
        'p_name': name,
        'p_description': description,
        'p_average_service_duration_minutes': averageServiceDurationMinutes,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Active ou désactive un service.
  Future<Map<String, dynamic>> setActive({
    required String serviceId,
    required bool isActive,
  }) async {
    final result = await supabase.rpc(
      'set_service_active',
      params: {'p_service_id': serviceId, 'p_is_active': isActive},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Calcule le temps d'attente pour un service.
  /// Accessible à anon + authenticated (page publique).
  /// Retourne un JSONB avec :
  ///   waiting_count, active_counters, estimated_wait_minutes, queue_status
  Future<Map<String, dynamic>> getWaitTime(String serviceId) async {
    final result = await supabase.rpc(
      'get_service_wait_time',
      params: {'p_service_id': serviceId},
    );
    return Map<String, dynamic>.from(result as Map);
  }
}
