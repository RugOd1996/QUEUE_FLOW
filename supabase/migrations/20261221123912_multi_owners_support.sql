-- =====================================================
-- QUEUEFLOW
-- MIGRATION 021 : SUPPORT MULTI-OWNERS
-- =====================================================
--
-- Objectif :
-- Permettre à un établissement d'avoir PLUSIEURS
-- owners. Un owner peut :
--   - ajouter un autre owner via add_member
--   - promouvoir un membre en owner via change_member_role
--   - rétrograder un owner (sauf le dernier) via change_member_role
--
-- Règles de protection maintenues :
--   - Impossible de retirer le dernier owner (remove_member).
--   - Impossible de quitter si on est le dernier owner
--     (leave_establishment).
--   - Impossible de se retirer soi-même via remove_member
--     (utiliser leave_establishment).
--   - Impossible de changer son propre rôle.
--
-- Fonctions modifiées :
--   - add_member : accepte p_role = 'owner' si appelant = owner.
--   - change_member_role : accepte p_new_role = 'owner' et
--     la rétrogradation d'un owner (sauf dernier).
--
-- Fonctions inchangées :
--   - remove_member (déjà OK).
--   - leave_establishment (déjà OK).
--   - list_establishment_members (déjà OK).
-- =====================================================


-- =====================================================
-- SECTION 1 : add_member() — version 2
-- =====================================================
--
-- Différence avec la version 020 :
--   Avant : p_role = 'owner' toujours refusé.
--   Après : p_role = 'owner' accepté si l'appelant
--           est owner.
-- =====================================================

CREATE OR REPLACE FUNCTION public.add_member(
    p_establishment_id UUID,
    p_email TEXT,
    p_role public.membership_role
)
RETURNS public.memberships
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_caller_id UUID;
    v_caller_role public.membership_role;
    v_target_user_id UUID;
    v_membership public.memberships;
BEGIN
    -- 1. Authentification.
    v_caller_id := auth.uid();
    IF v_caller_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Vérifier que l'appelant est owner ou manager.
    SELECT role INTO v_caller_role
    FROM public.memberships
    WHERE user_id = v_caller_id
      AND establishment_id = p_establishment_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not a member of this establishment'
            USING ERRCODE = '42501';
    END IF;

    IF v_caller_role NOT IN ('owner', 'manager') THEN
        RAISE EXCEPTION 'Only owners and managers can add members'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Vérifier que le rôle cible est autorisé.
    --    - owner peut ajouter agent, manager ou owner.
    --    - manager peut ajouter agent uniquement.
    IF v_caller_role = 'manager' AND p_role <> 'agent' THEN
        RAISE EXCEPTION 'Managers can only add agents'
            USING ERRCODE = '42501';
    END IF;

    -- 4. Valider l'email.
    IF p_email IS NULL OR length(trim(p_email)) = 0 THEN
        RAISE EXCEPTION 'Email is required'
            USING ERRCODE = '22023';
    END IF;

    -- 5. Chercher l'utilisateur par email.
    v_target_user_id := public.find_user_id_by_email(p_email);

    IF v_target_user_id IS NULL THEN
        RAISE EXCEPTION 'No QueueFlow account found for this email'
            USING ERRCODE = 'P0002';
    END IF;

    -- 6. Vérifier que l'utilisateur a un profil.
    IF NOT EXISTS (
        SELECT 1 FROM public.profiles WHERE id = v_target_user_id
    ) THEN
        RAISE EXCEPTION 'User has no profile'
            USING ERRCODE = '23503';
    END IF;

    -- 7. Vérifier que l'utilisateur n'est pas déjà membre.
    IF EXISTS (
        SELECT 1 FROM public.memberships
        WHERE user_id = v_target_user_id
          AND establishment_id = p_establishment_id
    ) THEN
        RAISE EXCEPTION 'User is already a member of this establishment'
            USING ERRCODE = '23505';
    END IF;

    -- 8. Créer le membership.
    INSERT INTO public.memberships (
        user_id,
        establishment_id,
        role
    ) VALUES (
        v_target_user_id,
        p_establishment_id,
        p_role
    )
    RETURNING * INTO v_membership;

    RETURN v_membership;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.add_member(UUID, TEXT, public.membership_role) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.add_member(UUID, TEXT, public.membership_role) FROM anon;
GRANT EXECUTE ON FUNCTION public.add_member(UUID, TEXT, public.membership_role) TO authenticated;


