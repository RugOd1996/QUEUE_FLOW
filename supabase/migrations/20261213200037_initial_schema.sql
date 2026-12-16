-- =====================================================
-- QUEUEFLOW
-- MIGRATION 001 : INITIAL DATABASE SCHEMA
-- =====================================================

-- =====================================================
-- SECTION 1 : ENUM TYPES
-- =====================================================

CREATE TYPE public.membership_role AS ENUM (
    'owner',
    'manager',
    'agent'
);

CREATE TYPE public.establishment_status AS ENUM (
    'pending',
    'approved',
    'rejected'
);

CREATE TYPE public.queue_status AS ENUM (
    'open',
    'suspended',
    'closed'
);

CREATE TYPE public.ticket_status AS ENUM (
    'waiting',
    'called',
    'serving',
    'completed',
    'cancelled',
    'no_show'
);

CREATE TYPE public.ticket_source AS ENUM (
    'remote',
    'walk_in'
);


-- =====================================================
-- SECTION 2 : PROFILES
-- Informations complémentaires des utilisateurs Auth
-- =====================================================

CREATE TABLE public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id)
        ON DELETE CASCADE,

    full_name TEXT,
    phone TEXT,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- =====================================================
-- SECTION 3 : ESTABLISHMENTS
-- Établissements inscrits sur QueueFlow
-- =====================================================

CREATE TABLE public.establishments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    name TEXT NOT NULL,
    description TEXT,
    category TEXT,
    address TEXT,

    latitude NUMERIC(9, 6),
    longitude NUMERIC(9, 6),

    logo_url TEXT,

    -- Fuseau horaire utilisé pour déterminer
    -- la journée locale de la file.
    timezone TEXT NOT NULL DEFAULT 'UTC',

    -- Statut de validation par la plateforme.
    status public.establishment_status
        NOT NULL DEFAULT 'pending',

    -- Activation ou désactivation de l'établissement.
    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    -- Délai par défaut avant de considérer
    -- un client comme absent.
    no_show_grace_period_minutes INTEGER
        NOT NULL DEFAULT 15
        CHECK (no_show_grace_period_minutes >= 0),

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT valid_latitude
        CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),

    CONSTRAINT valid_longitude
        CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180)
);


-- =====================================================
-- SECTION 4 : PLATFORM ADMINS
-- Administrateurs globaux de la plateforme
-- =====================================================

CREATE TABLE public.platform_admins (
    user_id UUID PRIMARY KEY
        REFERENCES public.profiles(id)
        ON DELETE CASCADE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);


-- =====================================================
-- SECTION 5 : MEMBERSHIPS
-- Utilisateurs et leurs rôles dans les établissements
-- =====================================================

CREATE TABLE public.memberships (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    user_id UUID NOT NULL
        REFERENCES public.profiles(id)
        ON DELETE CASCADE,

    establishment_id UUID NOT NULL
        REFERENCES public.establishments(id)
        ON DELETE RESTRICT,

    role public.membership_role NOT NULL,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- Un utilisateur ne possède qu'un rôle
    -- dans un établissement donné.
    CONSTRAINT unique_user_establishment
        UNIQUE (user_id, establishment_id)
);


-- =====================================================
-- SECTION 6 : SERVICES
-- Services proposés par les établissements
-- =====================================================

CREATE TABLE public.services (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    establishment_id UUID NOT NULL
        REFERENCES public.establishments(id)
        ON DELETE RESTRICT,

    name TEXT NOT NULL,
    description TEXT,

    average_service_duration_minutes INTEGER NOT NULL
        CHECK (average_service_duration_minutes > 0),

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- Clé composite nécessaire pour garantir
    -- la cohérence des relations entre établissements.
    CONSTRAINT unique_service_establishment
        UNIQUE (id, establishment_id),

    -- [AJOUT] Un établissement ne peut pas avoir
    -- deux services portant le même nom.
    CONSTRAINT unique_service_name_per_establishment
        UNIQUE (establishment_id, name)
);


-- =====================================================
-- SECTION 7 : COUNTERS
-- Guichets des établissements
-- =====================================================

CREATE TABLE public.counters (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    establishment_id UUID NOT NULL
        REFERENCES public.establishments(id)
        ON DELETE RESTRICT,

    name TEXT NOT NULL,

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- [AJOUT] Traçabilité des modifications.
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT unique_counter_establishment
        UNIQUE (id, establishment_id),

    -- [AJOUT] Un établissement ne peut pas avoir
    -- deux guichets portant le même nom.
    CONSTRAINT unique_counter_name_per_establishment
        UNIQUE (establishment_id, name)
);


