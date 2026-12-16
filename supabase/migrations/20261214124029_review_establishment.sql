-- =====================================================
-- QUEUEFLOW
-- MIGRATION 004 : APPROBATION ADMINISTRATIVE
-- =====================================================
--
-- Objectif :
-- 1. Enrichir public.establishments avec des colonnes
--    de traçabilité (qui a revu, quand, pourquoi).
-- 2. Fournir bootstrap_first_admin() pour créer le
--    tout premier administrateur global de la plateforme.
-- 3. Fournir review_establishment() pour approuver
--    ou rejeter un établissement en statut pending.
--
-- Règles métier garanties :
--   - Seul un platform_admin peut appeler
--     review_establishment().
--   - Un établissement ne peut être revu qu'une
--     seule fois (pending -> approved ou rejected,
--     définitif).
--   - Un admin ne peut pas revoir un établissement
--     dont il est membre (interdiction d'auto-approbation).
--   - bootstrap_first_admin() ne fonctionne que si
--     platform_admins est vide.
--   - Le statut à la création reste TOUJOURS 'pending'
--     (garanti par create_establishment()).
-- =====================================================


-- =====================================================
-- SECTION 1 : COLONNES DE TRAÇABILITÉ
-- =====================================================
--
-- reviewed_by  : UUID du platform_admin qui a revu.
-- reviewed_at  : date/heure de la revue.
-- rejection_reason : motif si rejeté (optionnel).
--
-- Ces colonnes sont NULL tant que l'établissement
-- est en statut 'pending'.
--
-- ON DELETE SET NULL sur reviewed_by : si un admin
-- est supprimé de la plateforme, on conserve la
-- trace de la revue (reviewed_at reste rempli),
-- mais on perd l'identité du relecteur. C'est un
-- compromis acceptable : l'important est de savoir
-- QU'une revue a eu lieu et QUAND.
-- =====================================================

ALTER TABLE public.establishments
    ADD COLUMN reviewed_by UUID
        REFERENCES public.profiles(id)
        ON DELETE SET NULL,
    ADD COLUMN reviewed_at TIMESTAMPTZ,
    ADD COLUMN rejection_reason TEXT;


-- =====================================================
-- SECTION 2 : FONCTION bootstrap_first_admin()
-- =====================================================
--
-- Permet à un utilisateur authentifié de devenir
-- le tout premier platform_admin de la plateforme.
--
-- Conditions strictes :
--   - L'appelant doit être authentifié (auth.uid()
--     non NULL).
--   - platform_admins doit être VIDE. Dès qu'un
--     admin existe, la fonction refuse tout appel.
--
-- Cette fonction est le mécanisme officiel et
-- reproductible pour amorcer la plateforme.
-- Elle fait partie des migrations, donc tout
-- développeur qui rejoue les migrations sur un
-- projet neuf peut créer le premier admin de
-- la même façon.
--
-- Sécurité :
--   - SECURITY DEFINER car l'appelant n'a aucun
--     droit sur platform_admins (RLS activée,
--     aucune politique en Phase 4).
--   - On vérifie auth.uid() explicitement car
--     SECURITY DEFINER contourne RLS.
-- =====================================================

CREATE OR REPLACE FUNCTION public.bootstrap_first_admin()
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

    -- 2. Vérifier que l'utilisateur a un profil.
    IF NOT EXISTS (
        SELECT 1 FROM public.profiles WHERE id = v_user_id
    ) THEN
        RAISE EXCEPTION 'Profile not found for authenticated user'
            USING ERRCODE = '23503';
    END IF;

    -- 3. Refuser si un admin existe déjà.
    --    ERRCODE 23505 = unique_violation, sémantique
    --    proche : "cette ressource unique est déjà prise".
    IF EXISTS (SELECT 1 FROM public.platform_admins) THEN
        RAISE EXCEPTION 'Platform already has an admin'
            USING ERRCODE = '23505';
    END IF;

    -- 4. Promouvoir l'appelant.
    INSERT INTO public.platform_admins (user_id)
    VALUES (v_user_id);
END;
$$;


