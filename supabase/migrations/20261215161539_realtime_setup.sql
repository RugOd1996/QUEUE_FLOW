-- =====================================================
-- QUEUEFLOW
-- MIGRATION 019 : Realtime
-- =====================================================
--
-- Objectif :
-- Ajouter les tables queues et tickets à la
-- publication supabase_realtime pour que Flutter
-- reçoive les changements en temps réel.
--
-- Realtime respecte RLS : un client ne reçoit que
-- les événements des lignes qu'il peut lire via
-- les politiques SELECT.
--
-- Tables ajoutées :
--   - queues  (last_ticket_number, status)
--   - tickets (status, counter_id, etc.)
--
-- Tables NON ajoutées (changent rarement) :
--   - establishments, services, counters,
--     service_counters, memberships, profiles,
--     platform_admins.
--
-- REPLICA IDENTITY :
-- Par défaut (DEFAULT) = clé primaire. Suffisant
-- pour le MVP car on ne supprime jamais de tickets
-- ni de queues. Les UPDATE diffusent l'ancienne
-- et la nouvelle ligne via la PK.
-- =====================================================


-- =====================================================
-- SECTION 1 : Ajout des tables à la publication
-- =====================================================
--
-- La publication supabase_realtime existe par
-- défaut dans Supabase. On utilise un bloc DO
-- pour rendre l'ajout idempotent (ALTER PUBLICATION
-- ADD TABLE échoue si la table est déjà présente).
-- =====================================================

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = 'queues'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.queues;
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = 'tickets'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.tickets;
    END IF;
END $$;