DELETE FROM public.tickets WHERE establishment_id IN (SELECT id FROM public.establishments WHERE name='E1 RLS 017');
DELETE FROM public.queues WHERE establishment_id IN (SELECT id FROM public.establishments WHERE name='E1 RLS 017');
DELETE FROM public.service_counters WHERE establishment_id IN (SELECT id FROM public.establishments WHERE name='E1 RLS 017');
DELETE FROM public.services WHERE establishment_id IN (SELECT id FROM public.establishments WHERE name='E1 RLS 017');
DELETE FROM public.counters WHERE establishment_id IN (SELECT id FROM public.establishments WHERE name='E1 RLS 017');
DELETE FROM public.memberships WHERE establishment_id IN (SELECT id FROM public.establishments WHERE name='E1 RLS 017');
DELETE FROM public.establishments WHERE name='E1 RLS 017';
DELETE FROM public.platform_admins WHERE user_id='e0000000-0000-0000-0000-000000000001';
DELETE FROM auth.users WHERE id::text LIKE 'e0000000-0000-0000-0000-00000000000%';