import '../../core/supabase_client.dart';

///Repository pour les etablissements.
///Toutes les operations passent par ici.

class EstablishmentsRepository {
  ///Liste les etablissements aprouvés(visible publiquement)
  ///RLS filtre deja (status='approved' and is_active = true )
  ///mais on ajoute le filtre explicite pour la clarté
  Future<List<Map<String, dynamic>>> listApproved({String? searchQuery}) async {
    var query = supabase
        .from('establishments')
        .select()
        .eq('status', 'approved')
        .eq('is_active', true);

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      query = query.ilike("name", "%${searchQuery.trim()}%");
    }

    final result = await query.order("name", ascending: true);
    return List<Map<String, dynamic>>.from(result);
  }

  ///recupere un etablissement par id.
  Future<Map<String, dynamic>> getById(String id) async {
    final result = await supabase
        .from("establishments")
        .select()
        .eq("id", id)
        .single();
    return result;
  }

  /// Crée un établissement (owner).
  /// Retourne la ligne complète de l'établissement créé.
  Future<Map<String, dynamic>> create({
    required String name,
    String? description,
    String? category,
    required String address,
    String? timezone,
    int? noShowGracePeriodMinutes,
  }) async {
    final result = await supabase.rpc(
      'create_establishment',
      params: {
        'p_name': name,
        'p_description': description,
        'p_category': category,
        'p_address': address,
        'p_timezone': timezone ?? 'UTC',
        'p_no_show_grace_period_minutes': noShowGracePeriodMinutes ?? 15,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Liste les établissements en attente (admin uniquement).
  /// RLS is_platform_admin() permet cette lecture.
  Future<List<Map<String, dynamic>>> listPending() async {
    final result = await supabase
        .from('establishments')
        .select()
        .eq('status', 'pending')
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(result);
  }

  /// Approuve ou rejette un établissement (admin).
  Future<Map<String, dynamic>> review({
    required String establishmentId,
    required String newStatus, // 'approved' | 'rejected'
    String? rejectionReason,
  }) async {
    final result = await supabase.rpc(
      'review_establishment',
      params: {
        'p_establishment_id': establishmentId,
        'p_new_status': newStatus,
        'p_rejection_reason': rejectionReason,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Liste les établissements où l'utilisateur est membre
  /// (owner/manager/agent).
  /// RLS filtre déjà : un membre voit les memberships de son
  /// établissement, mais on passe par une jointure explicite pour
  /// récupérer les établissements.
  Future<List<Map<String, dynamic>>> listMyEstablishments() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return [];

    // Récupérer les memberships de l'utilisateur.
    final memberships = await supabase
        .from('memberships')
        .select('establishment_id, role')
        .eq('user_id', userId);

    if (memberships.isEmpty) return [];

    final ids = memberships
        .map((m) => m['establishment_id'] as String)
        .toList();

    // Récupérer les établissements correspondants.
    final establishments = await supabase
        .from('establishments')
        .select()
        .inFilter('id', ids)
        .order('name', ascending: true);

    // Ajouter le rôle à chaque établissement.
    final roleByEstId = {
      for (final m in memberships)
        m['establishment_id'] as String: m['role'] as String,
    };

    return establishments.map((e) {
      final map = Map<String, dynamic>.from(e);
      map['my_role'] = roleByEstId[e['id'] as String];
      return map;
    }).toList();
  }

  /// Retourne le membership de l'utilisateur courant dans un
  /// établissement, ou null s'il n'est pas membre.
  Future<Map<String, dynamic>?> getMyMembership(String establishmentId) async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return null;

    final result = await supabase
        .from('memberships')
        .select('user_id, establishment_id, role')
        .eq('user_id', userId)
        .eq('establishment_id', establishmentId)
        .maybeSingle();

    return result;
  }
}
