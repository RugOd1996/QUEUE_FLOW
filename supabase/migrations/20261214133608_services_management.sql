-- =====================================================
-- QUEUEFLOW
-- MIGRATION 005 : GESTION DES SERVICES
-- =====================================================
--
-- Objectif :
-- Permettre aux owners et managers d'un établissement
-- approuvé de gérer le catalogue de services :
--   - create_service()      : ajouter un service
--   - update_service()      : modifier les métadonnées
--   - set_service_active()  : activer / désactiver
--
-- Contient également un helper interne :
--   - assert_establishment_role()
--     Vérifie que l'appelant a un rôle autorisé
--     dans un établissement ET que cet établissement
--     est bien approuvé.
--
-- Pattern de sécurité introduit ici (réutilisé
-- dans toutes les migrations suivantes) :
--   - SECURITY DEFINER + vérification explicite
--     de auth.uid() et du rôle via memberships.
--   - REVOKE EXECUTE FROM PUBLIC ET FROM anon
--     (Supabase accorde par défaut EXECUTE à anon
--     sur les fonctions du schéma public).
--   - GRANT EXECUTE TO authenticated uniquement
--     pour les fonctions publiques.
--   - Le helper assert_establishment_role() n'est
--     exécutable par AUCUN rôle client : il n'est
--     appelé que depuis l'intérieur d'autres
--     fonctions SECURITY DEFINER.
-- =====================================================


-- =====================================================
-- SECTION 1 : HELPER assert_establishment_role()
-- =====================================================
--
-- Vérifie DEUX choses en une seule requête :
--   1. L'appelant (auth.uid()) a un membership
--      avec un rôle dans p_allowed_roles pour
--      l'établissement p_establishment_id.
--   2. Cet établissement est en statut 'approved'.
--
-- Si l'une des deux conditions échoue, lève une
-- exception 42501 (insufficient_privilege).
--
-- Pourquoi vérifier 'approved' ici ?
-- Un établissement pending ou rejected ne doit
-- pas pouvoir créer de services, guichets, etc.
-- Centraliser cette règle dans le helper évite
-- de la dupliquer dans chaque fonction métier.
--
-- Ce helper n'est PAS destiné à être appelé
-- directement par un client (Flutter). Il est
-- uniquement utilisé à l'intérieur des autres
-- fonctions SECURITY DEFINER. C'est pourquoi
-- aucun GRANT n'est accordé (voir Section 5).
-- =====================================================

