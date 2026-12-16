import 'package:supabase_flutter/supabase_flutter.dart';

/// Transforme une erreur Supabase/PostgreSQL en message
/// utilisateur lisible en français.
String mapErrorToMessage(Object error) {
  if (error is PostgrestException) {
    // Le code PostgreSQL est dans error.code
    switch (error.code) {
      case '23505':
        // unique_violation
        if (error.message.contains('unique_service_name_per_establishment')) {
          return 'Un service avec ce nom existe déjà dans cet établissement.';
        }
        if (error.message.contains('unique_counter_name_per_establishment')) {
          return 'Un guichet avec ce nom existe déjà dans cet établissement.';
        }
        if (error.message.contains('unique_active_user_ticket')) {
          return 'Vous avez déjà un ticket actif dans cette file.';
        }
        return 'Cette valeur existe déjà.';
      case '42501':
        return "Vous n'avez pas les permissions pour cette action.";
      case '22023':
        return 'Données invalides : ${error.message}';
      case 'P0002':
        return 'Élément introuvable.';
      case '28000':
        return 'Vous devez être connecté pour effectuer cette action.';
      default:
        return 'Erreur : ${error.message}';
    }
  }
  if (error is AuthException) {
    return error.message;
  }
  return error.toString();
}
