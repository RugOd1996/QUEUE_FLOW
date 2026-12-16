-- =====================================================
-- QUEUEFLOW
-- MIGRATION 003 : FONCTION create_establishment()
-- =====================================================
--
-- Objectif :
-- Permettre à un utilisateur authentifié de créer
-- un établissement. La création est atomique :
--   - Une ligne dans public.establishments (status = 'pending')
--   - Une ligne dans public.memberships (role = 'owner')
--
-- Ces deux INSERT réussissent ou échouent ensemble.
--
-- Sécurité :
--   - SECURITY DEFINER : la fonction s'exécute comme
--     postgres (contourne RLS, qui n'a pas encore de
--     politiques en Phase 4).
--   - L'identité de l'appelant vient de auth.uid(),
--     jamais d'un paramètre. Impossible de créer un
--     établissement "au nom de" quelqu'un d'autre.
--   - Le statut est TOUJOURS 'pending' à la création.
--     Impossible de créer un établissement 'approved'.
--   - Seuls les utilisateurs authentifiés peuvent
--     appeler la fonction (GRANT ... TO authenticated).
-- =====================================================


-- =====================================================
-- SECTION 1 : FONCTION create_establishment()
-- =====================================================

CREATE OR REPLACE FUNCTION public.create_establishment(
    p_name TEXT,
    p_description TEXT DEFAULT NULL,
    p_category TEXT DEFAULT NULL,
    p_address TEXT DEFAULT NULL,
    p_latitude NUMERIC DEFAULT NULL,
    p_longitude NUMERIC DEFAULT NULL,
    p_timezone TEXT DEFAULT 'UTC',
    p_no_show_grace_period_minutes INTEGER DEFAULT 15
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
    -- 1. Récupérer l'identité de l'appelant.
    --    auth.uid() retourne NULL si l'appelant
    --    n'est pas authentifié (rôle anon).
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Vérifier que l'utilisateur a bien un profil.
    --    Le trigger de la migration 002 garantit
    --    normalement qu'un utilisateur Auth a un
    --    profil, mais on vérifie par sécurité.
    --    Si le profil manque, le INSERT dans
    --    memberships échouerait de toute façon
    --    (FK vers profiles.id), mais un message
    --    explicite est plus clair.
    IF NOT EXISTS (
        SELECT 1 FROM public.profiles WHERE id = v_user_id
    ) THEN
        RAISE EXCEPTION 'Profile not found for authenticated user'
            USING ERRCODE = '23503';
    END IF;

    -- 3. Valider les paramètres.
    IF p_name IS NULL OR length(trim(p_name)) = 0 THEN
        RAISE EXCEPTION 'Establishment name is required'
            USING ERRCODE = '22023';
    END IF;

    IF p_no_show_grace_period_minutes < 0 THEN
        RAISE EXCEPTION 'no_show_grace_period_minutes must be >= 0'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Créer l'établissement.
    --    Le statut est TOUJOURS 'pending' :
    --    un utilisateur ne peut pas s'auto-approuver.
    INSERT INTO public.establishments (
        name,
        description,
        category,
        address,
        latitude,
        longitude,
        timezone,
        no_show_grace_period_minutes,
        status
    ) VALUES (
        trim(p_name),
        p_description,
        p_category,
        p_address,
        p_latitude,
        p_longitude,
        p_timezone,
        p_no_show_grace_period_minutes,
        'pending'
    )
    RETURNING * INTO v_establishment;

    -- 5. Créer le membership owner pour l'appelant.
    --    C'est ce qui donne à l'utilisateur le
    --    droit de gérer l'établissement.
    INSERT INTO public.memberships (
        user_id,
        establishment_id,
        role
    ) VALUES (
        v_user_id,
        v_establishment.id,
        'owner'
    );

    -- 6. Retourner l'établissement créé.
    --    Flutter récupère ainsi l'id, le status,
    --    les timestamps, etc. sans second appel.
    RETURN v_establishment;
END;
$$;


-- =====================================================
-- SECTION 2 : PERMISSIONS
-- =====================================================
--
-- Par défaut, PostgreSQL accorde EXECUTE à PUBLIC.
-- On le révoque, puis on accorde uniquement aux
-- utilisateurs authentifiés.
--
-- Conséquence :
--   - anon (non connecté) : permission denied
--     AVANT même l'exécution de la fonction.
--   - authenticated : la fonction s'exécute,
--     puis vérifie auth.uid() (défense en profondeur).
-- =====================================================

REVOKE EXECUTE ON FUNCTION public.create_establishment(
    TEXT, TEXT, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, INTEGER
) FROM PUBLIC;

GRANT EXECUTE ON FUNCTION public.create_establishment(
    TEXT, TEXT, TEXT, TEXT, NUMERIC, NUMERIC, TEXT, INTEGER
) TO authenticated;