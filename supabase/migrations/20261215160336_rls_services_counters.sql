-- =====================================================
-- QUEUEFLOW
-- MIGRATION 016 : RLS — services, counters, service_counters
-- =====================================================
--
-- Objectif :
-- Politiques RLS en lecture pour les services,
-- guichets et associations service-guichet.
--
-- services :
--   - anon + authenticated : services actifs
--     d'établissements approved + active
--   - authenticated membre : tous les services
--     de son établissement (y compris inactifs)
--   - authenticated admin : tous
--
-- counters :
--   - authenticated membre : tous les guichets
--     de son établissement
--   - authenticated admin : tous
--   - PAS de lecture publique (information interne)
--
-- service_counters :
--   - authenticated membre : associations de
--     son établissement
--   - authenticated admin : toutes
--   - PAS de lecture publique
--
-- Aucune politique INSERT/UPDATE/DELETE :
-- toutes les écritures passent par les fonctions
-- RPC créées en migrations 005 et 006.
-- =====================================================


-- =====================================================
-- SECTION 1 : POLITIQUES SUR services
-- =====================================================

-- Lecture publique : services actifs d'établissements
-- approuvés et actifs.
CREATE POLICY "services_select_active_public"
    ON public.services
    FOR SELECT
    TO anon, authenticated
    USING (
        is_active = true
        AND EXISTS (
            SELECT 1 FROM public.establishments e
            WHERE e.id = establishment_id
              AND e.status = 'approved'
              AND e.is_active = true
        )
    );

-- Lecture membre : tous les services de son établissement.
CREATE POLICY "services_select_member"
    ON public.services
    FOR SELECT
    TO authenticated
    USING (public.is_establishment_member(establishment_id));

-- Lecture admin plateforme : tous les services.
CREATE POLICY "services_select_admin"
    ON public.services
    FOR SELECT
    TO authenticated
    USING (public.is_platform_admin());


-- =====================================================
-- SECTION 2 : POLITIQUES SUR counters
-- =====================================================

CREATE POLICY "counters_select_member"
    ON public.counters
    FOR SELECT
    TO authenticated
    USING (public.is_establishment_member(establishment_id));

CREATE POLICY "counters_select_admin"
    ON public.counters
    FOR SELECT
    TO authenticated
    USING (public.is_platform_admin());


-- =====================================================
-- SECTION 3 : POLITIQUES SUR service_counters
-- =====================================================

CREATE POLICY "service_counters_select_member"
    ON public.service_counters
    FOR SELECT
    TO authenticated
    USING (public.is_establishment_member(establishment_id));

CREATE POLICY "service_counters_select_admin"
    ON public.service_counters
    FOR SELECT
    TO authenticated
    USING (public.is_platform_admin());