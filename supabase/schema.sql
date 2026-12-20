-- ============================================================
-- MUBASE — Billets événements (QR tracés)
-- À exécuter dans Supabase : SQL Editor → New query → coller → Run
-- ============================================================

create table if not exists events (
  id bigint generated always as identity primary key,
  name text not null,
  event_date date not null,
  start_time time,
  end_time time,
  venue text,
  tagline text not null default 'Ambiance · Spectacle · Émotions fortes',
  status text not null default 'upcoming' check (status in ('upcoming','closed','cancelled')),
  created_at timestamptz not null default now()
);

create table if not exists tickets (
  id bigint generated always as identity primary key,
  event_id bigint not null references events(id) on delete cascade,
  code text not null unique,
  token text not null unique,
  category text not null check (category in ('vip','standard')),
  price numeric(10,2) not null default 0,
  currency text not null default 'FC',
  status text not null default 'available' check (status in ('available','sold','used','cancelled')),
  sold_at timestamptz,
  used_at timestamptz,
  cancelled_at timestamptz,
  used_by text,
  created_at timestamptz not null default now()
);
create index if not exists tickets_event_idx on tickets(event_id);
create index if not exists tickets_token_idx on tickets(token);

create table if not exists ticket_logs (
  id bigint generated always as identity primary key,
  event_id bigint,
  ticket_id bigint,
  code text,
  result text not null,
  detail text,
  device text,
  ip text,
  created_at timestamptz not null default now()
);
create index if not exists ticket_logs_event_idx on ticket_logs(event_id);

-- ---------- Sécurité (RLS) ----------
alter table events enable row level security;
alter table tickets enable row level security;
alter table ticket_logs enable row level security;

-- Admin (connecté) : accès complet
drop policy if exists "admin_events" on events;
drop policy if exists "admin_tickets" on tickets;
drop policy if exists "admin_logs_read" on ticket_logs;
drop policy if exists "admin_logs_insert" on ticket_logs;
create policy "admin_events" on events for all to authenticated using (true) with check (true);
create policy "admin_tickets" on tickets for all to authenticated using (true) with check (true);
create policy "admin_logs_read" on ticket_logs for select to authenticated using (true);
create policy "admin_logs_insert" on ticket_logs for insert to authenticated with check (true);

-- ---------- RPC : scan à l'entrée (appelable SANS compte) ----------
-- Atomique : un seul scan simultané passe, tout est journalisé.
create or replace function scan_ticket(p_token text, p_device text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare
  t tickets%rowtype;
  ev_name text;
begin
  select name into ev_name from events e
    join tickets tk on tk.event_id = e.id where tk.token = p_token limit 1;

  select * into t from tickets where token = p_token;

  if not found then
    insert into ticket_logs(event_id, code, result, detail, device)
      values (null, null, 'unknown', 'QR inconnu', p_device);
    return jsonb_build_object('ok', false, 'message', 'Billet inconnu — QR non reconnu.');
  end if;

  if t.status = 'used' then
    insert into ticket_logs(event_id, ticket_id, code, result, detail, device)
      values (t.event_id, t.id, t.code, 'refused', 'Déjà utilisé', p_device);
    return jsonb_build_object('ok', false, 'code', t.code,
      'message', 'Billet '||t.code||' déjà utilisé le '||to_char(t.used_at,'DD/MM/YYYY HH24:MI')||'.');
  end if;
  if t.status = 'cancelled' then
    insert into ticket_logs(event_id, ticket_id, code, result, detail, device)
      values (t.event_id, t.id, t.code, 'refused', 'Billet annulé', p_device);
    return jsonb_build_object('ok', false, 'code', t.code, 'message', 'Billet '||t.code||' annulé — refusé.');
  end if;
  if t.status not in ('available','sold') then
    insert into ticket_logs(event_id, ticket_id, code, result, detail, device)
      values (t.event_id, t.id, t.code, 'refused', 'Statut invalide : '||t.status, p_device);
    return jsonb_build_object('ok', false, 'code', t.code, 'message', 'Billet dans un état invalide.');
  end if;

  update tickets set status='used', used_at=now(), used_by=coalesce(p_device,'scan')
    where id = t.id and status in ('available','sold');

  if not found then
    return jsonb_build_object('ok', false, 'code', t.code, 'message', 'Billet '||t.code||' déjà utilisé — course détectée.');
  end if;

  insert into ticket_logs(event_id, ticket_id, code, result, detail, device)
    values (t.event_id, t.id, t.code, 'accepted', 'Entrée enregistrée', p_device);

  return jsonb_build_object('ok', true, 'code', t.code, 'category', t.category,
    'price', t.price, 'currency', t.currency,
    'time', to_char(now(),'HH24:MI'), 'event', ev_name);
end $$;

revoke all on function scan_ticket(text, text) from public;
grant execute on function scan_ticket(text, text) to anon, authenticated;

-- ---------- RPC : génération de billets (admin connecté uniquement) ----------
create or replace function generate_tickets(
  p_event_id bigint,
  p_standard_qty int, p_standard_price numeric, p_standard_currency text,
  p_vip_qty int,       p_vip_price numeric,     p_vip_currency text
) returns int language plpgsql security definer set search_path = public as $$
declare
  v_seq int;
  v_i int;
  v_cat record;
begin
  if auth.uid() is null then
    raise exception 'Non authentifié';
  end if;
  if p_standard_qty + p_vip_qty <= 0 or p_standard_qty + p_vip_qty > 2000 then
    raise exception 'Quantité invalide (1 à 2000)';
  end if;

  -- Verrouille l'événement et sérialise la numérotation
  perform 1 from events where id = p_event_id for update;
  if not found then raise exception 'Événement introuvable'; end if;

  select coalesce(max(split_part(code,'-',2)::int), 0) into v_seq
    from tickets where event_id = p_event_id;

  for v_cat in
    select * from (values
      ('standard', greatest(p_standard_qty,0), p_standard_price, upper(coalesce(p_standard_currency,'FC'))),
      ('vip',       greatest(p_vip_qty,0),       p_vip_price,       upper(coalesce(p_vip_currency,'$')))
    ) as x(cat, qty, price, cur)
  loop
    for v_i in 1..v_cat.qty loop
      v_seq := v_seq + 1;
      insert into tickets(event_id, code, token, category, price, currency)
      values (
        p_event_id,
        'E' || p_event_id || '-' || lpad(v_seq::text, 4, '0'),
        replace(gen_random_uuid()::text, '-', ''),
        v_cat.cat, v_cat.price, v_cat.cur
      );
    end loop;
  end loop;

  return v_seq;
end $$;

revoke all on function generate_tickets(bigint,int,numeric,text,int,numeric,text) from public, anon;
grant execute on function generate_tickets(bigint,int,numeric,text,int,numeric,text) to authenticated;
