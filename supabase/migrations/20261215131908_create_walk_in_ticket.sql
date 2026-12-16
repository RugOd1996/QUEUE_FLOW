-- =====================================================
-- QUEUEFLOW
-- MIGRATION 009 : create_walk_in_ticket()
-- =====================================================
--
-- Objectif :
-- Permettre à un agent (owner, manager ou agent)
-- de créer un ticket pour une personne physiquement
-- présente dans l'établissement.
--
-- Différences avec take_ticket() :
--   - Rôle requis : owner, manager ou agent.
--   - user_id = NULL (contrainte walk_in_without_user).
--   - created_by = auth.uid() (traçabilité).
--   - customer_name / customer_phone optionnels.
--   - Pas de contrainte "un seul actif" (pas de user_id).
--
-- L'agent est identifié via memberships et
-- assert_establishment_role() vérifie son rôle
-- ET le statut approved de l'établissement.
-- =====================================================

CREATE OR REPLACE FUNCTION public.create_walk_in_ticket(
    p_service_id UUID,
    p_customer_name TEXT DEFAULT NULL,
    p_customer_phone TEXT DEFAULT NULL
)
RETURNS public.tickets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_establishment_id UUID;
    v_queue public.queues;
    v_ticket_number BIGINT;
    v_ticket public.tickets;
BEGIN
    -- 1. Vérifier l'authentification.
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Récupérer l'établissement du service.
    SELECT establishment_id INTO v_establishment_id
    FROM public.services
    WHERE id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Vérifier rôle (owner, manager ou agent)
    --    + établissement approved.
    PERFORM public.assert_establishment_role(
        v_establishment_id,
        ARRAY['owner', 'manager', 'agent']::public.membership_role[]
    );

    -- 4. Obtenir (ou créer) la file du jour.
    v_queue := public.get_or_create_queue(p_service_id);

    -- 5. Vérifier que la file accepte des tickets.
    IF v_queue.status <> 'open' THEN
        RAISE EXCEPTION 'Queue is not open (status: %)', v_queue.status
            USING ERRCODE = '22023';
    END IF;

    -- 6. Incrémenter le compteur atomiquement.
    UPDATE public.queues
    SET last_ticket_number = last_ticket_number + 1
    WHERE id = v_queue.id
    RETURNING last_ticket_number INTO v_ticket_number;

    -- 7. Insérer le ticket walk_in.
    INSERT INTO public.tickets (
        establishment_id,
        queue_id,
        service_id,
        user_id,
        created_by,
        ticket_number,
        source,
        status,
        customer_name,
        customer_phone
    ) VALUES (
        v_queue.establishment_id,
        v_queue.id,
        p_service_id,
        NULL,
        v_user_id,
        v_ticket_number,
        'walk_in',
        'waiting',
        NULLIF(trim(p_customer_name), ''),
        NULLIF(trim(p_customer_phone), '')
    )
    RETURNING * INTO v_ticket;

    RETURN v_ticket;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.create_walk_in_ticket(UUID, TEXT, TEXT) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.create_walk_in_ticket(UUID, TEXT, TEXT) FROM anon;
GRANT EXECUTE ON FUNCTION public.create_walk_in_ticket(UUID, TEXT, TEXT) TO authenticated;