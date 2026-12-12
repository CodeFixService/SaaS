-- ---------------------------------------------------------------------
-- G205 c ⭐ RESEÑAS EN GOOGLE (módulo 'resenas'; une Barbería G53 + BiciTaller G74c · UI: nucleo/resenas.js = CFX_RESENAS).
--   El dueño pega el link de Google (Maps → tu negocio → Pedir reseñas). Se puede guardar siempre (para no perderlo),
--   pero al cliente feliz (4-5 ★) solo se le muestra si el negocio tiene el módulo.
--   negocio = cfx_negocio_cuenta(cuenta) (la cuenta del dueño en todas las apps).
--   Gancho opcional de la app (to_regprocedure): cfx_resenas_app(negocio uuid) → text = el link viejo guardado en la tabla de la app
--   (Barbería: barberias.google_resenas · BiciTaller: talleres.google_resenas). Así los links de antes se siguen viendo aunque
--   la copia (insert … on conflict do nothing, en el instalar de cada app) no haya corrido. Una fila con link '' = el dueño lo borró.
-- ---------------------------------------------------------------------
create table if not exists public.cfx_resenas (
  negocio uuid primary key,
  link text not null default '' check (link = '' or (link ~ '^https://[^ <>"]+$' and length(link) <= 300)),
  actualizado timestamptz not null default now()
);
alter table public.cfx_resenas enable row level security;
revoke all on public.cfx_resenas from anon, authenticated;

-- El link guardado del negocio (sin mirar el módulo): el del núcleo y, si no hay fila, el viejo de la app.
create or replace function public._cfx_resenas_de(p_negocio uuid) returns text
language plpgsql stable security definer set search_path = '' as $$
declare l text;
begin
  if p_negocio is null then return null; end if;
  select r.link into l from public.cfx_resenas r where r.negocio = p_negocio;
  if found then return nullif(l, ''); end if;
  if to_regprocedure('public.cfx_resenas_app(uuid)') is not null then
    execute 'select public.cfx_resenas_app($1)' into l using p_negocio;
    if coalesce(l, '') ~ '^https://[^ <>"]+$' then return left(l, 300); end if;
  end if;
  return null;
end $$;

-- Público: el link para pedir la reseña (null si no hay o el módulo está apagado).
create or replace function public.cfx_resenas_link(p_negocio uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when public.cfx_modulo_de('resenas', p_negocio) then public._cfx_resenas_de(p_negocio) end
$$;

-- Guardar (lo usan la pantalla del núcleo y las funciones viejas de cada app). '' o null = borrar.
create or replace function public._cfx_resenas_poner(p_negocio uuid, p_link text) returns text
language plpgsql security definer set search_path = '' as $$
declare l text := coalesce(nullif(trim(coalesce(p_link, '')), ''), '');
begin
  if p_negocio is null then return null; end if;
  if l <> '' and l !~ '^https://[^ <>"]+$' then raise exception 'El link de Google debe empezar con https://'; end if;
  l := left(l, 300);
  insert into public.cfx_resenas (negocio, link) values (p_negocio, l)
  on conflict (negocio) do update set link = excluded.link, actualizado = now();
  return nullif(l, '');
end $$;

-- Dueño: estado para pintar la pantalla ⭐.
create or replace function public.cfx_resenas_estado() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid());
begin
  if auth.uid() is null or n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then return jsonb_build_object('dueno', false); end if;
  return jsonb_build_object('dueno', true, 'activo', public.cfx_modulo_de('resenas', n), 'link', public._cfx_resenas_de(n));
end $$;

-- Dueño: guardar el link (se puede aunque el módulo esté apagado, para no perderlo).
create or replace function public.cfx_resenas_guardar(p_link text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n uuid := public.cfx_negocio_cuenta(auth.uid()); l text;
begin
  if auth.uid() is null or n is null or public.cfx_negocio_dueno(n) is distinct from auth.uid() then raise exception 'Solo el dueño'; end if;
  l := public._cfx_resenas_poner(n, p_link);
  return jsonb_build_object('ok', true, 'link', l);
end $$;

revoke all on function public._cfx_resenas_de(uuid), public._cfx_resenas_poner(uuid, text) from public, anon, authenticated;
revoke all on function public.cfx_resenas_link(uuid), public.cfx_resenas_estado(), public.cfx_resenas_guardar(text) from public, anon;
grant execute on function public.cfx_resenas_link(uuid) to anon, authenticated;
grant execute on function public.cfx_resenas_estado(), public.cfx_resenas_guardar(text) to authenticated;
do $$ begin
  if to_regprocedure('public.cfx_resenas_app(uuid)') is not null then
    revoke all on function public.cfx_resenas_app(uuid) from public, anon, authenticated;
  end if;
end $$;