CREATE OR REPLACE FUNCTION public.assert_establishment_role(
    p_establishment_id UUID,
    p_allowed_roles public.membership_role[]
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
BEGIN
    -- 1. Vérifier l'authentification.
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Vérifier l'existence de l'établissement.
    --    On le fait avant la vérification de rôle
    --    pour renvoyer un message clair quand
    --    l'établissement n'existe pas (plutôt
    --    qu'un "insufficient permissions" trompeur).
    IF NOT EXISTS (
        SELECT 1 FROM public.establishments
        WHERE id = p_establishment_id
    ) THEN
        RAISE EXCEPTION 'Establishment not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Vérifier rôle + statut approved en une requête.
    IF NOT EXISTS (
        SELECT 1
        FROM public.memberships m
        JOIN public.establishments e
          ON e.id = m.establishment_id
        WHERE m.user_id = v_user_id
          AND m.establishment_id = p_establishment_id
          AND m.role = ANY(p_allowed_roles)
          AND e.status = 'approved'
    ) THEN
        RAISE EXCEPTION 'Insufficient permissions or establishment not approved'
            USING ERRCODE = '42501';
    END IF;
END;
$$;


-- =====================================================
-- SECTION 2 : FONCTION create_service()
-- =====================================================
--
-- Crée un service dans un établissement.
--
-- Autorisations : owner ou manager de l'établissement,
-- et établissement en statut 'approved'.
--
-- Validation :
--   - p_name non vide.
--   - p_average_service_duration_minutes > 0.
--
-- En cas de doublon de nom dans le même établissement,
-- la contrainte unique_service_name_per_establishment
-- (migration 001) lève une erreur 23505 que Flutter
-- peut interpréter directement.
--
-- Retourne la ligne complète du service créé.
-- =====================================================

CREATE OR REPLACE FUNCTION public.create_service(
    p_establishment_id UUID,
    p_name TEXT,
    p_description TEXT DEFAULT NULL,
    p_average_service_duration_minutes INTEGER DEFAULT NULL
)
RETURNS public.services
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_service public.services;
BEGIN
    -- 1. Vérifier rôle + statut approved.
    PERFORM public.assert_establishment_role(
        p_establishment_id,
        ARRAY['owner', 'manager']::public.membership_role[]
    );

    -- 2. Valider les paramètres.
    IF p_name IS NULL OR length(trim(p_name)) = 0 THEN
        RAISE EXCEPTION 'Service name is required'
            USING ERRCODE = '22023';
    END IF;

    IF p_average_service_duration_minutes IS NULL
       OR p_average_service_duration_minutes <= 0 THEN
        RAISE EXCEPTION 'Average service duration must be > 0'
            USING ERRCODE = '22023';
    END IF;

    -- 3. Insérer le service.
    INSERT INTO public.services (
        establishment_id,
        name,
        description,
        average_service_duration_minutes
    ) VALUES (
        p_establishment_id,
        trim(p_name),
        p_description,
        p_average_service_duration_minutes
    )
    RETURNING * INTO v_service;

    RETURN v_service;
END;
$$;


-- =====================================================
-- SECTION 3 : FONCTION update_service()
-- =====================================================
--
-- Met à jour les métadonnées d'un service.
-- Pattern "patch" : seuls les paramètres non-NULL
-- sont appliqués. Passer NULL pour un champ
-- signifie "ne pas modifier ce champ".
--
-- Autorisations : owner ou manager de l'établissement
-- du service, et établissement 'approved'.
--
-- Note : is_active n'est PAS modifiable via cette
-- fonction. Utiliser set_service_active() à la place.
-- =====================================================

CREATE OR REPLACE FUNCTION public.update_service(
    p_service_id UUID,
    p_name TEXT DEFAULT NULL,
    p_description TEXT DEFAULT NULL,
    p_average_service_duration_minutes INTEGER DEFAULT NULL
)
RETURNS public.services
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_service public.services;
    v_establishment_id UUID;
BEGIN
    -- 1. Récupérer le service pour connaître son établissement.
    SELECT * INTO v_service
    FROM public.services
    WHERE id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found'
            USING ERRCODE = 'P0002';
    END IF;

    v_establishment_id := v_service.establishment_id;

    -- 2. Vérifier rôle + statut approved.
    PERFORM public.assert_establishment_role(
        v_establishment_id,
        ARRAY['owner', 'manager']::public.membership_role[]
    );

    -- 3. Valider les paramètres fournis.
    IF p_name IS NOT NULL AND length(trim(p_name)) = 0 THEN
        RAISE EXCEPTION 'Service name cannot be empty'
            USING ERRCODE = '22023';
    END IF;

    IF p_average_service_duration_minutes IS NOT NULL
       AND p_average_service_duration_minutes <= 0 THEN
        RAISE EXCEPTION 'Average service duration must be > 0'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Appliquer le patch : COALESCE garde la valeur
    --    existante si le paramètre est NULL.
    UPDATE public.services
    SET name = COALESCE(trim(p_name), name),
        description = COALESCE(p_description, description),
        average_service_duration_minutes = COALESCE(
            p_average_service_duration_minutes,
            average_service_duration_minutes
        )
    WHERE id = p_service_id
    RETURNING * INTO v_service;

    RETURN v_service;
END;
$$;


-- =====================================================
-- SECTION 4 : FONCTION set_service_active()
-- =====================================================
--
-- Active ou désactive un service.
--
-- Autorisations : owner ou manager de l'établissement
-- du service, et établissement 'approved'.
--
-- Un service désactivé n'apparaît pas dans les
-- pages publiques (filtrage côté requête / RLS
-- Phase 8) et ne peut pas recevoir de nouveaux
-- tickets (règle à implémenter dans take_ticket()
-- en Phase 7).
-- =====================================================

CREATE OR REPLACE FUNCTION public.set_service_active(
    p_service_id UUID,
    p_is_active BOOLEAN
)
RETURNS public.services
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_service public.services;
    v_establishment_id UUID;
BEGIN
    -- 1. Récupérer le service.
    SELECT * INTO v_service
    FROM public.services
    WHERE id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found'
            USING ERRCODE = 'P0002';
    END IF;

    v_establishment_id := v_service.establishment_id;

    -- 2. Vérifier rôle + statut approved.
    PERFORM public.assert_establishment_role(
        v_establishment_id,
        ARRAY['owner', 'manager']::public.membership_role[]
    );

    -- 3. Mettre à jour is_active.
    UPDATE public.services
    SET is_active = p_is_active
    WHERE id = p_service_id
    RETURNING * INTO v_service;

    RETURN v_service;
END;
$$;


-- =====================================================
-- SECTION 5 : PERMISSIONS
-- =====================================================
--
-- Règle générale :
--   - REVOKE EXECUTE FROM PUBLIC (retire le défaut PG).
--   - REVOKE EXECUTE FROM anon   (retire le grant Supabase).
--   - GRANT EXECUTE TO authenticated (pour les fonctions publiques).
--
-- Cas particulier du helper assert_establishment_role() :
--   - Aucun GRANT : il ne doit être appelable que
--     depuis l'intérieur d'autres fonctions
--     SECURITY DEFINER (qui s'exécutent comme postgres).
-- =====================================================

-- Helper : aucun accès client.
REVOKE EXECUTE ON FUNCTION public.assert_establishment_role(
    UUID, public.membership_role[]
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.assert_establishment_role(
    UUID, public.membership_role[]
) FROM anon;
REVOKE EXECUTE ON FUNCTION public.assert_establishment_role(
    UUID, public.membership_role[]
) FROM authenticated;

-- create_service() : accessible aux authenticated uniquement.
REVOKE EXECUTE ON FUNCTION public.create_service(
    UUID, TEXT, TEXT, INTEGER
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.create_service(
    UUID, TEXT, TEXT, INTEGER
) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_service(
    UUID, TEXT, TEXT, INTEGER
) TO authenticated;

-- update_service() : accessible aux authenticated uniquement.
REVOKE EXECUTE ON FUNCTION public.update_service(
    UUID, TEXT, TEXT, INTEGER
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.update_service(
    UUID, TEXT, TEXT, INTEGER
) FROM anon;
GRANT EXECUTE ON FUNCTION public.update_service(
    UUID, TEXT, TEXT, INTEGER
) TO authenticated;

-- set_service_active() : accessible aux authenticated uniquement.
REVOKE EXECUTE ON FUNCTION public.set_service_active(
    UUID, BOOLEAN
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.set_service_active(
    UUID, BOOLEAN
) FROM anon;
GRANT EXECUTE ON FUNCTION public.set_service_active(
    UUID, BOOLEAN
) TO authenticated;