-- =====================================================
-- QUEUEFLOW
-- MIGRATION 002 : SYNCHRONISATION AUTH.USERS -> PROFILES
-- =====================================================
--
-- Objectif :
-- À chaque création d'un utilisateur dans auth.users
-- (table gérée par Supabase Auth), créer automatiquement
-- une ligne correspondante dans public.profiles.
--
-- Sans cette synchronisation, un utilisateur authentifié
-- ne peut pas interagir avec les tables métier :
--   - memberships.user_id -> profiles.id
--   - tickets.user_id     -> profiles.id
--   - tickets.created_by  -> profiles.id
--   - platform_admins.user_id -> profiles.id
--
-- Choix architectural :
-- Trigger PostgreSQL AFTER INSERT sur auth.users.
-- Voir le master prompt, Phase 3.
-- =====================================================


-- =====================================================
-- SECTION 1 : FONCTION handle_new_user()
-- =====================================================
--
-- Cette fonction est appelée automatiquement par
-- le trigger lors de chaque inscription.
--
-- SECURITY DEFINER est OBLIGATOIRE :
--   - L'utilisateur qui s'inscrit n'a pas encore
--     de droits sur public.profiles (RLS active,
--     aucune politique pour l'instant).
--   - La fonction s'exécute avec les droits de son
--     créateur (le rôle postgres), qui contourne RLS.
--
-- SET search_path = '' est une bonne pratique de
-- sécurité : empêche un attaquant de créer un schéma
-- malveillant qui détournerait les noms de tables.
--
-- La fonction ne fait QUE créer le profil.
-- Pas de logique métier, pas d'attribution de rôle,
-- pas de création de membership.
-- =====================================================

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
    INSERT INTO public.profiles (id, full_name, phone)
    VALUES (
        NEW.id,
        NEW.raw_user_meta_data ->> 'full_name',
        NEW.raw_user_meta_data ->> 'phone'
    );
    RETURN NEW;
END;
$$;


-- =====================================================
-- SECTION 2 : TRIGGER on_auth_user_created
-- =====================================================
--
-- Déclenché après chaque INSERT dans auth.users.
-- Si l'insertion dans public.profiles échoue,
-- toute l'inscription est annulée (transaction
-- atomique). C'est le comportement voulu :
-- pas d'utilisateur Auth sans profil applicatif.
-- =====================================================

CREATE TRIGGER on_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW
EXECUTE FUNCTION public.handle_new_user();


-- =====================================================
-- SECTION 3 : PERMISSIONS
-- =====================================================
--
-- Par défaut, PostgreSQL accorde EXECUTE sur une
-- fonction à PUBLIC. On le révoque pour éviter
-- qu'un utilisateur appelle handle_new_user()
-- directement via RPC (ce qui n'a aucun sens :
-- la fonction est conçue pour être appelée par
-- un trigger, pas par un client).
--
-- Le trigger, lui, fonctionne quand même :
-- l'exécution du trigger n'est pas soumise à
-- ces permissions.
-- =====================================================

REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM anon;
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM authenticated;