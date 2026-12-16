-- =====================================================
-- QUEUEFLOW
-- MIGRATION 012 : cancel_ticket()
-- =====================================================
--
-- Objectif :
-- Annuler un ticket selon les règles métier.
--
-- Règles d'autorisation :
--   - Client propriétaire (user_id = auth.uid()) :
--       * waiting  -> autorisé
--       * called   -> autorisé
--       * serving  -> REFUSÉ (traitement commencé)
--       * terminal -> REFUSÉ
--   - Agent/manager/owner de l'établissement :
--       * waiting  -> autorisé
--       * called   -> autorisé
--       * serving  -> autorisé
--       * terminal -> REFUSÉ
--
-- Un ticket walk_in (user_id = NULL) ne peut être
-- annulé que par un agent.
--
-- Un ticket annulé devient terminal (cancelled).
-- =====================================================

CREATE OR REPLACE FUNCTION public.cancel_ticket(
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
    v_is_owner BOOLEAN;
    v_is_agent BOOLEAN;
BEGIN
    -- 1. Authentification.
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Récupérer le ticket (verrouillage pour éviter
    --    les transitions concurrentes).
    SELECT * INTO v_ticket
    FROM public.tickets
    WHERE id = p_ticket_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ticket not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Refuser si le ticket est déjà terminal.
    IF v_ticket.status IN ('completed', 'cancelled', 'no_show') THEN
        RAISE EXCEPTION 'Ticket is already in terminal status (%)', v_ticket.status
            USING ERRCODE = '22023';
    END IF;

    -- 4. Déterminer le mode d'autorisation.
    v_is_owner := (v_ticket.user_id IS NOT NULL AND v_ticket.user_id = v_user_id);

    -- Vérifier si l'appelant est agent/manager/owner
    -- de l'établissement.
    BEGIN
        PERFORM public.assert_establishment_role(
            v_ticket.establishment_id,
            ARRAY['owner', 'manager', 'agent']::public.membership_role[]
        );
        v_is_agent := TRUE;
    EXCEPTION WHEN OTHERS THEN
        v_is_agent := FALSE;
    END;

    -- 5. Vérifier qu'au moins un mode est autorisé.
    IF NOT v_is_owner AND NOT v_is_agent THEN
        RAISE EXCEPTION 'Insufficient permissions to cancel this ticket'
            USING ERRCODE = '42501';
    END IF;

    -- 6. Si seul le mode client est actif, vérifier
    --    que le statut permet l'annulation.
    IF v_is_owner AND NOT v_is_agent THEN
        IF v_ticket.status = 'serving' THEN
            RAISE EXCEPTION 'Client cannot cancel a ticket being served'
                USING ERRCODE = '22023';
        END IF;
    END IF;

    -- 7. Annuler le ticket.
    UPDATE public.tickets
    SET status = 'cancelled',
        cancelled_at = NOW()
    WHERE id = p_ticket_id
    RETURNING * INTO v_ticket;

    RETURN v_ticket;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.cancel_ticket(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.cancel_ticket(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.cancel_ticket(UUID) TO authenticated;