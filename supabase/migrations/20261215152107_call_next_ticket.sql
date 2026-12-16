-- =====================================================
-- QUEUEFLOW
-- MIGRATION 010 : call_next_ticket()
-- =====================================================
--
-- Objectif :
-- Un agent, depuis un guichet actif, appelle le
-- prochain client en attente dans la file du jour
-- du service spécifié.
--
-- Concurrence :
--   SELECT ... FOR UPDATE SKIP LOCKED garantit que
--   deux guichets appelant simultanément obtiennent
--   des tickets DIFFÉRENTS. Le second guichet saute
--   le ticket verrouillé par le premier et prend le
--   suivant immédiatement (sans attendre).
--
-- no_show_deadline :
--   Calculé à l'appel : NOW() + grace_period de
--   l'établissement. Stocké sur le ticket pour
--   ne pas être affecté par un changement ultérieur
--   du grace_period de l'établissement.
--
-- Contraintes garanties par les index partiels
-- (migration 001) :
--   - unique_called_ticket_per_counter : un guichet
--     ne peut avoir qu'un seul ticket 'called'.
--   - unique_serving_ticket_per_counter : un guichet
--     ne peut avoir qu'un seul ticket 'serving'.
-- =====================================================

CREATE OR REPLACE FUNCTION public.call_next_ticket(
    p_counter_id UUID,
    p_service_id UUID
)
RETURNS public.tickets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_counter_establishment_id UUID;
    v_counter_is_active BOOLEAN;
    v_service_establishment_id UUID;
    v_grace_period INTEGER;
    v_queue public.queues;
    v_ticket public.tickets;
    v_no_show_deadline TIMESTAMPTZ;
BEGIN
    -- 1. Authentification.
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Récupérer le guichet.
    SELECT establishment_id, is_active
    INTO v_counter_establishment_id, v_counter_is_active
    FROM public.counters
    WHERE id = p_counter_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Counter not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF NOT v_counter_is_active THEN
        RAISE EXCEPTION 'Counter is not active'
            USING ERRCODE = '22023';
    END IF;

    -- 3. Récupérer le service.
    SELECT establishment_id INTO v_service_establishment_id
    FROM public.services
    WHERE id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 4. Vérifier que guichet et service sont dans le
    --    même établissement.
    IF v_counter_establishment_id <> v_service_establishment_id THEN
        RAISE EXCEPTION 'Counter and service must belong to the same establishment'
            USING ERRCODE = '22023';
    END IF;

    -- 5. Vérifier que le guichet est associé au service.
    IF NOT EXISTS (
        SELECT 1 FROM public.service_counters
        WHERE counter_id = p_counter_id
          AND service_id = p_service_id
    ) THEN
        RAISE EXCEPTION 'Counter is not linked to this service'
            USING ERRCODE = '22023';
    END IF;

    -- 6. Vérifier rôle + établissement approved.
    PERFORM public.assert_establishment_role(
        v_counter_establishment_id,
        ARRAY['owner', 'manager', 'agent']::public.membership_role[]
    );

    -- 7. Vérifier que le guichet n'a pas déjà un ticket
    --    'called' ou 'serving'. Message clair avant
    --    de déclencher les index partiels.
    IF EXISTS (
        SELECT 1 FROM public.tickets
        WHERE counter_id = p_counter_id
          AND status IN ('called', 'serving')
    ) THEN
        RAISE EXCEPTION 'Counter already has a called or serving ticket. Complete or cancel it first.'
            USING ERRCODE = '22023';
    END IF;

    -- 8. Récupérer (ou créer) la file du jour.
    v_queue := public.get_or_create_queue(p_service_id);

    IF v_queue.status <> 'open' THEN
        RAISE EXCEPTION 'Queue is not open (status: %)', v_queue.status
            USING ERRCODE = '22023';
    END IF;

    -- 9. Sélectionner le prochain ticket 'waiting'
    --    avec verrouillage concurrent.
    SELECT * INTO v_ticket
    FROM public.tickets
    WHERE queue_id = v_queue.id
      AND status = 'waiting'
    ORDER BY ticket_number ASC
    LIMIT 1
    FOR UPDATE SKIP LOCKED;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'No waiting ticket in this queue'
            USING ERRCODE = 'P0002';
    END IF;

    -- 10. Calculer no_show_deadline avec le grace
    --     period actuel de l'établissement.
    SELECT no_show_grace_period_minutes INTO v_grace_period
    FROM public.establishments
    WHERE id = v_counter_establishment_id;

    v_no_show_deadline := NOW() + (v_grace_period || ' minutes')::INTERVAL;

    -- 11. Mettre à jour le ticket.
    UPDATE public.tickets
    SET status = 'called',
        counter_id = p_counter_id,
        called_at = NOW(),
        no_show_deadline = v_no_show_deadline
    WHERE id = v_ticket.id
    RETURNING * INTO v_ticket;

    RETURN v_ticket;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.call_next_ticket(UUID, UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.call_next_ticket(UUID, UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.call_next_ticket(UUID, UUID) TO authenticated;