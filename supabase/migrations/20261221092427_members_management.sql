-- =====================================================
-- QUEUEFLOW
-- MIGRATION 020 : GESTION DES MEMBRES
-- =====================================================
--
-- Objectif :
-- Permettre aux owners et managers de gérer les
-- membres d'un établissement :
--   - add_member(establishment_id, email, role)
--   - remove_member(membership_id)
--   - change_member_role(membership_id, new_role)
--   - leave_establishment(establishment_id)
--
-- Règles d'autorisation :
--   - owner : peut ajouter/retirer agent ET manager,
--             changer les rôles.
--   - manager : peut ajouter/retirer agent uniquement.
--   - agent : ne peut rien gérer (sauf quitter).
--   - Tout membre peut quitter l'établissement.
--
-- Règles de protection :
--   - Un owner ne peut pas se retirer s'il est le
--     dernier owner de l'établissement.
--   - Un owner ne peut pas changer son propre rôle.
--   - Un manager ne peut pas retirer un manager
--     ou un owner.
--   - Impossible d'ajouter un membre déjà existant.
--   - Impossible de promouvoir en owner via
--     change_member_role (il faut un transfert
--     de propriété dédié, non implémenté pour
--     le MVP).
--
-- Ajout par email :
--   L'utilisateur cible doit déjà avoir un compte
--   QueueFlow (dans auth.users + profiles).
--   On cherche par email dans auth.users, puis
--   on crée le membership avec son user_id.
-- =====================================================


-- =====================================================
-- SECTION 1 : HELPER find_user_id_by_email()
-- =====================================================
--
-- Retourne l'UUID d'un utilisateur à partir de son
-- email, ou NULL s'il n'existe pas.
--
-- SECURITY DEFINER car auth.users n'est pas
-- accessible directement par les rôles client.
-- =====================================================

CREATE OR REPLACE FUNCTION public.find_user_id_by_email(
    p_email TEXT
)
RETURNS UUID
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
STABLE
AS $$
    SELECT id FROM auth.users WHERE email = lower(trim(p_email)) LIMIT 1;
$$;

REVOKE EXECUTE ON FUNCTION public.find_user_id_by_email(TEXT) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.find_user_id_by_email(TEXT) FROM anon;
REVOKE EXECUTE ON FUNCTION public.find_user_id_by_email(TEXT) FROM authenticated;
-- Aucun GRANT : fonction interne uniquement.


-- =====================================================
-- SECTION 2 : FONCTION add_member()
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
    v_user_id UUID;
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
    --    Un manager ne peut ajouter que des agents.
    --    Un owner peut ajouter agent ou manager.
    --    Personne ne peut ajouter un owner via cette fonction.
    IF p_role = 'owner' THEN
        RAISE EXCEPTION 'Cannot add an owner via add_member. Use ownership transfer instead.'
            USING ERRCODE = '22023';
    END IF;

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
-- SECTION 3 : FONCTION remove_member()
-- =====================================================

