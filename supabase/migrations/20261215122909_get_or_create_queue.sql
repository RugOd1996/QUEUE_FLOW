-- =====================================================
-- QUEUEFLOW
-- MIGRATION 007 : FILE QUOTIDIENNE (get_or_create_queue)
-- =====================================================
--
-- Objectif :
-- Fournir une fonction qui retourne la file quotidienne
-- d'un service pour la date locale de l'établissement,
-- en la créant si elle n'existe pas encore.
--
-- C'est le cœur du moteur de files d'attente.
-- La fonction doit être SÛRE EN CAS DE CONCURRENCE :
-- deux appels simultanés pour le même service le
-- même jour ne doivent créer qu'UNE SEULE file.
--
-- Technique utilisée :
--   INSERT ... ON CONFLICT (service_id, queue_date)
--   DO UPDATE SET last_ticket_number = public.queues.last_ticket_number
--   RETURNING *
--
-- Le DO UPDATE "neutre" force PostgreSQL à retourner
-- la ligne dans tous les cas :
--   - Si la file n'existait pas : INSERT + RETURNING.
--   - Si la file existait déjà : le conflit est
--     détecté, le DO UPDATE s'exécute (sans changer
--     last_ticket_number), et RETURNING retourne
--     la ligne existante.
--
-- La contrainte unique_daily_service_queue
-- (migration 001) garantit qu'il ne peut exister
-- qu'une seule file par (service_id, queue_date).
--
-- Note sur updated_at :
-- Le trigger set_queues_updated_at sera déclenché
-- à chaque appel réussi (création ou conflit), ce
-- qui met à jour updated_at même si la file n'a
-- pas réellement changé. C'est un compromis accepté
-- pour le MVP : updated_at reflète la dernière
-- "interaction" avec la file, pas seulement les
-- modifications de statut. Une amélioration future
-- pourra raffiner le trigger si nécessaire.
-- =====================================================


-- =====================================================
-- SECTION 1 : FONCTION get_or_create_queue()
-- =====================================================
--
-- Signature :
--   get_or_create_queue(p_service_id UUID)
--     RETURNS public.queues
--
-- Vérifications :
--   1. L'appelant est authentifié (auth.uid() non NULL).
--   2. Le service existe.
--   3. Le service est actif (is_active = true).
--   4. L'établissement est approuvé (status = 'approved').
--
-- Calcul de la date :
--   (NOW() AT TIME ZONE v_timezone)::DATE
--   où v_timezone est le fuseau horaire de
--   l'établissement (ex. 'Africa/Bujumbura').
--
-- Création :
--   - status = 'open' (valeur par défaut de la table).
--   - last_ticket_number = 0 (valeur par défaut).
--
-- Comportement sur file existante :
--   - Retournée TELLE QUELLE, sans modification
--     de statut. Si la file est 'suspended' ou
--     'closed', elle reste 'suspended' ou 'closed'.
--     C'est take_ticket() (Phase 7) qui refusera
--     la réservation si le statut n'est pas 'open'.
-- =====================================================

CREATE OR REPLACE FUNCTION public.get_or_create_queue(
    p_service_id UUID
)
RETURNS public.queues
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
    v_user_id UUID;
    v_establishment_id UUID;
    v_establishment_timezone TEXT;
    v_service_is_active BOOLEAN;
    v_establishment_status public.establishment_status;
    v_local_date DATE;
    v_queue public.queues;
BEGIN
    -- 1. Vérifier l'authentification.
    v_user_id := auth.uid();

    IF v_user_id IS NULL THEN
        RAISE EXCEPTION 'Authentication required'
            USING ERRCODE = '28000';
    END IF;

    -- 2. Récupérer le service, l'établissement et les
    --    informations nécessaires en une seule requête.
    SELECT
        s.establishment_id,
        s.is_active,
        e.timezone,
        e.status
    INTO
        v_establishment_id,
        v_service_is_active,
        v_establishment_timezone,
        v_establishment_status
    FROM public.services s
    JOIN public.establishments e
      ON e.id = s.establishment_id
    WHERE s.id = p_service_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Service not found'
            USING ERRCODE = 'P0002';
    END IF;

    -- 3. Vérifier que le service est actif.
    IF NOT v_service_is_active THEN
        RAISE EXCEPTION 'Service is not active'
            USING ERRCODE = '22023';
    END IF;

    -- 4. Vérifier que l'établissement est approuvé.
    IF v_establishment_status <> 'approved' THEN
        RAISE EXCEPTION 'Establishment is not approved'
            USING ERRCODE = '42501';
    END IF;

    -- 5. Calculer la date locale de l'établissement.
    --    NOW() est en UTC (TIMESTAMPTZ).
    --    AT TIME ZONE convertit vers l'heure locale.
    --    ::DATE extrait la date.
    v_local_date := (NOW() AT TIME ZONE v_establishment_timezone)::DATE;

    -- 6. Get-or-create atomique.
    --    Si la file n'existe pas : INSERT.
    --    Si elle existe : DO UPDATE neutre (ne change
    --    rien) mais RETURNING retourne la ligne.
    INSERT INTO public.queues (
        establishment_id,
        service_id,
        queue_date
    ) VALUES (
        v_establishment_id,
        p_service_id,
        v_local_date
    )
    ON CONFLICT (service_id, queue_date)
    DO UPDATE SET last_ticket_number = public.queues.last_ticket_number
    RETURNING * INTO v_queue;

    RETURN v_queue;
END;
$$;


-- =====================================================
-- SECTION 2 : PERMISSIONS
-- =====================================================
--
-- get_or_create_queue() est appelable par tout
-- utilisateur authentifié (client remote ou agent
-- walk-in). Elle ne vérifie pas de rôle particulier
-- car "consulter la file du jour" est une opération
-- publique au sens métier.
--
-- Rappel : REVOKE FROM PUBLIC ET FROM anon
-- (Supabase accorde par défaut EXECUTE à anon).
-- =====================================================

REVOKE EXECUTE ON FUNCTION public.get_or_create_queue(
    UUID
) FROM PUBLIC;
REVOKE EXECUTE ON FUNCTION public.get_or_create_queue(
    UUID
) FROM anon;
GRANT EXECUTE ON FUNCTION public.get_or_create_queue(
    UUID
) TO authenticated;