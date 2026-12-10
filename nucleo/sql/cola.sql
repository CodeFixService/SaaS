
-- ---------------------------------------------------------------------
-- G199 📴 APPS SIN INTERNET · lado servidor de CFX_COLA (nucleo/cola.js). Igual en las 6 bases.
--   Lo anotado sin red se sube después y puede llegar 2 veces (se cortó la señal justo después de enviar, 2 pestañas…).
--   Cada escritura de la bandeja lleva op_id (uuid): cfx_ops guarda qué op_id ya se hizo y su resultado → el 2.º envío
--   devuelve el MISMO resultado sin volver a hacerlo (nunca duplica).
--   ▶ cfx_op(p_op_id, p_rpc, p_args): despachador único. Llama a public.<p_rpc>(p_args) COMO el usuario (security invoker:
--     mismos permisos y validaciones que llamarla directo) y anota el resultado en la misma transacción.
--     Así NINGUNA RPC de las apps cambia de firma: las apps viejas siguen igual y toda RPC queda idempotente vía la cola.
--     · Si la RPC falla (raise) → se deshace todo, incluido el op_id: el reintento vuelve a intentarlo.
--     · Si devuelve {error: …} (rechazo suave) → no se guarda el op_id: el reintento vuelve a intentarlo.
--     · Dos envíos simultáneos del mismo op_id: el 2.º espera al 1.º (llave primaria) y devuelve su resultado.
--   ▶ Para una RPC que prefiera recibir p_op_id ella misma: cfx_op_hecha(op_id) / cfx_op_guardar(op_id, rpc, resultado).
--   Se borran solos a los 45 días (la bandeja reintenta mucho antes).
-- ---------------------------------------------------------------------
create table if not exists public.cfx_ops (
  op_id uuid primary key,
  uid uuid,
  rpc text not null default '',
  resultado jsonb,
  creado timestamptz not null default now()
);
create index if not exists cfx_ops_creado on public.cfx_ops (creado);
alter table public.cfx_ops enable row level security;  -- sin policies: solo por las funciones de abajo
revoke all on public.cfx_ops from anon, authenticated;