-- =====================================================
-- SECTION 8 : SERVICE_COUNTERS
-- Relation plusieurs-à-plusieurs entre services
-- et guichets.
-- =====================================================

CREATE TABLE public.service_counters (
    establishment_id UUID NOT NULL,

    service_id UUID NOT NULL,
    counter_id UUID NOT NULL,

    PRIMARY KEY (service_id, counter_id),

    is_active BOOLEAN NOT NULL DEFAULT TRUE,

    -- [AJOUT] Traçabilité des modifications.
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_service_counters_service
        FOREIGN KEY (service_id, establishment_id)
        REFERENCES public.services(id, establishment_id)
        ON DELETE CASCADE,

    CONSTRAINT fk_service_counters_counter
        FOREIGN KEY (counter_id, establishment_id)
        REFERENCES public.counters(id, establishment_id)
        ON DELETE CASCADE,

    -- Cette contrainte UNIQUE ne sert PAS à garantir
    -- une règle métier (la PK (service_id, counter_id)
    -- le fait déjà).
    -- Elle existe uniquement pour être la cible
    -- de la clé étrangère composite définie dans
    -- public.tickets (fk_ticket_service_counter).
    -- PostgreSQL exige qu'une FK pointe vers une
    -- contrainte UNIQUE ou PRIMARY KEY.
    CONSTRAINT unique_service_counter_establishment
        UNIQUE (service_id, counter_id, establishment_id)
);


-- =====================================================
-- SECTION 9 : QUEUES
-- Une file quotidienne par service
-- =====================================================

CREATE TABLE public.queues (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    establishment_id UUID NOT NULL,
    service_id UUID NOT NULL,

    -- Date locale de la file.
    -- Elle sera calculée par le backend.
    queue_date DATE NOT NULL,

    -- Dernier numéro attribué.
    -- Mis à jour de manière transactionnelle
    -- par les fonctions PostgreSQL.
    last_ticket_number BIGINT NOT NULL DEFAULT 0
        CHECK (last_ticket_number >= 0),

    status public.queue_status NOT NULL DEFAULT 'open',

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- [AJOUT] Traçabilité des modifications de statut.
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_queue_service
    FOREIGN KEY (service_id, establishment_id)
    REFERENCES public.services(id, establishment_id)
    ON DELETE RESTRICT,

    -- Une seule file par service et par journée.
    CONSTRAINT unique_daily_service_queue
        UNIQUE (service_id, queue_date),

    -- Cette contrainte UNIQUE ne sert PAS à garantir
    -- une règle métier (unique_daily_service_queue
    -- le fait déjà).
    -- Elle existe uniquement pour être la cible
    -- de la clé étrangère composite définie dans
    -- public.tickets (fk_ticket_queue).
    CONSTRAINT unique_queue_service_establishment
        UNIQUE (id, service_id, establishment_id)
);


-- =====================================================
-- SECTION 10 : TICKETS
-- Réservations à distance et clients sur place
-- =====================================================

