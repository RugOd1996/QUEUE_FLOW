-- =====================================================
-- QUEUEFLOW
-- MIGRATION 006 : GESTION DES GUICHETS
-- =====================================================
--
-- Objectif :
-- Permettre aux owners et managers d'un établissement
-- approuvé de gérer les guichets et leurs associations
-- avec les services :
--   - create_counter()             : créer un guichet
--   - update_counter()             : modifier le nom
--   - set_counter_active()         : activer / désactiver
--   - link_counter_to_service()    : associer guichet <-> service
--   - unlink_counter_from_service(): dissocier
--
-- Toutes ces fonctions réutilisent le helper
-- assert_establishment_role() créé en migration 005
-- pour vérifier le rôle de l'appelant ET le statut
-- 'approved' de l'établissement.
--
-- Rappel du pattern de permissions :
--   REVOKE EXECUTE FROM PUBLIC;
--   REVOKE EXECUTE FROM anon;
--   GRANT EXECUTE TO authenticated;
-- =====================================================


-- =====================================================
-- SECTION 1 : FONCTION create_counter()
-- =====================================================
--
-- Crée un guichet dans un établissement.
--
-- Autorisations : owner ou manager de l'établissement,
-- et établissement 'approved'.
--
-- Validation :
--   - p_name non vide.
--
-- En cas de doublon de nom dans le même établissement,
-- la contrainte unique_counter_name_per_establishment
-- (migration 001) lève une erreur 23505.
--
-- Retourne la ligne complète du guichet créé.
-- =====================================================

CREATE OR REPLACE FUNCTION public.create_counter(
    p_establishment_id UUID,
    p_name TEXT
)
RETURNS public.counters
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_counter public.counters;
BEGIN
    -- 1. Vérifier rôle + statut approved.
    PERFORM public.assert_establishment_role(
        p_establishment_id,
        ARRAY['owner', 'manager']::public.membership_role[]
    );

    -- 2. Valider le paramètre.
    IF p_name IS NULL OR length(trim(p_name)) = 0 THEN
        RAISE EXCEPTION 'Counter name is required'
            USING ERRCODE = '22023';
    END IF;

    -- 3. Insérer le guichet.
    INSERT INTO public.counters (
        establishment_id,
        name
    ) VALUES (
        p_establishment_id,
        trim(p_name)
    )
    RETURNING * INTO v_counter;

    RETURN v_counter;
END;
$$;


-- =====================================================
-- SECTION 2 : FONCTION update_counter()
-- =====================================================
--
-- Met à jour le nom d'un guichet.
--
-- Autorisations : owner ou manager de l'établissement
-- du guichet, et établissement 'approved'.
--
-- Note : is_active n'est PAS modifiable via cette
-- fonction. Utiliser set_counter_active() à la place.
-- =====================================================

CREATE OR REPLACE FUNCTION public.update_counter(
    p_counter_id UUID,
    p_name TEXT
)
RETURNS public.counters
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_counter public.counters;
    v_establishment_id UUID;
BEGIN
    -- 1. Récupérer le guichet.
    SELECT * INTO v_counter
    FROM public.counters
    WHERE id = p_counter_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Counter not found'
            USING ERRCODE = 'P0002';
    END IF;

    v_establishment_id := v_counter.establishment_id;

    -- 2. Vérifier rôle + statut approved.
    PERFORM public.assert_establishment_role(
        v_establishment_id,
        ARRAY['owner', 'manager']::public.membership_role[]
    );

    -- 3. Valider le paramètre.
    IF p_name IS NULL OR length(trim(p_name)) = 0 THEN
        RAISE EXCEPTION 'Counter name cannot be empty'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Mettre à jour.
    UPDATE public.counters
    SET name = trim(p_name)
    WHERE id = p_counter_id
    RETURNING * INTO v_counter;

    RETURN v_counter;
END;
$$;


-- =====================================================
-- SECTION 3 : FONCTION set_counter_active()
-- =====================================================
--
-- Active ou désactive un guichet.
--
-- Autorisations : owner ou manager de l'établissement
-- du guichet, et établissement 'approved'.
--
-- Un guichet désactivé n'est plus compté comme
-- disponible dans le calcul du temps d'attente
-- (Phase 9) et ne peut pas appeler de ticket
-- (règle à implémenter dans call_next_ticket()
-- en Phase 7).
-- =====================================================

CREATE OR REPLACE FUNCTION public.set_counter_active(
    p_counter_id UUID,
    p_is_active BOOLEAN
)
RETURNS public.counters
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_counter public.counters;
    v_establishment_id UUID;
BEGIN
    -- 1. Récupérer le guichet.
    SELECT * INTO v_counter
    FROM public.counters
    WHERE id = p_counter_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Counter not found'
            USING ERRCODE = 'P0002';
    END IF;

    v_establishment_id := v_counter.establishment_id;

    -- 2. Vérifier rôle + statut approved.
    PERFORM public.assert_establishment_role(
        v_establishment_id,
        ARRAY['owner', 'manager']::public.membership_role[]
    );

    -- 3. Mettre à jour is_active.
    UPDATE public.counters
    SET is_active = p_is_active
    WHERE id = p_counter_id
    RETURNING * INTO v_counter;

    RETURN v_counter;
END;
$$;


