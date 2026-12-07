-- Execute uma vez no SQL Editor do seu projeto Supabase.
-- Nenhuma criatura é inserida. Cada conta começa com coleção vazia.
create table if not exists public.animals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  card jsonb not null,
  image text not null,
  created_at timestamptz not null default now(),
  constraint animal_image_valid check (length(image) <= 1000000 and image ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/]+={0,2}$'),
  constraint animal_card_valid check (
    jsonb_typeof(card) = 'object' and length(card::text) <= 8000
    and card ?& array['name','scientific','type','power','habitat','description','ability','confidence']
    and jsonb_typeof(card->'name') = 'string'
    and length(card->>'name') between 1 and 200
    and card->>'type' in ('agua','ar','terra','hibrido')
    and jsonb_typeof(card->'power') = 'number'
    and case when jsonb_typeof(card->'power') = 'number' then (card->>'power')::numeric between 1 and 50 and mod((card->>'power')::numeric,1)=0 else false end
  )
);
create index if not exists animals_owner_date on public.animals(user_id,created_at desc);
alter table public.animals enable row level security;
revoke all on public.animals from anon, authenticated;
grant select, insert, delete on public.animals to authenticated;
drop policy if exists "Ler animais próprios" on public.animals;
create policy "Ler animais próprios" on public.animals for select to authenticated using ((select auth.uid()) = user_id);
drop policy if exists "Registrar animais próprios" on public.animals;
create policy "Registrar animais próprios" on public.animals for insert to authenticated with check ((select auth.uid()) = user_id);
drop policy if exists "Excluir animais próprios" on public.animals;
create policy "Excluir animais próprios" on public.animals for delete to authenticated using ((select auth.uid()) = user_id);
