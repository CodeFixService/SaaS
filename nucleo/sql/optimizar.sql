-- ---------- ⚡ G200 · Optimizar (CM → Control → ⚡ Optimizar): liberar espacio en las 6 apps desde un solo lugar ----------
-- Genérico: detecta solo las tablas de avisos, registros y fotos de CADA app (por nombre de tabla y columnas), sin código propio por app.
-- 🛡️ Reglas: SOLO el administrador (los socios no) · el administrador y los socios son INMUNES (nunca se borran ni ellos ni sus datos) ·
-- primero se MIRA (cfx_opt_ver, solo lee) y después se HACE (cfx_opt_hacer; lo grave pide escribir la confirmación) ·
-- cada operación deja un registro chiquito en cfx_opt_historial (qué, cuántas filas, cuánto pesaban y en qué tablas).
-- Qué (p_que): avisos_version · avisos_comprobantes · avisos (todos) · registros (actividad, errores, cargas) ·
--   fotos (compactar: quita las fotos guardadas dentro de la base en filas de más de N días; la fila queda como registro liviano) ·
--   usuario (una cuenta y todo lo suyo) · vaciar (todas las cuentas y sus datos, menos las inmunes; la configuración queda).
create table if not exists public.cfx_opt_historial (
  id bigserial primary key, cuando timestamptz not null default now(), quien text not null default '', que text not null,
  dias int not null default 0, filas bigint not null default 0, bytes bigint not null default 0, detalle jsonb not null default '{}');
alter table public.cfx_opt_historial enable row level security;
revoke all on public.cfx_opt_historial from anon, authenticated;
insert into public.cfx_config (clave, valor) values ('optimizar', '{"activo": false, "hora": 4, "avisos_dias": 30, "registros_dias": 90, "fotos_dias": 180}')
on conflict (clave) do nothing;

-- Solo el administrador: el chequeo de admin de la app y además NO socio (el socio nunca borra, G90).
create or replace function public.cfx_opt_chk() returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform <CHK>;
  if to_regprocedure('public.cfx_es_socio()') is not null and public.cfx_es_socio() then raise exception 'Solo el administrador puede optimizar.'; end if;
end $$;

-- 🛡️ Cuentas inmunes: quien llama (ya pasó como admin) + el admin de la app (admin_email / admin_id, según la app) + rol admin en perfiles + socios.
create or replace function public.cfx_opt_inmunes() returns uuid[]
language plpgsql stable security definer set search_path = '' as $$
declare ids uuid[] := '{}'; em text[] := '{}'; ex text[]; ri uuid[]; x uuid; t text; f text; r record;
begin
  if auth.uid() is not null then ids := ids || auth.uid(); end if;
  if to_regprocedure('public.admin_email()') is not null then
    begin execute 'select lower(public.admin_email())' into t; if t is not null then em := em || t; end if; exception when others then null; end;
  end if;
  foreach f in array array['public.admin_id()', 'public._admin_id()', 'privado.admin_id()'] loop
    if to_regprocedure(f) is not null then
      begin execute 'select ' || f into x; if x is not null then ids := ids || x; end if; exception when others then null; end;
    end if;
  end loop;
  for r in select c.table_name tb, c.column_name k from information_schema.columns c
           where c.table_schema = 'public' and c.table_name in ('profiles', 'perfiles') and c.column_name in ('role', 'rol') loop
    begin
      execute format('select coalesce(array_agg(id), ''{}'') from public.%I where lower(%I::text) in (''admin'', ''super'', ''superadmin'', ''administrador'')', r.tb, r.k) into ri;
      ids := ids || ri;
    exception when others then null; end;
  end loop;
  if to_regclass('public.cfx_socios') is not null then
    execute 'select coalesce(array_agg(lower(email)), ''{}'') from public.cfx_socios' into ex;
    em := em || ex;
  end if;
  select ids || coalesce(array_agg(u.id), '{}') into ids from auth.users u where lower(u.email) = any(em);
  return (select coalesce(array_agg(distinct v), '{}') from unnest(ids) v where v is not null);
end $$;

