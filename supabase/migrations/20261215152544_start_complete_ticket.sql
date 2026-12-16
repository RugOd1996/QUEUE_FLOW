-- =====================================================
-- QUEUEFLOW
-- MIGRATION 011 : start_ticket() + complete_ticket()
-- =====================================================
--
-- Objectif :
-- Gérer les transitions du cycle de vie du ticket :
--   - called -> serving   (start_ticket)
--   - serving -> completed (complete_ticket)
--
-- start_ticket() :
--   Passe un ticket 'called' en 'serving' et
--   renseigne started_at. Peut être appelé par
--   n'importe quel agent/manager/owner de
--   l'établissement (pas nécessairement celui
--   qui a appelé le ticket).
--
-- complete_ticket() :
--   Passe un ticket 'serving' en 'completed' et
--   renseigne completed_at. Même règle de rôle.
-- =====================================================

CREATE OR REPLACE FUNCTION public.start_ticket(
    p_ticket_id UUID
)
RETURNS public.tickets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_ticket public.tickets;
    v_establishment_id UUID;
BEGIN
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    SELECT * INTO v_ticket FROM public.tickets WHERE id = p_ticket_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ticket not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_ticket.status <> 'called' THEN
        RAISE EXCEPTION 'Ticket must be in called status to start (current: %)', v_ticket.status
            USING ERRCODE = '22023';
    END IF;

    v_establishment_id := v_ticket.establishment_id;

    PERFORM public.assert_establishment_role(
        v_establishment_id,
        ARRAY['owner', 'manager', 'agent']::public.membership_role[]
    );

    UPDATE public.tickets
    SET status = 'serving',
        started_at = NOW()
    WHERE id = p_ticket_id
    RETURNING * INTO v_ticket;

    RETURN v_ticket;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.start_ticket(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.start_ticket(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.start_ticket(UUID) TO authenticated;


CREATE OR REPLACE FUNCTION public.complete_ticket(
    p_ticket_id UUID
)
RETURNS public.tickets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_ticket public.tickets;
    v_establishment_id UUID;
BEGIN
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    SELECT * INTO v_ticket FROM public.tickets WHERE id = p_ticket_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ticket not found'
            USING ERRCODE = 'P0002';
    END IF;

    IF v_ticket.status <> 'serving' THEN
        RAISE EXCEPTION 'Ticket must be in serving status to complete (current: %)', v_ticket.status
            USING ERRCODE = '22023';
    END IF;

    v_establishment_id := v_ticket.establishment_id;

    PERFORM public.assert_establishment_role(
        v_establishment_id,
        ARRAY['owner', 'manager', 'agent']::public.membership_role[]
    );

    UPDATE public.tickets
    SET status = 'completed',
        completed_at = NOW()
    WHERE id = p_ticket_id
    RETURNING * INTO v_ticket;

    RETURN v_ticket;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.complete_ticket(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.complete_ticket(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.complete_ticket(UUID) TO authenticated;