-- Reserva el op_id. null = es nuevo (seguir) · jsonb {hecho: true, resultado} = ya se hizo (no repetir).
create or replace function public.cfx_op_tomar(p_op_id uuid, p_rpc text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.cfx_ops; n int;
begin
  if p_op_id is null then return null; end if;
  insert into public.cfx_ops (op_id, uid, rpc) values (p_op_id, auth.uid(), left(coalesce(p_rpc, ''), 80))
    on conflict (op_id) do nothing;
  get diagnostics n = row_count;
  if n = 1 then
    if random() < 0.01 then delete from public.cfx_ops where creado < now() - interval '45 days'; end if;
    return null;
  end if;
  select * into r from public.cfx_ops where op_id = p_op_id;
  -- Otro usuario no puede leer el resultado ajeno adivinando un op_id
  if r.uid is distinct from auth.uid() then return jsonb_build_object('hecho', true, 'resultado', jsonb_build_object('error', 'Operación repetida')); end if;
  return jsonb_build_object('hecho', true, 'resultado', r.resultado);
end $$;

create or replace function public.cfx_op_guardar(p_op_id uuid, p_rpc text, p_resultado jsonb)
returns void language plpgsql security definer set search_path = public as $$
begin
  if p_op_id is null then return; end if;
  -- {error} = rechazo suave: se suelta el op_id para que el reintento vuelva a probar
  if jsonb_typeof(p_resultado) = 'object' and p_resultado ? 'error' and p_resultado->>'error' is not null then
    delete from public.cfx_ops where op_id = p_op_id and uid is not distinct from auth.uid();
    return;
  end if;
  insert into public.cfx_ops (op_id, uid, rpc, resultado) values (p_op_id, auth.uid(), left(coalesce(p_rpc, ''), 80), p_resultado)
    on conflict (op_id) do update set resultado = excluded.resultado where public.cfx_ops.uid is not distinct from auth.uid();
end $$;

-- ¿Ya se hizo? (para RPC que reciben p_op_id directo): devuelve el resultado guardado o null.
create or replace function public.cfx_op_hecha(p_op_id uuid)
returns jsonb language sql stable security definer set search_path = public as $$
  select case when o.resultado is null then 'null'::jsonb else o.resultado end
    from public.cfx_ops o where o.op_id = p_op_id and o.uid is not distinct from auth.uid()
$$;

drop function if exists public.cfx_op(uuid, text, jsonb);
create function public.cfx_op(p_op_id uuid, p_rpc text, p_args jsonb default '{}')
returns jsonb language plpgsql security invoker set search_path = public as $$
declare
  ya jsonb; f record; partes text[] := '{}'; k text; t text; i int; sqlx text; res jsonb;
  claves text[];
begin
  if auth.uid() is null then return jsonb_build_object('error', 'Inicia sesión de nuevo'); end if;
  if p_rpc is null or p_rpc !~ '^[a-z_][a-z0-9_]{0,62}$' or p_rpc ~ '^(cfx_op|cfx_op_)' then
    raise exception 'cfx_op: RPC no válida (%)', coalesce(p_rpc, 'null') using errcode = 'P0001';
  end if;
  p_args := coalesce(p_args, '{}'::jsonb);
  if jsonb_typeof(p_args) <> 'object' then raise exception 'cfx_op: p_args debe ser un objeto' using errcode = '22023'; end if;
  select coalesce(array_agg(x), '{}') into claves from jsonb_object_keys(p_args) x;

  -- La función: public.<p_rpc> cuyos parámetros (con nombre) cubren las claves y que tiene todo lo obligatorio
  -- (mismo criterio que PostgREST; entre varias, la de menos parámetros).
  select p.oid, p.proretset, p.prorettype, p.proargtypes, p.pronargs, ent.nombres
    into f
    from pg_proc p join pg_namespace s on s.oid = p.pronamespace
    cross join lateral (
      select array_agg(u.n order by u.o) as nombres   -- solo los de entrada, en el orden de proargtypes
        from unnest(coalesce(p.proargnames, '{}'), coalesce(p.proargmodes::text[], array_fill('i'::text, array[cardinality(coalesce(p.proargnames, '{}'))])))
             with ordinality u(n, m, o)
       where u.m in ('i', 'b', 'v')) ent
   where s.nspname = 'public' and p.proname = p_rpc and p.prokind = 'f' and (p.proargnames is not null or p.pronargs = 0)
     and claves <@ coalesce(ent.nombres, '{}')
     and not exists (select 1 from generate_series(1, p.pronargs - p.pronargdefaults) g
                      where not (ent.nombres[g] = any (claves)))
   order by p.pronargs limit 1;
  if f.oid is null then
    raise exception 'cfx_op: no existe public.%(%)', p_rpc, array_to_string(claves, ', ') using errcode = 'P0001';
  end if;

  ya := public.cfx_op_tomar(p_op_id, p_rpc);
  if ya is not null then return ya->'resultado'; end if;

  for i in 1 .. f.pronargs loop
    k := f.nombres[i];
    continue when k is null;
    continue when not (k = any (claves));
    t := format_type(f.proargtypes[i - 1], null);
    if t in ('jsonb', 'json') then
      partes := partes || format('%I => ($1->%L)::%s', k, k, t);
    elsif t like '%[]' then
      partes := partes || format('%I => (case when jsonb_typeof($1->%L) = ''array'' then array(select jsonb_array_elements_text($1->%L)) end)::%s', k, k, k, t);
    else
      partes := partes || format('%I => ($1->>%L)::%s', k, k, t);
    end if;
  end loop;

  sqlx := format('public.%I(%s)', p_rpc, array_to_string(partes, ', '));
  if f.prorettype = 'void'::regtype then
    execute 'select ' || sqlx || '::text' using p_args;  -- void: igual que PostgREST (null)
    res := 'null'::jsonb;
  elsif f.proretset then
    execute format('select coalesce(jsonb_agg(to_jsonb(x)), ''[]'') from %s x', sqlx) into res using p_args;
  else
    execute format('select to_jsonb(x) from %s x', sqlx) into res using p_args;
  end if;

  perform public.cfx_op_guardar(p_op_id, p_rpc, coalesce(res, 'null'::jsonb));
  return res;
end $$;

revoke all on function public.cfx_op_tomar(uuid, text) from public, anon;
revoke all on function public.cfx_op_guardar(uuid, text, jsonb) from public, anon;
revoke all on function public.cfx_op_hecha(uuid) from public, anon;
revoke all on function public.cfx_op(uuid, text, jsonb) from public, anon;
grant execute on function public.cfx_op_tomar(uuid, text) to authenticated;
grant execute on function public.cfx_op_guardar(uuid, text, jsonb) to authenticated;
grant execute on function public.cfx_op_hecha(uuid) to authenticated;
grant execute on function public.cfx_op(uuid, text, jsonb) to authenticated;