-- =====================================================
-- SECTION 2 : change_member_role() — version 2
-- =====================================================
--
-- Différences avec la version 020 :
--   Avant : p_new_role = 'owner' toujours refusé.
--   Après : p_new_role = 'owner' accepté (appelant owner).
--           Rétrogradation d'un owner acceptée sauf
--           s'il est le dernier owner.
-- =====================================================

CREATE OR REPLACE FUNCTION public.change_member_role(
    p_membership_id UUID,
    p_new_role public.membership_role
)
RETURNS public.memberships
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_caller_id UUID;
    v_caller_role public.membership_role;
    v_target public.memberships;
    v_owner_count INTEGER;
BEGIN
    -- 1. Authentification.
    v_caller_id := auth.uid();
    IF v_caller_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Récupérer le membership cible.
    SELECT * INTO v_target
    FROM public.memberships
    WHERE id = p_membership_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Membership not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Vérifier que l'appelant est owner du même établissement.
    SELECT role INTO v_caller_role
    FROM public.memberships
    WHERE user_id = v_caller_id
      AND establishment_id = v_target.establishment_id;

    IF NOT FOUND OR v_caller_role <> 'owner' THEN
        RAISE EXCEPTION 'Only owners can change member roles'
            USING ERRCODE = '42501';
    END IF;

    -- 4. Interdire de changer son propre rôle.
    IF v_target.user_id = v_caller_id THEN
        RAISE EXCEPTION 'Cannot change your own role'
            USING ERRCODE = '22023';
    END IF;

    -- 5. Si on rétrograde un owner, vérifier qu'il en reste un autre.
    IF v_target.role = 'owner' AND p_new_role <> 'owner' THEN
        SELECT count(*) INTO v_owner_count
        FROM public.memberships
        WHERE establishment_id = v_target.establishment_id
          AND role = 'owner';

        IF v_owner_count <= 1 THEN
            RAISE EXCEPTION 'Cannot demote the last owner of an establishment'
                USING ERRCODE = '22023';
        END IF;
    END IF;

    -- 6. Mettre à jour le rôle.
    UPDATE public.memberships
    SET role = p_new_role
    WHERE id = p_membership_id
    RETURNING * INTO v_target;

    RETURN v_target;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.change_member_role(UUID, public.membership_role) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.change_member_role(UUID, public.membership_role) FROM anon;
GRANT EXECUTE ON FUNCTION public.change_member_role(UUID, public.membership_role) TO authenticated;




-- =====================================================
-- SECTION  : list_establishment_members() — version 2
-- =====================================================
--
-- cette nouvelle version permet d'eviter 
--tout ambiguités sur les user_id utilisé
-- =====================================================

CREATE OR REPLACE FUNCTION public.list_establishment_members(
    p_establishment_id UUID
)
RETURNS TABLE (
    membership_id UUID,
    user_id UUID,
    role public.membership_role,
    full_name TEXT,
    email TEXT,
    phone TEXT,
    created_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_caller_id UUID;
BEGIN
    -- 1. Authentification.
    v_caller_id := auth.uid();

    IF v_caller_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Vérifier que l'appelant est membre.
    IF NOT EXISTS (
        SELECT 1
        FROM public.memberships AS caller_membership
        WHERE caller_membership.user_id = v_caller_id
          AND caller_membership.establishment_id = p_establishment_id
    ) THEN
        RAISE EXCEPTION 'You are not a member of this establishment'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Retourner les membres avec leur profil.
    RETURN QUERY
    SELECT
        m.id AS membership_id,
        m.user_id AS user_id,
        m.role AS role,
        p.full_name AS full_name,
        u.email::TEXT AS email,
        p.phone AS phone,
        m.created_at AS created_at
    FROM public.memberships AS m
    JOIN public.profiles AS p
        ON p.id = m.user_id
    JOIN auth.users AS u
        ON u.id = m.user_id
    WHERE m.establishment_id = p_establishment_id
    ORDER BY
        CASE m.role
            WHEN 'owner' THEN 1
            WHEN 'manager' THEN 2
            WHEN 'agent' THEN 3
        END,
        m.created_at ASC;

END;
$$;

REVOKE EXECUTE ON FUNCTION public.list_establishment_members(UUID)
FROM PUBLIC;

REVOKE EXECUTE ON FUNCTION public.list_establishment_members(UUID)
FROM anon;

GRANT EXECUTE ON FUNCTION public.list_establishment_members(UUID)
TO authenticated;
