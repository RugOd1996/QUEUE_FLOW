-- =====================================================
-- QUEUEFLOW
-- MIGRATION 015 : RLS — establishments + memberships
-- =====================================================
--
-- Objectif :
-- 1. Helpers is_establishment_member() et
--    has_establishment_role() pour les politiques
--    RLS (versions booléennes, à ne pas confondre
--    avec assert_establishment_role() qui lève
--    une exception pour les fonctions RPC).
-- 2. Politiques SELECT sur establishments :
--    - public (anon + authenticated) : approved + active
--    - membre : son établissement (même pending)
--    - admin plateforme : tous
-- 3. Politiques SELECT sur memberships :
--    - membre : memberships de son établissement
--    - admin plateforme : tous
--
-- Décision MVP :
-- Aucune politique INSERT/UPDATE/DELETE sur ces
-- deux tables. Les modifications passent par des
-- fonctions RPC (create_establishment() existe
-- déjà, update_establishment() et les fonctions
-- de gestion des membres viendront plus tard).
-- Cela empêche un owner de s'auto-approuver ou
-- de s'ajouter comme membre d'un autre établissement
-- via l'API REST.
-- =====================================================


-- =====================================================
-- SECTION 1 : HELPERS
-- =====================================================

CREATE OR REPLACE FUNCTION public.is_establishment_member(
    p_establishment_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.memberships
        WHERE establishment_id = p_establishment_id
          AND user_id = auth.uid()
    );
$$;

REVOKE EXECUTE ON FUNCTION public.is_establishment_member(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.is_establishment_member(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.is_establishment_member(UUID) TO authenticated;


CREATE OR REPLACE FUNCTION public.has_establishment_role(
    p_establishment_id UUID,
    p_roles public.membership_role[]
)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.memberships
        WHERE establishment_id = p_establishment_id
          AND user_id = auth.uid()
          AND role = ANY(p_roles)
    );
$$;

REVOKE EXECUTE ON FUNCTION public.has_establishment_role(UUID, public.membership_role[]) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.has_establishment_role(UUID, public.membership_role[]) FROM anon;
GRANT EXECUTE ON FUNCTION public.has_establishment_role(UUID, public.membership_role[]) TO authenticated;


-- =====================================================
-- SECTION 2 : POLITIQUES SUR establishments
-- =====================================================
--
-- SELECT :
--   - anon + authenticated : approved + active
--   - authenticated membre : son établissement
--   - authenticated admin : tous
--
-- UPDATE/INSERT/DELETE : aucune politique
-- (modifications via RPC futures).
-- =====================================================

CREATE POLICY "establishments_select_approved_public"
    ON public.establishments
    FOR SELECT
    TO anon, authenticated
    USING (status = 'approved' AND is_active = true);

CREATE POLICY "establishments_select_member"
    ON public.establishments
    FOR SELECT
    TO authenticated
    USING (public.is_establishment_member(id));

CREATE POLICY "establishments_select_admin"
    ON public.establishments
    FOR SELECT
    TO authenticated
    USING (public.is_platform_admin());


-- =====================================================
-- SECTION 3 : POLITIQUES SUR memberships
-- =====================================================
--
-- SELECT :
--   - authenticated membre : memberships de son établissement
--   - authenticated admin : tous
--
-- INSERT/UPDATE/DELETE : aucune politique
-- (modifications via RPC futures).
-- =====================================================

CREATE POLICY "memberships_select_member"
    ON public.memberships
    FOR SELECT
    TO authenticated
    USING (public.is_establishment_member(establishment_id));

CREATE POLICY "memberships_select_admin"
    ON public.memberships
    FOR SELECT
    TO authenticated
    USING (public.is_platform_admin());