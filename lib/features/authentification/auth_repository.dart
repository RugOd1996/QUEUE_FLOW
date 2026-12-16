import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_client.dart';

/// Repository pour l'authentification
/// Toutes les méthodes d'authentification sont regroupées ici

class AuthRepository {
  /// Inscription d'un utilisateur avec email, mot de passe, nom complet et numéro de téléphone.
  /// Retourne l'utilisateur créé
  Future<User> signUp({
    required String email,
    required String password,
    required String fullname,
    String? phone,
  }) async {
    final response = await supabase.auth.signUp(
      email: email,
      password: password,
      data: {'full_name': fullname, 'phone': phone},
    );

    final user = response.user;

    if (user == null) {
      throw const AuthException("Signup returned no user");
    }
    return user;
  }

  ///Connexion
  Future<AuthResponse> signIn({
    required String email,
    required String password,
  }) async {
    return supabase.auth.signInWithPassword(email: email, password: password);
  }

  /// Deconnexion
  Future<void> signOut() async {
    await supabase.auth.signOut();
  }

  /// utilisateur actuel (null si non connecté)
  User? get currentUser => supabase.auth.currentUser;

  //Flux des changements d'authentification.
  Stream<AuthState> get authStateChanges => supabase.auth.onAuthStateChange;
}