CREATE TABLE public.tickets (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),

    establishment_id UUID NOT NULL,
    queue_id UUID NOT NULL,
    service_id UUID NOT NULL,

    user_id UUID REFERENCES public.profiles(id)
        ON DELETE SET NULL,

    created_by UUID REFERENCES public.profiles(id)
        ON DELETE SET NULL,

    counter_id UUID,

    -- Aucun DEFAULT volontaire :
    -- le numéro est attribué par le backend.
    ticket_number BIGINT NOT NULL
        CHECK (ticket_number > 0),

    source public.ticket_source NOT NULL,

    status public.ticket_status NOT NULL DEFAULT 'waiting',

    -- Informations facultatives pour les clients
    -- présents physiquement.
    customer_name TEXT,
    customer_phone TEXT,

    -- Dates du cycle de vie du ticket.
    called_at TIMESTAMPTZ,
    no_show_deadline TIMESTAMPTZ,
    started_at TIMESTAMPTZ,
    completed_at TIMESTAMPTZ,
    cancelled_at TIMESTAMPTZ,
    no_show_at TIMESTAMPTZ,

    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),

    -- Le ticket doit appartenir à la file,
    -- au service et à l'établissement correspondants.
    CONSTRAINT fk_ticket_queue
        FOREIGN KEY (queue_id, service_id, establishment_id)
        REFERENCES public.queues(id, service_id, establishment_id)
        ON DELETE RESTRICT,

    -- Le guichet affecté doit être associé
    -- au service du ticket.
    CONSTRAINT fk_ticket_service_counter
        FOREIGN KEY (service_id, counter_id, establishment_id)
        REFERENCES public.service_counters(
            service_id,
            counter_id,
            establishment_id
        ),

    -- Un client présent physiquement n'est pas
    -- un utilisateur ayant réservé à distance.
    CONSTRAINT walk_in_without_user
        CHECK (source <> 'walk_in' OR user_id IS NULL),

    -- [AJOUT] Un ticket réservé à distance doit
    -- obligatoirement être rattaché à un compte
    -- utilisateur authentifié.
    CONSTRAINT remote_requires_user
        CHECK (source <> 'remote' OR user_id IS NOT NULL),

    -- Un ticket appelé ou en cours de traitement
    -- doit être affecté à un guichet.
    CONSTRAINT ticket_requires_counter
        CHECK (
            status NOT IN ('called', 'serving')
            OR counter_id IS NOT NULL
        ),

    -- Deux numéros identiques sont interdits
    -- dans une même file.
    CONSTRAINT unique_ticket_number
        UNIQUE (queue_id, ticket_number)
);


-- =====================================================
-- SECTION 11 : INDEXES
-- Accélération des recherches fréquentes
-- =====================================================

CREATE INDEX idx_memberships_establishment
    ON public.memberships(establishment_id);

CREATE INDEX idx_services_establishment
    ON public.services(establishment_id);

CREATE INDEX idx_counters_establishment
    ON public.counters(establishment_id);

CREATE INDEX idx_tickets_queue_status
    ON public.tickets(queue_id, status);

CREATE INDEX idx_tickets_user
    ON public.tickets(user_id, created_at DESC);

CREATE INDEX idx_tickets_counter
    ON public.tickets(counter_id, status);


-- =====================================================
-- SECTION 12 : BUSINESS INTEGRITY INDEXES
-- =====================================================

-- Un utilisateur ne peut avoir qu'un seul ticket
-- actif dans une même file.
CREATE UNIQUE INDEX unique_active_user_ticket
    ON public.tickets(queue_id, user_id)
    WHERE user_id IS NOT NULL
      AND status IN ('waiting', 'called', 'serving');

-- Un guichet ne peut traiter qu'un seul client
-- simultanément.
CREATE UNIQUE INDEX unique_serving_ticket_per_counter
    ON public.tickets(counter_id)
    WHERE counter_id IS NOT NULL
      AND status = 'serving';

-- [AJOUT] Un guichet ne peut avoir qu'un seul
-- ticket au statut 'called' à la fois.
-- L'agent doit démarrer, terminer, annuler ou
-- marquer absent le ticket appelé avant d'en
-- appeler un nouveau.
CREATE UNIQUE INDEX unique_called_ticket_per_counter
    ON public.tickets(counter_id)
    WHERE counter_id IS NOT NULL
      AND status = 'called';


-- =====================================================
-- SECTION 13 : UPDATED_AT TRIGGER
-- Mise à jour automatique des dates de modification
-- =====================================================

CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at = NOW();
    RETURN NEW;
END;
$$;

CREATE TRIGGER set_profiles_updated_at
BEFORE UPDATE ON public.profiles
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER set_establishments_updated_at
BEFORE UPDATE ON public.establishments
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER set_services_updated_at
BEFORE UPDATE ON public.services
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER set_tickets_updated_at
BEFORE UPDATE ON public.tickets
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

-- [AJOUT] Triggers pour les tables enrichies.
CREATE TRIGGER set_queues_updated_at
BEFORE UPDATE ON public.queues
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER set_counters_updated_at
BEFORE UPDATE ON public.counters
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();

CREATE TRIGGER set_service_counters_updated_at
BEFORE UPDATE ON public.service_counters
FOR EACH ROW
EXECUTE FUNCTION public.set_updated_at();


-- =====================================================
-- SECTION 14 : ROW LEVEL SECURITY
-- On ferme les accès directs tant que les politiques
-- détaillées ne sont pas définies.
-- =====================================================

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.establishments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.platform_admins ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.memberships ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.services ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.service_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.queues ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tickets ENABLE ROW LEVEL SECURITY;

-- Les politiques RLS seront créées dans
-- une migration de sécurité dédiée.