-- Tablas de avisos de la app (campanita): notificaciones (CM, Billetera, BiciTaller, Estaciona) · notifications (Despega) · avisos (Barbería).
create or replace function public.cfx_opt_avisos_tablas() returns table(tabla text, titulo text, cuerpo text, fecha text)
language plpgsql stable security definer set search_path = '' as $$
declare r record;
begin
  for r in select c.oid, c.relname t from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'r' and c.relname in ('notificaciones', 'notifications', 'avisos') loop
    tabla := format('public.%I', r.t);
    titulo := (select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname in ('titulo', 'title') limit 1);
    cuerpo := coalesce((select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname in ('cuerpo', 'body') limit 1), titulo);
    fecha := (select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname in ('created_at', 'creado', 'send_at')
              order by array_position(array['created_at', 'creado', 'send_at'], a.attname::text) limit 1);
    if titulo is not null and fecha is not null then return next; end if;
  end loop;
end $$;

-- Tablas de registros (actividad, errores, cargas, intentos de clave) con su columna de fecha. cfx_salud y cfx_analisis NO (son estado, no historial).
create or replace function public.cfx_opt_registros_tablas() returns table(tabla text, fecha text)
language plpgsql stable security definer set search_path = '' as $$
declare r record; orden text[] := array['ultimo', 'creado', 'created_at', 'dia', 'updated_at', 'fecha', 'cuando'];
begin
  for r in select c.oid, n.nspname s, c.relname t from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname in ('public', 'privado') and c.relkind = 'r'
             and c.relname in ('cfx_registro', 'cfx_errores', 'cfx_cargas', 'cfx_login_fallos', 'auditoria', 'compartido_log') loop
    tabla := format('%I.%I', r.s, r.t);
    fecha := (select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname = any(orden)
              order by array_position(orden, a.attname::text) limit 1);
    if fecha is not null then return next; end if;
  end loop;
end $$;

-- Tablas que NUNCA se tocan al borrar cuentas (configuración, secretos, versiones, socios, este historial).
create or replace function public.cfx_opt_nunca() returns text[]
language sql immutable set search_path = '' as $$
  select array['cfx_config', 'config', 'app_settings', 'app_secrets', 'cfx_secretos', 'secreto', 'secretos', 'planes', 'textos', 'cfx_versiones',
    'actualizaciones', 'cfx_socios', 'cfx_cupones', 'cfx_brechas', 'cm_puentes', 'limites', 'cfx_opt_historial', 'cfx_salud', 'cfx_analisis']
$$;