CREATE OR REPLACE FUNCTION public.remove_member(
    p_membership_id UUID
)
RETURNS VOID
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

    -- 3. Vérifier que l'appelant est membre du même établissement.
    SELECT role INTO v_caller_role
    FROM public.memberships
    WHERE user_id = v_caller_id
      AND establishment_id = v_target.establishment_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not a member of this establishment'
            USING ERRCODE = '42501';
    END IF;

    -- 4. Interdire l'auto-retrait via cette fonction.
    --    (Utiliser leave_establishment à la place.)
    IF v_target.user_id = v_caller_id THEN
        RAISE EXCEPTION 'Use leave_establishment to remove yourself'
            USING ERRCODE = '22023';
    END IF;

    -- 5. Vérifier les permissions selon le rôle cible.
    IF v_target.role = 'owner' THEN
        -- Seul un owner peut retirer un owner.
        IF v_caller_role <> 'owner' THEN
            RAISE EXCEPTION 'Only owners can remove another owner'
                USING ERRCODE = '42501';
        END IF;

        -- Vérifier qu'il reste au moins un autre owner.
        SELECT count(*) INTO v_owner_count
        FROM public.memberships
        WHERE establishment_id = v_target.establishment_id
          AND role = 'owner';

        IF v_owner_count <= 1 THEN
            RAISE EXCEPTION 'Cannot remove the last owner of an establishment'
                USING ERRCODE = '22023';
        END IF;

    ELSIF v_target.role = 'manager' THEN
        -- Seul un owner peut retirer un manager.
        IF v_caller_role <> 'owner' THEN
            RAISE EXCEPTION 'Only owners can remove a manager'
                USING ERRCODE = '42501';
        END IF;

    ELSIF v_target.role = 'agent' THEN
        -- Owner ou manager peut retirer un agent.
        IF v_caller_role NOT IN ('owner', 'manager') THEN
            RAISE EXCEPTION 'Only owners and managers can remove an agent'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    -- 6. Supprimer le membership.
    DELETE FROM public.memberships WHERE id = p_membership_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.remove_member(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.remove_member(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.remove_member(UUID) TO authenticated;


-- =====================================================
-- SECTION 4 : FONCTION change_member_role()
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

    -- 5. Interdire la promotion en owner via cette fonction.
    --    (Le transfert de propriété nécessite une fonction dédiée.)
    IF p_new_role = 'owner' THEN
        RAISE EXCEPTION 'Cannot promote to owner via this function. Use ownership transfer instead.'
            USING ERRCODE = '22023';
    END IF;

    -- 6. Si on rétrograde un owner, vérifier qu'il en reste un autre.
    IF v_target.role = 'owner' THEN
        SELECT count(*) INTO v_owner_count
        FROM public.memberships
        WHERE establishment_id = v_target.establishment_id
          AND role = 'owner';

        IF v_owner_count <= 1 THEN
            RAISE EXCEPTION 'Cannot demote the last owner of an establishment'
                USING ERRCODE = '22023';
        END IF;
    END IF;

    -- 7. Mettre à jour le rôle.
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
-- SECTION 5 : FONCTION leave_establishment()
-- =====================================================

CREATE OR REPLACE FUNCTION public.leave_establishment(
    p_establishment_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_caller_id UUID;
    v_caller_role public.membership_role;
    v_owner_count INTEGER;
BEGIN
    -- 1. Authentification.
    v_caller_id := auth.uid();
    IF v_caller_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Récupérer le rôle de l'appelant.
    SELECT role INTO v_caller_role
    FROM public.memberships
    WHERE user_id = v_caller_id
      AND establishment_id = p_establishment_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'You are not a member of this establishment'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Si l'appelant est owner, vérifier qu'il en reste un autre.
    IF v_caller_role = 'owner' THEN
        SELECT count(*) INTO v_owner_count
        FROM public.memberships
        WHERE establishment_id = p_establishment_id
          AND role = 'owner';

        IF v_owner_count <= 1 THEN
            RAISE EXCEPTION 'Cannot leave: you are the last owner of this establishment'
                USING ERRCODE = '22023';
        END IF;
    END IF;

    -- 4. Supprimer le membership.
    DELETE FROM public.memberships
    WHERE user_id = v_caller_id
      AND establishment_id = p_establishment_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.leave_establishment(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.leave_establishment(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.leave_establishment(UUID) TO authenticated;


-- =====================================================
-- SECTION 6 : FONCTION list_establishment_members()
-- =====================================================
--
-- Retourne la liste des membres d'un établissement
-- avec leur profil (email, full_name, phone).
--
-- Pourquoi une fonction RPC et pas un SELECT direct ?
-- Parce que :
--   - Un membre voit les memberships de son établissement
--     (RLS memberships_select_member).
--   - Mais il ne voit PAS le profil des autres utilisateurs
--     (RLS profiles_select_own_or_admin).
--   - On veut afficher le nom et l'email des autres membres
--     dans l'écran de gestion.
--
-- Cette fonction SECURITY DEFINER joint memberships + profiles
-- et retourne les données sans exposer tous les profils.
--
-- Accessible aux membres de l'établissement uniquement.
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
        SELECT 1 FROM public.memberships
        WHERE user_id = v_caller_id
          AND establishment_id = p_establishment_id
    ) THEN
        RAISE EXCEPTION 'You are not a member of this establishment'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Retourner les membres avec leur profil.
    --    L'email vient de auth.users (SECURITY DEFINER).
    RETURN QUERY
    SELECT
        m.id AS membership_id,
        m.user_id,
        m.role,
        p.full_name,
        u.email::TEXT,
        p.phone,
        m.created_at
    FROM public.memberships m
    JOIN public.profiles p ON p.id = m.user_id
    JOIN auth.users u ON u.id = m.user_id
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

REVOKE EXECUTE ON FUNCTION public.list_establishment_members(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.list_establishment_members(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.list_establishment_members(UUID) TO authenticated;