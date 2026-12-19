import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'establishments_providers.dart';

/// Vérifie si l'utilisateur courant est owner/manager/agent
/// d'un établissement donné.
/// Retourne null si l'utilisateur n'est pas membre.
final myMembershipProvider =
    FutureProvider.family<Map<String, dynamic>?, String>((
      ref,
      establishmentId,
    ) async {
      final repo = ref.watch(establishmentsRepositoryProvider);
      return repo.getMyMembership(establishmentId);
    });

/// Helpers synchrones à partir du résultat de myMembershipProvider.
class RoleHelpers {
  /// Owner ou manager : peut gérer services et guichets.
  static bool canManage(Map<String, dynamic>? membership) {
    if (membership == null) return false;
    final role = membership['role'] as String?;
    return role == 'owner' || role == 'manager';
  }

  /// Owner uniquement : peut gérer les membres (futur).
  static bool isOwner(Map<String, dynamic>? membership) {
    return membership?['role'] == 'owner';
  }

  /// Agent, manager ou owner : peut opérer sur le dashboard agent.
  static bool canOperate(Map<String, dynamic>? membership) {
    if (membership == null) return false;
    final role = membership['role'] as String?;
    return role == 'owner' || role == 'manager' || role == 'agent';
  }
}
