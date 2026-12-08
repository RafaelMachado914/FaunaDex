-- Execute uma vez no SQL Editor do Supabase, ANTES do deploy 1.4.
-- Não remove nem altera os registros atuais. Se já houver duplicatas, a
-- criação do índice falha: escolha qual manter no catálogo e execute de novo.
begin;
create or replace function public.faunadex_species_key(value text)
returns text language sql immutable strict set search_path = '' as $$
  select case when split_part(key, ' ', 2) in ('sp','spp','cf','aff','indet','species') then null else key end
  from (select regexp_replace(substring(lower(btrim(value)) from '^[a-z]+[[:space:]]+[a-z]+(?:[[:space:]]|$)'), '[[:space:]]+', ' ', 'g') as raw) a
  cross join lateral (select btrim(raw) as key) b;
$$;
create unique index if not exists animals_owner_species_unique
  on public.animals (user_id, public.faunadex_species_key(card->>'scientific'));
-- Registros antigos sem espécie válida continuam disponíveis. Novos exigem espécie.
create or replace function public.faunadex_validate_species()
returns trigger language plpgsql set search_path = '' as $$
begin
  if public.faunadex_species_key(new.card->>'scientific') is null then
    raise exception 'Espécie científica inválida ou incerta' using errcode = '23514';
  end if;
  return new;
end;
$$;
drop trigger if exists faunadex_validate_species on public.animals;
create trigger faunadex_validate_species before insert or update of card on public.animals
for each row execute function public.faunadex_validate_species();
commit;