-- =====================================================
-- SECTION 3 : FONCTION review_establishment()
-- =====================================================
--
-- Permet à un platform_admin d'approuver ou de
-- rejeter un établissement en statut 'pending'.
--
-- Règles :
--   - L'appelant doit être platform_admin.
--   - L'établissement doit exister.
--   - L'établissement doit être en statut 'pending'
--     (une seule revue possible, définitive).
--   - L'appelant ne doit PAS être membre de
--     l'établissement (interdiction d'auto-approbation).
--   - p_new_status doit être 'approved' ou 'rejected'.
--   - Si 'rejected', p_rejection_reason est obligatoire.
--   - Si 'approved', p_rejection_reason est ignoré
--     (on l'enregistre à NULL).
--   - reviewed_by et reviewed_at sont renseignés.
-- =====================================================

CREATE OR REPLACE FUNCTION public.review_establishment(
    p_establishment_id UUID,
    p_new_status public.establishment_status,
    p_rejection_reason TEXT DEFAULT NULL
)
RETURNS public.establishments
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_establishment public.establishments;
BEGIN
    -- 1. Vérifier l'authentification.
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Vérifier que l'appelant est platform_admin.
    --    C'est LA vérification critique : sans elle,
    --    n'importe qui pourrait approuver un établissement.
    IF NOT EXISTS (
        SELECT 1 FROM public.platform_admins
        WHERE user_id = v_user_id
    ) THEN
        RAISE EXCEPTION 'Only platform admins can review establishments'
            USING ERRCODE = '42501';  -- insufficient_privilege
    END IF;

    -- 3. Vérifier que le nouveau statut est valide.
    --    'pending' n'est pas acceptable : on ne
    --    "désapprouve" pas un établissement via
    --    cette fonction.
    IF p_new_status NOT IN ('approved', 'rejected') THEN
        RAISE EXCEPTION 'New status must be approved or rejected'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Vérifier que la raison de rejet est fournie
    --    si le statut est 'rejected'.
    IF p_new_status = 'rejected'
       AND (p_rejection_reason IS NULL OR length(trim(p_rejection_reason)) = 0) THEN
        RAISE EXCEPTION 'Rejection reason is required when rejecting'
            USING ERRCODE = '22023';
    END IF;

    -- 5. Récupérer l'établissement et vérifier son statut.
    --    FOR UPDATE verrouille la ligne pour éviter
    --    qu'un autre admin ne la révise en même temps.
    SELECT * INTO v_establishment
    FROM public.establishments
    WHERE id = p_establishment_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Establishment not found'
            USING ERRCODE = 'P0002';  -- no_data_found
    END IF;

    IF v_establishment.status <> 'pending' THEN
        RAISE EXCEPTION 'Establishment has already been reviewed'
            USING ERRCODE = '22023';
    END IF;

    -- 6. Interdire l'auto-approbation : l'admin ne
    --    doit pas être membre (owner, manager, agent)
    --    de l'établissement qu'il révise.
    IF EXISTS (
        SELECT 1 FROM public.memberships
        WHERE establishment_id = p_establishment_id
          AND user_id = v_user_id
    ) THEN
        RAISE EXCEPTION 'Cannot review an establishment you are a member of'
            USING ERRCODE = '42501';
    END IF;

    -- 7. Mettre à jour l'établissement.
    --    Si 'approved', on force rejection_reason à NULL.
    --    Si 'rejected', on enregistre la raison.
    UPDATE public.establishments
    SET status = p_new_status,
        reviewed_by = v_user_id,
        reviewed_at = NOW(),
        rejection_reason = CASE
            WHEN p_new_status = 'approved' THEN NULL
            ELSE trim(p_rejection_reason)
        END
    WHERE id = p_establishment_id
    RETURNING * INTO v_establishment;

    RETURN v_establishment;
END;
$$;


-- =====================================================
-- SECTION 4 : PERMISSIONS
-- =====================================================
--
-- bootstrap_first_admin() :
--   - Exécutable par tout authenticated (l'utilisateur
--     doit pouvoir s'inscrire et devenir premier admin).
--   - NON exécutable par anon (pas authentifié).
--
-- review_establishment() :
--   - Exécutable par authenticated uniquement.
--     La vérification platform_admin est faite
--     DANS la fonction (étape 2). On ne peut pas
--     la faire au niveau GRANT car platform_admin
--     est une donnée, pas un rôle PostgreSQL.
--   - NON exécutable par anon.
-- =====================================================

REVOKE EXECUTE ON FUNCTION public.bootstrap_first_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.bootstrap_first_admin() TO authenticated;

REVOKE EXECUTE ON FUNCTION public.review_establishment(
    UUID, public.establishment_status, TEXT
) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.review_establishment(
    UUID, public.establishment_status, TEXT
) TO authenticated;