import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_repository.dart';

/// Fournisseur pour l'authentification
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository();
});

///stream de l'état d'authentification
///Emet un flux d'événements chaque fois que l'état d'authentification change (connexion, déconnexion, etc.)
final authStateChangesProvider = StreamProvider<AuthState>((ref) {
  final authRepository = ref.watch(authRepositoryProvider);
  return authRepository.authStateChanges;
});

/// Fournisseur pour l'utilisateur actuel
/// Renvoie l'utilisateur actuellement connecté, ou null si aucun utilisateur n'est connecté ou en cours de connexion.
final currentUserProvider = Provider<User?>((ref) {
  final authState = ref.watch(authStateChangesProvider);

  return authState.when(
    data: (state) => state.session?.user,
    loading: () {
      return ref.read(authRepositoryProvider).currentUser;
    },
    error: (_, _) => null,
  );
});
