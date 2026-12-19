import '../../core/supabase_client.dart';

/// Repository pour les tickets.
class TicketsRepository {
  /// Client : prendre un ticket remote.
  Future<Map<String, dynamic>> takeTicket(String serviceId) async {
    final result = await supabase.rpc(
      'take_ticket',
      params: {'p_service_id': serviceId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Agent : créer un ticket walk_in.
  Future<Map<String, dynamic>> createWalkInTicket({
    required String serviceId,
    String? customerName,
    String? customerPhone,
  }) async {
    final result = await supabase.rpc(
      'create_walk_in_ticket',
      params: {
        'p_service_id': serviceId,
        'p_customer_name': customerName,
        'p_customer_phone': customerPhone,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Agent : appeler le prochain ticket depuis un guichet.
  Future<Map<String, dynamic>> callNextTicket({
    required String counterId,
    required String serviceId,
  }) async {
    final result = await supabase.rpc(
      'call_next_ticket',
      params: {'p_counter_id': counterId, 'p_service_id': serviceId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Agent : démarrer le traitement.
  Future<Map<String, dynamic>> startTicket(String ticketId) async {
    final result = await supabase.rpc(
      'start_ticket',
      params: {'p_ticket_id': ticketId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Agent : terminer le traitement.
  Future<Map<String, dynamic>> completeTicket(String ticketId) async {
    final result = await supabase.rpc(
      'complete_ticket',
      params: {'p_ticket_id': ticketId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Client ou agent : annuler un ticket.
  Future<Map<String, dynamic>> cancelTicket(String ticketId) async {
    final result = await supabase.rpc(
      'cancel_ticket',
      params: {'p_ticket_id': ticketId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Agent : marquer un ticket absent.
  Future<Map<String, dynamic>> markNoShow(String ticketId) async {
    final result = await supabase.rpc(
      'mark_no_show',
      params: {'p_ticket_id': ticketId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Position + temps d'attente d'un ticket.
  Future<Map<String, dynamic>> getTicketPosition(String ticketId) async {
    final result = await supabase.rpc(
      'get_ticket_position',
      params: {'p_ticket_id': ticketId},
    );
    return Map<String, dynamic>.from(result as Map);
  }

  /// Liste les tickets de l'utilisateur courant (RLS filtre).
  Future<List<Map<String, dynamic>>> listMyTickets() async {
    final userId = supabase.auth.currentUser?.id;
    if (userId == null) return [];
    final result = await supabase
        .from('tickets')
        .select()
        .eq('user_id', userId)
        .order('created_at', ascending: false);
    return List<Map<String, dynamic>>.from(result);
  }

  /// Liste les tickets d'un établissement (agents).
  /// Filtre optionnel par statut.
  Future<List<Map<String, dynamic>>> listEstablishmentTickets({
    required String establishmentId,
    List<String>? statuses,
  }) async {
    var query = supabase
        .from('tickets')
        .select()
        .eq('establishment_id', establishmentId);

    if (statuses != null && statuses.isNotEmpty) {
      query = query.inFilter('status', statuses);
    }

    final result = await query.order('ticket_number', ascending: true);
    return List<Map<String, dynamic>>.from(result);
  }
}
