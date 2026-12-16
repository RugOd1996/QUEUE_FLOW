-- =====================================================
-- QUEUEFLOW
-- MIGRATION 008 : take_ticket()
-- =====================================================
--
-- Objectif :
-- Permettre à un utilisateur authentifié de réserver
-- un ticket remote dans un service.
--
-- Étapes :
--   1. Vérifier l'authentification.
--   2. Obtenir la file du jour via get_or_create_queue().
--   3. Vérifier que la file est 'open'.
--   4. Incrémenter last_ticket_number atomiquement.
--   5. Insérer le ticket (source='remote', status='waiting',
--      user_id=auth.uid()).
--
-- Concurrence :
--   L'UPDATE sur queues verrouille la ligne jusqu'au
--   COMMIT. Deux réservations simultanées ne peuvent
--   pas obtenir le même numéro.
--
-- Contrainte "un seul ticket actif par user et par file" :
--   Garantie par l'index unique partiel
--   unique_active_user_ticket (migration 001).
--   En cas de tentative de doublon, l'INSERT échoue
--   avec 23505, que Flutter interprète comme
--   "vous avez déjà un ticket actif dans cette file".
-- =====================================================

CREATE OR REPLACE FUNCTION public.take_ticket(
    p_service_id UUID
)
RETURNS public.tickets
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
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

    -- 2. Obtenir (ou créer) la file du jour.
    --    get_or_create_queue() vérifie déjà :
    --      - service existe
    --      - service actif
    --      - établissement approved
    v_queue := public.get_or_create_queue(p_service_id);

    -- 3. Vérifier que la file accepte des tickets.
    IF v_queue.status <> 'open' THEN
        RAISE EXCEPTION 'Queue is not open (status: %)', v_queue.status
            USING ERRCODE = '22023';
    END IF;

    -- 4. Incrémenter le compteur atomiquement.
    --    L'UPDATE verrouille la ligne jusqu'au COMMIT.
    UPDATE public.queues
    SET last_ticket_number = last_ticket_number + 1
    WHERE id = v_queue.id
    RETURNING last_ticket_number INTO v_ticket_number;

    -- 5. Insérer le ticket.
    INSERT INTO public.tickets (
        establishment_id,
        queue_id,
        service_id,
        user_id,
        ticket_number,
        source,
        status
    ) VALUES (
        v_queue.establishment_id,
        v_queue.id,
        p_service_id,
        v_user_id,
        v_ticket_number,
        'remote',
        'waiting'
    )
    RETURNING * INTO v_ticket;

    RETURN v_ticket;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.take_ticket(UUID) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.take_ticket(UUID) FROM anon;
GRANT EXECUTE ON FUNCTION public.take_ticket(UUID) TO authenticated;