-- Quita las fotos (texto "data:image…") de un JSON: en listas se sacan, en objetos quedan en null. Lo demás queda igual.
create or replace function public.cfx_opt_sin_fotos(j jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $$
declare r jsonb;
begin
  if j is null then return null; end if;
  case jsonb_typeof(j)
    when 'string' then return case when (j #>> '{}') like 'data:image%' then 'null'::jsonb else j end;
    when 'array' then
      select coalesce(jsonb_agg(public.cfx_opt_sin_fotos(e) order by o), '[]'::jsonb) into r
      from jsonb_array_elements(j) with ordinality x(e, o) where not (jsonb_typeof(e) = 'string' and (e #>> '{}') like 'data:image%');
      return r;
    when 'object' then
      select coalesce(jsonb_object_agg(k, public.cfx_opt_sin_fotos(v)), '{}'::jsonb) into r from jsonb_each(j) x(k, v);
      return r;
    else return j;
  end case;
end $$;

-- Borrar o contar filas de un SELECT/DELETE armado aquí mismo: devuelve {filas, bytes}. Siempre en tablas que este archivo eligió (nombres con %I).
create or replace function public.cfx_opt_filas(p_tabla text, p_cond text, p_borrar boolean, p_ids uuid[] default '{}', p_emails text[] default '{}') returns jsonb
language plpgsql security definer set search_path = '' as $$
declare n bigint; b bigint;
begin
  if p_borrar then
    execute format('with d as (delete from %s x where %s returning pg_column_size(x.*) z) select count(*), coalesce(sum(z), 0) from d', p_tabla, p_cond) into n, b using p_ids, p_emails;
  else
    execute format('select count(*), coalesce(sum(pg_column_size(x.*)), 0) from %s x where %s', p_tabla, p_cond) into n, b using p_ids, p_emails;
  end if;
  return jsonb_build_object('filas', n, 'bytes', b);
end $$;

-- Cuentas: barre todas las tablas de la app buscando columnas de cuenta (mismo criterio probado en L1).
-- p_modo 'usuario' → filas de esas cuentas · 'vaciar' → filas de cualquier cuenta que NO esté en p_ids (inmunes).
create or replace function public.cfx_opt_barrer(p_modo text, p_ids uuid[], p_emails text[], p_borrar boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; c record; cond text; res jsonb := '{}'; x jsonb; pasada int; total bigint; n bigint := 0; b bigint := 0;
  usr text := '^(owner_id|user_id|usuario|usuario_id|cuenta|negocio|negocio_id|cliente_id|invitado|invito|usada_por|created_by|quien|'
    || 'de|para|target_id|anulada_por|aprobada_por|creada_por|anulado_por|creado_por|enviado_por|revisado_por|ultimo_autor|objetivo)$';
  logs text[] := array['cfx_registro', 'cfx_errores', 'cfx_cargas', 'cfx_login_fallos', 'auditoria', 'compartido_log'];
begin
  for pasada in 1..(case when p_borrar then 4 else 1 end) loop
    total := 0;
    for r in select t.oid, s.nspname sch, t.relname tab from pg_class t join pg_namespace s on s.oid = t.relnamespace
             where s.nspname in ('public', 'privado') and t.relkind = 'r' and not t.relname = any(public.cfx_opt_nunca())
               and not (p_modo = 'vaciar' and t.relname = any(logs)) order by t.relname loop
      cond := null;
      for c in select a.attname, a.atttypid from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped
          and ((a.atttypid = 'uuid'::regtype and a.attname <> 'id' and (a.attname ~ usr or exists (select 1 from pg_constraint k
                 where k.conrelid = r.oid and k.contype = 'f' and a.attnum = any(k.conkey)
                   and k.confrelid in ('auth.users'::regclass, coalesce(to_regclass('public.profiles'), 0), coalesce(to_regclass('public.perfiles'), 0)))))
            or (a.atttypid = 'uuid'::regtype and a.attname = 'id' and r.tab in ('profiles', 'perfiles'))
            or (format_type(a.atttypid, null) in ('text', 'character varying', 'citext') and a.attname ~ '^(email|correo|email_directo|invitado_correo|usada_email|quien_email)$')) loop
        cond := coalesce(cond || ' or ', '') || case
          when p_modo = 'vaciar' and c.atttypid = 'uuid'::regtype then format('(x.%I is not null and x.%I <> all($1))', c.attname, c.attname)
          when p_modo = 'vaciar' then format('(coalesce(x.%I, '''') <> '''' and lower(x.%I) <> all($2))', c.attname, c.attname)
          when c.atttypid = 'uuid'::regtype then format('x.%I = any($1)', c.attname)
          else format('lower(x.%I) = any($2)', c.attname) end;
      end loop;
      if cond is null then continue; end if;
      begin
        x := public.cfx_opt_filas(format('%I.%I', r.sch, r.tab), cond, p_borrar, p_ids, p_emails);
        if (x ->> 'filas')::bigint > 0 then
          res := jsonb_set(res, array[r.sch || '.' || r.tab], to_jsonb(coalesce((res ->> (r.sch || '.' || r.tab))::bigint, 0) + (x ->> 'filas')::bigint));
          n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint; total := total + (x ->> 'filas')::bigint;
        end if;
      exception when others then
        -- Otra tabla aún la usa: se reintenta en la pasada siguiente (al final queda anotada con ⚠️).
        if not p_borrar or pasada = 4 then res := jsonb_set(res, array['⚠️ ' || r.tab], to_jsonb(left(sqlerrm, 80))); end if;
      end;
    end loop;
    exit when p_borrar and total = 0 and pasada > 1;
  end loop;
  return jsonb_build_object('filas', n, 'bytes', b, 'tablas', res);
end $$;

-- Fotos dentro de la base (texto "data:image…" o JSON con fotos) en filas de más de p_dias días. Por lotes (p_lote filas por tabla) para no pasar el tiempo límite.
create or replace function public.cfx_opt_fotos(p_dias int, p_borrar boolean, p_lote int default 300) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; c record; fecha text; cond text; sets text; mide text; ids tid[]; n bigint; b bigint; tn bigint := 0; tb bigint := 0; quedan bigint := 0; q bigint;
  res jsonb := '{}'; orden text[] := array['created_at', 'creado', 'creada', 'fecha', 'created', 'updated_at', 'actualizado'];
begin
  for r in select t.oid, s.nspname sch, t.relname tab from pg_class t join pg_namespace s on s.oid = t.relnamespace
           where s.nspname in ('public', 'privado') and t.relkind = 'r' and not t.relname = any(public.cfx_opt_nunca()) order by t.relname loop
    fecha := (select a.attname from pg_attribute a where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attname = any(orden)
              and format_type(a.atttypid, null) in ('timestamp with time zone', 'timestamp without time zone', 'date') order by array_position(orden, a.attname::text) limit 1);
    if fecha is null then continue; end if;
    cond := null; sets := null; mide := null;
    for c in select a.attname k, a.attnotnull nn, format_type(a.atttypid, null) ty from pg_attribute a
             where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped and a.attgenerated = ''
               and format_type(a.atttypid, null) in ('text', 'character varying', 'jsonb', 'json') loop
      if c.ty in ('jsonb', 'json') then
        cond := coalesce(cond || ' or ', '') || format('x.%I::text like ''%%"data:image%%''', c.k);
        sets := coalesce(sets || ', ', '') || format('%I = case when %I::text like ''%%"data:image%%'' then public.cfx_opt_sin_fotos(%I::jsonb)::%s else %I end', c.k, c.k, c.k, c.ty, c.k);
        mide := coalesce(mide || ' + ', '') || format('case when x.%I::text like ''%%"data:image%%'' then octet_length(x.%I::text) else 0 end', c.k, c.k);
      else
        cond := coalesce(cond || ' or ', '') || format('x.%I like ''data:image%%''', c.k);
        sets := coalesce(sets || ', ', '') || format('%I = case when %I like ''data:image%%'' then %s else %I end', c.k, c.k, case when c.nn then '''''' else 'null' end, c.k);
        mide := coalesce(mide || ' + ', '') || format('case when x.%I like ''data:image%%'' then octet_length(x.%I) else 0 end', c.k, c.k);
      end if;
    end loop;
    if cond is null then continue; end if;
    cond := format('x.%I < now() - make_interval(days => $1) and (%s)', fecha, cond);
    begin
      if p_borrar then
        execute format('select array_agg(ctid), count(*), coalesce(sum(z), 0) from (select x.ctid, (%s) z from %I.%I x where %s limit $2) y', mide, r.sch, r.tab, cond)
          into ids, n, b using greatest(p_dias, 0), greatest(coalesce(p_lote, 300), 1);
        if n > 0 then execute format('update %I.%I set %s where ctid = any($1)', r.sch, r.tab, sets) using ids; end if;
        execute format('select count(*) from %I.%I x where %s', r.sch, r.tab, cond) into q using greatest(p_dias, 0);
        quedan := quedan + q;
      else
        execute format('select count(*), coalesce(sum(%s), 0) from %I.%I x where %s', mide, r.sch, r.tab, cond) into n, b using greatest(p_dias, 0);
      end if;
      if n > 0 then res := jsonb_set(res, array[r.sch || '.' || r.tab], to_jsonb(n)); tn := tn + n; tb := tb + b; end if;
    exception when others then
      res := jsonb_set(res, array['⚠️ ' || r.tab], to_jsonb(left(sqlerrm, 80)));
    end;
  end loop;
  return jsonb_build_object('filas', tn, 'bytes', tb, 'tablas', res, 'quedan', quedan);
end $$;

-- Motor común (sin chequeo: lo llaman cfx_opt_ver / cfx_opt_hacer / cfx_opt_auto). p_borrar = false → solo cuenta (vista previa).
create or replace function public.cfx_opt_correr(p_que text, p_dias int, p_email text, p_borrar boolean, p_lote int default 300) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; x jsonb; res jsonb := '{}'; n bigint := 0; b bigint := 0; d int := greatest(coalesce(p_dias, 0), 0); filtro text;
  inm uuid[]; em text[]; u record; cuentas bigint := 0;
begin
  if p_que in ('avisos_version', 'avisos_comprobantes', 'avisos') then
    for r in select * from public.cfx_opt_avisos_tablas() loop
      filtro := case p_que
        when 'avisos_version' then format('(x.%I ilike ''%%nueva versi%%'')', r.titulo)
        when 'avisos_comprobantes' then format('(x.%I ilike ''%%comprobante%%'' or coalesce(x.%I, '''') ilike ''%%comprobante%%'')', r.titulo, r.cuerpo)
        else 'true' end || case when d > 0 then format(' and x.%I < now() - interval ''%s days''', r.fecha, d) else '' end;
      x := public.cfx_opt_filas(r.tabla, filtro, p_borrar);
      if (x ->> 'filas')::bigint > 0 then res := res || jsonb_build_object(r.tabla, (x ->> 'filas')::bigint); end if;
      n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    end loop;
  elsif p_que = 'registros' then
    for r in select * from public.cfx_opt_registros_tablas() loop
      x := public.cfx_opt_filas(r.tabla, case when d > 0 then format('x.%I < now() - interval ''%s days''', r.fecha, d) else 'true' end, p_borrar);
      if (x ->> 'filas')::bigint > 0 then res := res || jsonb_build_object(r.tabla, (x ->> 'filas')::bigint); end if;
      n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    end loop;
  elsif p_que = 'fotos' then
    return public.cfx_opt_fotos(d, p_borrar, p_lote);
  elsif p_que = 'usuario' then
    inm := public.cfx_opt_inmunes();
    select id, lower(email) email into u from auth.users where lower(email) = lower(trim(coalesce(p_email, ''))) limit 1;
    if u.id is null then raise exception 'No hay ninguna cuenta con ese correo en esta app.'; end if;
    if u.id = any(inm) then raise exception '🛡️ Esa cuenta es inmune (administrador o socio): no se borra.'; end if;
    x := public.cfx_opt_barrer('usuario', array[u.id], array[u.email], p_borrar);
    if p_borrar then delete from auth.users where id = u.id; end if;
    return x || jsonb_build_object('cuentas', 1);
  elsif p_que = 'vaciar' then
    if auth.uid() is null then raise exception 'Vaciar solo se hace a mano, con tu sesión de administrador.'; end if;
    if to_regclass('public.cm_puentes') is not null then raise exception 'El Centro de Mando no se vacía (ahí vive tu administración).'; end if;
    if to_regclass('public.base_contenido') is not null or to_regclass('public.guia_redes') is not null then raise exception 'Esta es la base de Cerebro: aquí no se vacía.'; end if;
    inm := public.cfx_opt_inmunes();
    if not auth.uid() = any(inm) then raise exception 'No pude asegurar tu cuenta como inmune: no borro nada.'; end if;
    select coalesce(array_agg(lower(email)), '{}') into em from auth.users where id = any(inm) and email is not null;
    select count(*) into cuentas from auth.users where not (id = any(inm));
    -- 1) Avisos y registros completos · 2) datos de todas las cuentas no inmunes · 3) las cuentas (correo y clave).
    x := public.cfx_opt_correr('avisos', 0, '', p_borrar); res := res || (x -> 'tablas'); n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    x := public.cfx_opt_correr('registros', 0, '', p_borrar); res := res || (x -> 'tablas'); n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    x := public.cfx_opt_barrer('vaciar', inm, em, p_borrar); res := res || (x -> 'tablas'); n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
    if p_borrar then delete from auth.users where not (id = any(inm)); end if;
    return jsonb_build_object('filas', n, 'bytes', b, 'tablas', res, 'cuentas', cuentas, 'inmunes', coalesce(array_length(inm, 1), 0));
  else
    raise exception 'Opción no válida';
  end if;
  return jsonb_build_object('filas', n, 'bytes', b, 'tablas', res);
end $$;

-- 👀 Vista previa (SOLO LEE): cuánto se borraría, en qué tablas y cuánto pesa. Para usuario devuelve también la cuenta encontrada.
create or replace function public.cfx_opt_ver(p_que text, p_dias int default 0, p_email text default '') returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cfx_opt_chk();
  return public.cfx_opt_correr(p_que, p_dias, p_email, false) || jsonb_build_object('que', p_que, 'dias', greatest(coalesce(p_dias, 0), 0),
    'base', pg_database_size(current_database()), 'inmunes', coalesce(array_length(public.cfx_opt_inmunes(), 1), 0));
end $$;

-- 🗑️ Hacerlo. Usuario: p_confirmar = el correo · Vaciar: p_confirmar = 'VACIAR'. Fotos va por lotes: el CM repite mientras 'quedan' > 0.
create or replace function public.cfx_opt_hacer(p_que text, p_dias int default 0, p_email text default '', p_confirmar text default '', p_lote int default 300) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare x jsonb; quien text;
begin
  perform public.cfx_opt_chk();
  if p_que = 'usuario' and lower(trim(coalesce(p_confirmar, ''))) <> lower(trim(coalesce(p_email, ''))) then raise exception 'Escribe el correo de la cuenta para confirmar.'; end if;
  if p_que = 'vaciar' and upper(trim(coalesce(p_confirmar, ''))) <> 'VACIAR' then raise exception 'Escribe VACIAR para confirmar.'; end if;
  x := public.cfx_opt_correr(p_que, p_dias, p_email, true, least(greatest(coalesce(p_lote, 300), 1), 2000));
  quien := coalesce((select email from auth.users where id = auth.uid()), '');
  if (x ->> 'filas')::bigint > 0 or p_que in ('usuario', 'vaciar') then
    insert into public.cfx_opt_historial (quien, que, dias, filas, bytes, detalle)
    values (quien, p_que || case when p_que = 'usuario' then ': ' || lower(trim(p_email)) else '' end, greatest(coalesce(p_dias, 0), 0),
            (x ->> 'filas')::bigint, (x ->> 'bytes')::bigint, coalesce(x -> 'tablas', '{}'));
    delete from public.cfx_opt_historial where id < (select min(id) from (select id from public.cfx_opt_historial order by id desc limit 500) k);
    perform public.cfx_anotar('optimizar', left(p_que || ': ' || (x ->> 'filas') || ' filas · ' || pg_size_pretty((x ->> 'bytes')::bigint), 200));
  end if;
  return x;
end $$;

-- 📏 Peso de la app (rápido, solo lee): base, tablas más pesadas, avisos, registros, cuentas, inmunes y Storage.
create or replace function public.cfx_opt_peso() returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r record; av bigint := 0; rg bigint := 0; k bigint; st bigint := 0; top jsonb;
begin
  perform public.cfx_opt_chk();
  for r in select * from public.cfx_opt_avisos_tablas() loop execute format('select count(*) from %s', r.tabla) into k; av := av + k; end loop;
  for r in select * from public.cfx_opt_registros_tablas() loop execute format('select count(*) from %s', r.tabla) into k; rg := rg + k; end loop;
  select coalesce(jsonb_agg(jsonb_build_object('tabla', t, 'bytes', z, 'filas', greatest(f, 0)) order by z desc), '[]') into top from (
    select n.nspname || '.' || c.relname t, pg_total_relation_size(c.oid) z, c.reltuples::bigint f from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where c.relkind = 'r' and n.nspname in ('public', 'privado') order by 2 desc limit 8) q;
  if to_regclass('storage.objects') is not null then
    begin execute 'select coalesce(sum((metadata->>''size'')::bigint), 0) from storage.objects' into st; exception when others then st := 0; end;
  end if;
  return jsonb_build_object('base', pg_database_size(current_database()), 'tablas', top, 'avisos', av, 'registros', rg,
    'cuentas', (select count(*) from auth.users), 'inmunes', coalesce(array_length(public.cfx_opt_inmunes(), 1), 0), 'storage', st,
    'ultima', (select max(cuando) from public.cfx_opt_historial));
end $$;

-- 🗃️ Lo que ya se optimizó (el registro chiquito).
create or replace function public.cfx_opt_historial_ver(p_n int default 30) returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cfx_opt_chk();
  return coalesce((select jsonb_agg(to_jsonb(h) order by h.id desc) from (select * from public.cfx_opt_historial order by id desc limit least(greatest(coalesce(p_n, 30), 1), 200)) h), '[]');
end $$;

-- 🌙 Automático: { activo, hora (0-23, Chile), avisos_dias, registros_dias, fotos_dias } (0 = esa parte no se hace sola). Nunca borra cuentas.
create or replace function public.cfx_opt_config_ver() returns jsonb
language plpgsql security definer set search_path = '' as $$
begin
  perform public.cfx_opt_chk();
  return coalesce((select valor from public.cfx_config where clave = 'optimizar'), '{}') ||
    jsonb_build_object('ultima', (select cuando from public.cfx_salud where clave = 'optimizar'), 'ultima_filas', (select valor -> 'filas' from public.cfx_salud where clave = 'optimizar'));
end $$;
create or replace function public.cfx_opt_config_guardar(p jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v jsonb;
begin
  perform public.cfx_opt_chk();
  v := jsonb_build_object('activo', coalesce((p ->> 'activo')::boolean, false),
    'hora', least(greatest(coalesce((p ->> 'hora')::int, 4), 0), 23),
    'avisos_dias', least(greatest(coalesce((p ->> 'avisos_dias')::int, 30), 0), 3650),
    'registros_dias', least(greatest(coalesce((p ->> 'registros_dias')::int, 90), 0), 3650),
    'fotos_dias', least(greatest(coalesce((p ->> 'fotos_dias')::int, 180), 0), 3650));
  insert into public.cfx_config (clave, valor) values ('optimizar', v) on conflict (clave) do update set valor = excluded.valor;
  perform public.cfx_anotar('optimizar', 'automático ' || case when (v ->> 'activo')::boolean then 'prendido · ' || (v ->> 'hora') || ':00' else 'apagado' end);
  return public.cfx_opt_config_ver();
end $$;

-- Corre cada hora (pg_cron 'cfx-optimizar'); trabaja solo a la hora elegida (hora de Chile, cambia sola en verano/invierno) y 1 vez al día.
create or replace function public.cfx_opt_auto() returns bigint
language plpgsql security definer set search_path = '' as $$
declare v jsonb := coalesce((select valor from public.cfx_config where clave = 'optimizar'), '{}'); hoy date := (now() at time zone 'America/Santiago')::date;
  x jsonb; tablas jsonb := '{}'; n bigint := 0; b bigint := 0; parte text; dias int; vueltas int;
begin
  if not coalesce((v ->> 'activo')::boolean, false) then return 0; end if;
  if extract(hour from now() at time zone 'America/Santiago')::int <> coalesce((v ->> 'hora')::int, 4) then return 0; end if;
  if exists (select 1 from public.cfx_salud where clave = 'optimizar' and (cuando at time zone 'America/Santiago')::date = hoy) then return 0; end if;
  foreach parte in array array['avisos', 'registros', 'fotos'] loop
    dias := coalesce((v ->> (parte || '_dias'))::int, 0);
    if dias <= 0 then continue; end if;
    vueltas := 0;
    loop
      x := public.cfx_opt_correr(parte, dias, '', true, 300);
      tablas := tablas || coalesce(x -> 'tablas', '{}'); n := n + (x ->> 'filas')::bigint; b := b + (x ->> 'bytes')::bigint;
      vueltas := vueltas + 1;
      exit when parte <> 'fotos' or coalesce((x ->> 'quedan')::bigint, 0) = 0 or (x ->> 'filas')::bigint = 0 or vueltas >= 20;
    end loop;
  end loop;
  insert into public.cfx_salud (clave, valor, cuando) values ('optimizar', jsonb_build_object('filas', n, 'bytes', b), now())
  on conflict (clave) do update set valor = excluded.valor, cuando = excluded.cuando;
  if n > 0 then
    insert into public.cfx_opt_historial (quien, que, filas, bytes, detalle) values ('🌙 automático', 'automático', n, b, tablas);
    perform public.cfx_anotar('optimizar', '🌙 automático: ' || n || ' filas · ' || pg_size_pretty(b));
  end if;
  return n;
end $$;

revoke all on function public.cfx_opt_inmunes(), public.cfx_opt_avisos_tablas(), public.cfx_opt_registros_tablas(), public.cfx_opt_nunca(), public.cfx_opt_sin_fotos(jsonb),
  public.cfx_opt_filas(text, text, boolean, uuid[], text[]), public.cfx_opt_barrer(text, uuid[], text[], boolean), public.cfx_opt_fotos(int, boolean, int),
  public.cfx_opt_correr(text, int, text, boolean, int), public.cfx_opt_auto(), public.cfx_opt_chk() from public, anon, authenticated;
revoke all on function public.cfx_opt_ver(text, int, text), public.cfx_opt_hacer(text, int, text, text, int), public.cfx_opt_peso(), public.cfx_opt_historial_ver(int),
  public.cfx_opt_config_ver(), public.cfx_opt_config_guardar(jsonb) from public, anon;
grant execute on function public.cfx_opt_ver(text, int, text), public.cfx_opt_hacer(text, int, text, text, int), public.cfx_opt_peso(), public.cfx_opt_historial_ver(int),
  public.cfx_opt_config_ver(), public.cfx_opt_config_guardar(jsonb) to authenticated;
do $$
begin
  perform cron.unschedule(jobid) from cron.job where jobname = 'cfx-optimizar';
  perform cron.schedule('cfx-optimizar', '23 * * * *', 'select public.cfx_opt_auto()');
exception when others then
  raise notice 'Optimización automática no programada (%).', sqlerrm;
end $$;
