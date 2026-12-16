-- =====================================================
-- QUEUEFLOW
-- MIGRATION 014 : RLS — profiles + platform_admins
-- =====================================================
--
-- Objectif :
-- 1. Fournir le helper is_platform_admin() pour
--    les politiques RLS qui doivent vérifier
--    ce rôle sans créer de récursion.
-- 2. Écrire les politiques RLS pour profiles
--    et platform_admins.
--
-- Rappel :
-- RLS est une couche de défense supplémentaire.
-- Les opérations sensibles passent par les
-- fonctions RPC SECURITY DEFINER (qui contournent
-- RLS). RLS protège les lectures et écritures
-- directes via l'API REST.
--
-- État actuel des politiques :
--   profiles        : SELECT (own/admin), UPDATE (own)
--   platform_admins : SELECT (admin only)
--   autres tables   : aucune politique (accès refusé)
-- =====================================================


-- =====================================================
-- SECTION 1 : HELPER is_platform_admin()
-- =====================================================
--
-- Retourne TRUE si auth.uid() est dans
-- platform_admins, FALSE sinon.
--
-- SECURITY DEFINER : contourne RLS sur
-- platform_admins (sinon récursion infinie
-- quand une politique sur platform_admins
-- appellerait cette fonction).
--
-- STABLE : le résultat ne change pas dans
-- la même transaction (optimisation).
--
-- Pas de REVOKE FROM PUBLIC ici : la fonction
-- est appelée depuis des politiques RLS, qui
-- s'exécutent dans le contexte de l'appelant.
-- On restreint à authenticated pour la propreté.
-- =====================================================

CREATE OR REPLACE FUNCTION public.is_platform_admin()
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.platform_admins
        WHERE user_id = auth.uid()
    );
$$;

REVOKE EXECUTE ON FUNCTION public.is_platform_admin() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.is_platform_admin() FROM anon;
GRANT EXECUTE ON FUNCTION public.is_platform_admin() TO authenticated;


-- =====================================================
-- SECTION 2 : POLITIQUES SUR profiles
-- =====================================================
--
-- Règles :
--   - SELECT : son propre profil, ou admin plateforme.
--   - UPDATE : son propre profil uniquement.
--   - INSERT : interdit via API (le trigger
--     handle_new_user() est SECURITY DEFINER et
--     contourne RLS).
--   - DELETE : interdit via API (la suppression
--     passe par auth.users, qui cascade).
--
-- WITH CHECK sur UPDATE : empêche un utilisateur
-- de changer son id pour usurper l'identité.
-- =====================================================

CREATE POLICY "profiles_select_own_or_admin"
    ON public.profiles
    FOR SELECT
    TO authenticated
    USING (
        id = auth.uid()
        OR public.is_platform_admin()
    );

CREATE POLICY "profiles_update_own"
    ON public.profiles
    FOR UPDATE
    TO authenticated
    USING (id = auth.uid())
    WITH CHECK (id = auth.uid());


-- =====================================================
-- SECTION 3 : POLITIQUES SUR platform_admins
-- =====================================================
--
-- Règles :
--   - SELECT : admin plateforme uniquement.
--   - INSERT/UPDATE/DELETE : interdits via API
--     (bootstrap_first_admin() est SECURITY DEFINER,
--     et la gestion des admins se fait en SQL
--     direct pour le MVP).
--
-- La politique SELECT appelle is_platform_admin(),
-- qui est SECURITY DEFINER et contourne RLS.
-- Pas de récursion infinie.
-- =====================================================

CREATE POLICY "platform_admins_select_admin_only"
    ON public.platform_admins
    FOR SELECT
    TO authenticated
    USING (public.is_platform_admin());