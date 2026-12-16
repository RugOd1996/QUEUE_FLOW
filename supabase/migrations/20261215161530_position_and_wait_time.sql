-- =====================================================
-- QUEUEFLOW
-- MIGRATION 018 : position + temps d'attente
-- =====================================================
--
-- Objectif :
-- Fournir deux fonctions RPC SECURITY DEFINER qui
-- calculent la position et le temps d'attente sans
-- exposer les tickets des autres clients.
--
-- get_ticket_position(p_ticket_id) :
--   - Accessible au propriétaire du ticket, aux
--     membres de l'établissement, et aux admins.
--   - Retourne un JSONB avec people_ahead,
--     estimated_wait_minutes, queue_status, etc.
--
-- get_service_wait_time(p_service_id) :
--   - Accessible à anon + authenticated (page
--     publique).
--   - Retourne waiting_count, active_counters,
--     estimated_wait_minutes.
--
-- Formule :
--   estimated_wait_minutes =
--     ROUND((people_ahead * average_duration) / active_counters)
--
-- Si active_counters = 0, estimated_wait_minutes = NULL.
-- =====================================================


-- =====================================================
-- SECTION 1 : get_ticket_position()
-- =====================================================

CREATE OR REPLACE FUNCTION public.get_ticket_position(
    p_ticket_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_ticket public.tickets;
    v_queue public.queues;
    v_service public.services;
    v_people_ahead INTEGER;
    v_active_counters INTEGER;
    v_estimated_minutes INTEGER;
BEGIN
    -- 1. Authentification.
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Récupérer le ticket.
    SELECT * INTO v_ticket
    FROM public.tickets
    WHERE id = p_ticket_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ticket not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Vérifier l'autorisation : propriétaire,
    --    membre de l'établissement, ou admin.
    IF NOT (
        (v_ticket.user_id IS NOT NULL AND v_ticket.user_id = v_user_id)
        OR public.is_establishment_member(v_ticket.establishment_id)
        OR public.is_platform_admin()
    ) THEN
        RAISE EXCEPTION 'Insufficient permissions to view this ticket'
            USING ERRCODE = '42501';
    END IF;

    -- 4. Récupérer la file et le service.
    SELECT * INTO v_queue FROM public.queues WHERE id = v_ticket.queue_id;
    SELECT * INTO v_service FROM public.services WHERE id = v_ticket.service_id;

    -- 5. Calculer le nombre de personnes devant.
    --    Uniquement les tickets 'waiting' avec un
    --    numéro inférieur dans la même file.
    SELECT count(*) INTO v_people_ahead
    FROM public.tickets
    WHERE queue_id = v_ticket.queue_id
      AND status = 'waiting'
      AND ticket_number < v_ticket.ticket_number;

    -- 6. Compter les guichets actifs liés au service.
    SELECT count(*) INTO v_active_counters
    FROM public.service_counters sc
    JOIN public.counters c ON c.id = sc.counter_id
    WHERE sc.service_id = v_ticket.service_id
      AND sc.is_active = true
      AND c.is_active = true;

    -- 7. Calculer le temps estimé.
    IF v_active_counters = 0 THEN
        v_estimated_minutes := NULL;
    ELSE
        v_estimated_minutes := ROUND(
            (v_people_ahead * v_service.average_service_duration_minutes)::NUMERIC
            / v_active_counters
        )::INTEGER;
    END IF;

    -- 8. Retourner le JSONB.
    RETURN jsonb_build_object(
        'ticket_id', v_ticket.id,
        'ticket_number', v_ticket.ticket_number,
        'ticket_status', v_ticket.status,
        'people_ahead', v_people_ahead,
        'estimated_wait_minutes', v_estimated_minutes,
        'queue_status', v_queue.status,
        'service_name', v_service.name,
        'establishment_id', v_ticket.establishment_id
    );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.get_ticket_position(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_ticket_position(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.get_ticket_position(UUID) TO authenticated;


-- =====================================================
-- SECTION 2 : get_service_wait_time()
-- =====================================================

CREATE OR REPLACE FUNCTION public.get_service_wait_time(
    p_service_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_service public.services;
    v_establishment public.establishments;
    v_queue public.queues;
    v_waiting_count INTEGER;
    v_active_counters INTEGER;
    v_estimated_minutes INTEGER;
BEGIN
        -- 1. Récupérer le service.
    SELECT * INTO v_service
    FROM public.services
    WHERE id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 1b. Récupérer l'établissement.
    SELECT * INTO v_establishment
    FROM public.establishments
    WHERE id = v_service.establishment_id;

    -- 2. Vérifier service actif + établissement approuvé.
    IF NOT v_service.is_active THEN
        RAISE EXCEPTION 'Service is not active'
            USING ERRCODE = '22023';
    END IF;

    IF v_establishment.status <> 'approved' OR NOT v_establishment.is_active THEN
        RAISE EXCEPTION 'Establishment is not approved or not active'
            USING ERRCODE = '42501';
    END IF;

    -- 3. Récupérer la file du jour (lecture seule,
    --    ne crée pas la file).
    SELECT * INTO v_queue
    FROM public.queues
    WHERE service_id = p_service_id
      AND queue_date = (NOW() AT TIME ZONE v_establishment.timezone)::DATE;

    -- 4. Compter les tickets waiting.
    IF v_queue.id IS NULL THEN
        v_waiting_count := 0;
    ELSE
        SELECT count(*) INTO v_waiting_count
        FROM public.tickets
        WHERE queue_id = v_queue.id
          AND status = 'waiting';
    END IF;

    -- 5. Compter les guichets actifs.
    SELECT count(*) INTO v_active_counters
    FROM public.service_counters sc
    JOIN public.counters c ON c.id = sc.counter_id
    WHERE sc.service_id = p_service_id
      AND sc.is_active = true
      AND c.is_active = true;

    -- 6. Calculer le temps estimé.
    IF v_active_counters = 0 THEN
        v_estimated_minutes := NULL;
    ELSE
        v_estimated_minutes := ROUND(
            (v_waiting_count * v_service.average_service_duration_minutes)::NUMERIC
            / v_active_counters
        )::INTEGER;
    END IF;

    -- 7. Retourner le JSONB.
    RETURN jsonb_build_object(
        'service_id', v_service.id,
        'service_name', v_service.name,
        'waiting_count', v_waiting_count,
        'active_counters', v_active_counters,
        'estimated_wait_minutes', v_estimated_minutes,
        'queue_status', COALESCE(v_queue.status::TEXT, 'not_created')
    );
END;
$$;

-- Accessible à anon + authenticated (page publique).
REVOKE EXECUTE ON FUNCTION public.get_service_wait_time(UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_service_wait_time(UUID) TO anon;
GRANT EXECUTE ON FUNCTION public.get_service_wait_time(UUID) TO authenticated;