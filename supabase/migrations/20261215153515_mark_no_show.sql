-- =====================================================
-- QUEUEFLOW
-- MIGRATION 013 : mark_no_show()
-- =====================================================
--
-- Objectif :
-- Marquer un ticket 'called' comme 'no_show' après
-- expiration du délai de tolérance.
--
-- Règles :
--   - Seul un agent/manager/owner peut appeler.
--   - Le ticket doit être en statut 'called'.
--   - no_show_deadline doit être expiré
--     (no_show_deadline <= NOW()).
--
-- Note : le mécanisme de passage automatique
-- (cron / Edge Function) n'est pas implémenté
-- dans cette migration. La fonction est conçue
-- pour être appelée soit manuellement par un agent,
-- soit plus tard par un job planifié.
-- =====================================================

CREATE OR REPLACE FUNCTION public.mark_no_show(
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
BEGIN
    -- 1. Authentification.
    v_user_id := auth.uid();
    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Récupérer le ticket (verrouillage).
    SELECT * INTO v_ticket
    FROM public.tickets
    WHERE id = p_ticket_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Ticket not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Vérifier le statut.
    IF v_ticket.status <> 'called' THEN
        RAISE EXCEPTION 'Ticket must be in called status to mark no_show (current: %)', v_ticket.status
            USING ERRCODE = '22023';
    END IF;

    -- 4. Vérifier rôle + établissement approved.
    PERFORM public.assert_establishment_role(
        v_ticket.establishment_id,
        ARRAY['owner', 'manager', 'agent']::public.membership_role[]
    );

    -- 5. Vérifier que le délai de tolérance est expiré.
    IF v_ticket.no_show_deadline IS NULL OR v_ticket.no_show_deadline > NOW() THEN
        RAISE EXCEPTION 'Grace period has not expired yet'
            USING ERRCODE = '22023';
    END IF;

    -- 6. Marquer no_show.
    UPDATE public.tickets
    SET status = 'no_show',
        no_show_at = NOW()
    WHERE id = p_ticket_id
    RETURNING * INTO v_ticket;

    RETURN v_ticket;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.mark_no_show(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.mark_no_show(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.mark_no_show(UUID) TO authenticated;