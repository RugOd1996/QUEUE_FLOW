-- =====================================================
-- QUEUEFLOW
-- MIGRATION 017 : RLS — queues + tickets
-- =====================================================
--
-- Objectif :
-- Politiques RLS en lecture pour les files et
-- les tickets. Dernière migration de la Phase 8.
--
-- queues :
--   - anon + authenticated : files des établissements
--     approved + active (lecture publique)
--   - authenticated membre : toutes les files de
--     son établissement
--   - authenticated admin : toutes
--
-- tickets :
--   - authenticated client : ses propres tickets
--     (user_id = auth.uid())
--   - authenticated membre : tous les tickets de
--     son établissement (owner/manager/agent)
--   - authenticated admin : tous
--   - PAS de lecture publique (les tickets contiennent
--     des données personnelles : customer_name,
--     customer_phone, user_id)
--
-- Aucune politique INSERT/UPDATE/DELETE :
-- toutes les transitions passent par les fonctions
-- RPC (take_ticket, call_next_ticket, start_ticket,
-- complete_ticket, cancel_ticket, mark_no_show,
-- create_walk_in_ticket).
--
-- Position dans la file :
-- Reportée à la Phase 9 via une fonction RPC
-- get_ticket_position() (SECURITY DEFINER) qui
-- calcule la position sans exposer les tickets
-- des autres clients.
-- =====================================================


-- =====================================================
-- SECTION 1 : POLITIQUES SUR queues
-- =====================================================

CREATE POLICY "queues_select_public"
    ON public.queues
    FOR SELECT
    TO anon, authenticated
    USING (
        EXISTS (
            SELECT 1 FROM public.establishments e
            WHERE e.id = establishment_id
              AND e.status = 'approved'
              AND e.is_active = true
        )
    );

CREATE POLICY "queues_select_member"
    ON public.queues
    FOR SELECT
    TO authenticated
    USING (public.is_establishment_member(establishment_id));

CREATE POLICY "queues_select_admin"
    ON public.queues
    FOR SELECT
    TO authenticated
    USING (public.is_platform_admin());


-- =====================================================
-- SECTION 2 : POLITIQUES SUR tickets
-- =====================================================

CREATE POLICY "tickets_select_own"
    ON public.tickets
    FOR SELECT
    TO authenticated
    USING (user_id = auth.uid());

CREATE POLICY "tickets_select_member"
    ON public.tickets
    FOR SELECT
    TO authenticated
    USING (public.is_establishment_member(establishment_id));

CREATE POLICY "tickets_select_admin"
    ON public.tickets
    FOR SELECT
    TO authenticated
    USING (public.is_platform_admin());