-- =====================================================
-- SECTION 4 : FONCTION link_counter_to_service()
-- =====================================================
--
-- Associe un guichet à un service.
--
-- Autorisations : owner ou manager de l'établissement
-- auquel appartiennent le guichet ET le service,
-- et établissement 'approved'.
--
-- Vérifications :
--   1. Le guichet existe.
--   2. Le service existe.
--   3. Les deux appartiennent au même établissement.
--   4. L'appelant a un rôle autorisé dans cet
--      établissement et celui-ci est 'approved'.
--
-- En cas de doublon (association déjà existante),
-- la PRIMARY KEY (service_id, counter_id) de
-- service_counters lève une erreur 23505 que
-- Flutter peut interpréter.
--
-- Retourne la ligne service_counters créée.
-- =====================================================

CREATE OR REPLACE FUNCTION public.link_counter_to_service(
    p_counter_id UUID,
    p_service_id UUID
)
RETURNS public.service_counters
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_counter_establishment_id UUID;
    v_service_establishment_id UUID;
    v_link public.service_counters;
BEGIN
    -- 1. Récupérer le guichet et son établissement.
    SELECT establishment_id INTO v_counter_establishment_id
    FROM public.counters
    WHERE id = p_counter_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Counter not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 2. Récupérer le service et son établissement.
    SELECT establishment_id INTO v_service_establishment_id
    FROM public.services
    WHERE id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Vérifier que les deux sont dans le même établissement.
    IF v_counter_establishment_id <> v_service_establishment_id THEN
        RAISE EXCEPTION 'Counter and service must belong to the same establishment'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Vérifier rôle + statut approved.
    PERFORM public.assert_establishment_role(
        v_counter_establishment_id,
        ARRAY['owner', 'manager']::public.membership_role[]
    );

    -- 5. Insérer l'association.
    INSERT INTO public.service_counters (
        establishment_id,
        service_id,
        counter_id
    ) VALUES (
        v_counter_establishment_id,
        p_service_id,
        p_counter_id
    )
    RETURNING * INTO v_link;

    RETURN v_link;
END;
$$;


-- =====================================================
-- SECTION 5 : FONCTION unlink_counter_from_service()
-- =====================================================
--
-- Dissocie un guichet d'un service.
--
-- Autorisations : owner ou manager de l'établissement
-- auquel appartiennent le guichet ET le service,
-- et établissement 'approved'.
--
-- Comportement idempotent : si l'association n'existe
-- pas, l'appel réussit sans erreur (rien à supprimer
-- = déjà dissocié). Cela simplifie le code Flutter
-- (un double-clic sur "Dissocier" ne produit pas
-- d'erreur).
--
-- Retourne VOID.
-- =====================================================

CREATE OR REPLACE FUNCTION public.unlink_counter_from_service(
    p_counter_id UUID,
    p_service_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_counter_establishment_id UUID;
    v_service_establishment_id UUID;
BEGIN
    -- 1. Récupérer le guichet et son établissement.
    SELECT establishment_id INTO v_counter_establishment_id
    FROM public.counters
    WHERE id = p_counter_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Counter not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 2. Récupérer le service et son établissement.
    SELECT establishment_id INTO v_service_establishment_id
    FROM public.services
    WHERE id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Vérifier que les deux sont dans le même établissement.
    IF v_counter_establishment_id <> v_service_establishment_id THEN
        RAISE EXCEPTION 'Counter and service must belong to the same establishment'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Vérifier rôle + statut approved.
    PERFORM public.assert_establishment_role(
        v_counter_establishment_id,
        ARRAY['owner', 'manager']::public.membership_role[]
    );

    -- 5. Supprimer l'association (idempotent).
    DELETE FROM public.service_counters
    WHERE service_id = p_service_id
      AND counter_id = p_counter_id;
END;
$$;


-- =====================================================
-- SECTION 6 : PERMISSIONS
-- =====================================================
--
-- Toutes les fonctions de cette migration sont
-- publiques (appelables par authenticated) :
--   REVOKE EXECUTE FROM PUBLIC;
--   REVOKE EXECUTE FROM anon;
--   GRANT EXECUTE TO authenticated;
-- =====================================================

-- create_counter()
REVOKE EXECUTE ON FUNCTION public.create_counter(
    UUID, TEXT
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.create_counter(
    UUID, TEXT
) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_counter(
    UUID, TEXT
) TO authenticated;

-- update_counter()
REVOKE EXECUTE ON FUNCTION public.update_counter(
    UUID, TEXT
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.update_counter(
    UUID, TEXT
) FROM anon;
GRANT EXECUTE ON FUNCTION public.update_counter(
    UUID, TEXT
) TO authenticated;

-- set_counter_active()
REVOKE EXECUTE ON FUNCTION public.set_counter_active(
    UUID, BOOLEAN
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.set_counter_active(
    UUID, BOOLEAN
) FROM anon;
GRANT EXECUTE ON FUNCTION public.set_counter_active(
    UUID, BOOLEAN
) TO authenticated;

-- link_counter_to_service()
REVOKE EXECUTE ON FUNCTION public.link_counter_to_service(
    UUID, UUID
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.link_counter_to_service(
    UUID, UUID
) FROM anon;
GRANT EXECUTE ON FUNCTION public.link_counter_to_service(
    UUID, UUID
) TO authenticated;

-- unlink_counter_from_service()
REVOKE EXECUTE ON FUNCTION public.unlink_counter_from_service(
    UUID, UUID
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.unlink_counter_from_service(
    UUID, UUID
) FROM anon;
GRANT EXECUTE ON FUNCTION public.unlink_counter_from_service(
    UUID, UUID
) TO authenticated;