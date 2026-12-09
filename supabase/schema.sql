-- =====================================================================
-- Perfumolandia — esquema do banco (Supabase)
-- Rode inteiro no SQL Editor do projeto. Pode rodar de novo sem quebrar.
-- =====================================================================

-- ---------- código de convite foi removido (cadastro livre) ----------
drop function if exists public.create_profile(text, text, text);
drop function if exists public.check_invite(text);
drop function if exists public.get_invite_code();
drop table if exists public.app_config;

-- ---------- perfis ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  username text unique not null check (username ~ '^[a-z0-9_.]{3,20}$'),
  display_name text not null check (char_length(display_name) between 1 and 32),
  avatar_url text,
  color text not null default '#7c5cff',
  status text not null default 'online' check (status in ('online', 'idle', 'dnd', 'invisible')),
  custom_status text not null default '' check (char_length(custom_status) <= 80),
  bio text not null default '' check (char_length(bio) <= 190),
  created_at timestamptz not null default now()
);
-- personalização do perfil
alter table public.profiles add column if not exists banner_url text;
alter table public.profiles add column if not exists accent_color text;
alter table public.profiles add column if not exists pronouns text not null default '';
alter table public.profiles drop constraint if exists profiles_bio_check;
alter table public.profiles add constraint profiles_bio_check check (char_length(bio) <= 400);
alter table public.profiles drop constraint if exists profiles_pronouns_check;
alter table public.profiles add constraint profiles_pronouns_check check (char_length(pronouns) <= 40);
-- loja: moldura do avatar, efeito do perfil e itens resgatados
alter table public.profiles add column if not exists decoration text;
alter table public.profiles add column if not exists profile_effect text;
alter table public.profiles add column if not exists items text[] not null default '{}';
alter table public.profiles add column if not exists profile_frame text;
alter table public.profiles add column if not exists nameplate text;
alter table public.profiles enable row level security;
drop policy if exists "profiles read" on public.profiles;
create policy "profiles read" on public.profiles for select to authenticated using (true);
drop policy if exists "profiles update own" on public.profiles;
create policy "profiles update own" on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create or replace function public.create_profile(p_username text, p_display_name text)
returns public.profiles language plpgsql security definer set search_path = public as $$
declare
  r profiles;
  colors text[] := array['#7c5cff','#ff5c8a','#2dd4bf','#f59e0b','#38bdf8','#a3e635','#f472b6','#fb7185'];
begin
  if auth.uid() is null then raise exception 'Não autenticado.'; end if;
  select * into r from profiles where id = auth.uid();
  if found then return r; end if;
  insert into profiles (id, username, display_name, color)
  values (auth.uid(), lower(trim(p_username)),
          coalesce(nullif(trim(p_display_name), ''), lower(trim(p_username))),
          colors[1 + floor(random() * 8)::int])
  returning * into r;
  return r;
end $$;
grant execute on function public.create_profile(text, text) to authenticated;

-- ---------- amizades ----------
create table if not exists public.relations (
  id uuid primary key default gen_random_uuid(),
  from_id uuid not null references public.profiles on delete cascade,
  to_id uuid not null references public.profiles on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted')),
  created_at timestamptz not null default now(),
  check (from_id <> to_id)
);
create unique index if not exists relations_pair on public.relations (least(from_id, to_id), greatest(from_id, to_id));
alter table public.relations enable row level security;
drop policy if exists "rel read" on public.relations;
create policy "rel read" on public.relations for select to authenticated using (auth.uid() in (from_id, to_id));
drop policy if exists "rel insert" on public.relations;
create policy "rel insert" on public.relations for insert to authenticated with check (from_id = auth.uid() and status = 'pending');
drop policy if exists "rel accept" on public.relations;
create policy "rel accept" on public.relations for update to authenticated
  using (to_id = auth.uid()) with check (to_id = auth.uid() and status = 'accepted');
drop policy if exists "rel delete" on public.relations;
create policy "rel delete" on public.relations for delete to authenticated using (auth.uid() in (from_id, to_id));

-- ---------- servidores e canais ----------
create table if not exists public.servers (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 48),
  icon_url text,
  owner_id uuid not null default auth.uid() references public.profiles on delete cascade,
  invite text unique not null default upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 6)),
  created_at timestamptz not null default now()
);
create table if not exists public.server_members (
  server_id uuid not null references public.servers on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (server_id, user_id)
);
create table if not exists public.channels (
  id uuid primary key default gen_random_uuid(),
  server_id uuid not null references public.servers on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  type text not null check (type in ('text', 'voice')),
  position int not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists channels_server on public.channels (server_id);
alter table public.servers enable row level security;
alter table public.server_members enable row level security;
alter table public.channels enable row level security;

create or replace function public.is_server_member(sid uuid) returns boolean
language sql security definer set search_path = public stable as $$
  select exists (select 1 from server_members where server_id = sid and user_id = auth.uid());
$$;

drop policy if exists "servers read" on public.servers;
create policy "servers read" on public.servers for select to authenticated using (owner_id = auth.uid() or is_server_member(id));
drop policy if exists "servers insert" on public.servers;
create policy "servers insert" on public.servers for insert to authenticated with check (owner_id = auth.uid());
drop policy if exists "servers update" on public.servers;
create policy "servers update" on public.servers for update to authenticated using (owner_id = auth.uid()) with check (owner_id = auth.uid());
drop policy if exists "servers delete" on public.servers;
create policy "servers delete" on public.servers for delete to authenticated using (owner_id = auth.uid());

drop policy if exists "members read" on public.server_members;
create policy "members read" on public.server_members for select to authenticated using (is_server_member(server_id));
drop policy if exists "members leave or kick" on public.server_members;
create policy "members leave or kick" on public.server_members for delete to authenticated using (
  (user_id = auth.uid() and not exists (select 1 from servers s where s.id = server_id and s.owner_id = auth.uid()))
  or exists (select 1 from servers s where s.id = server_id and s.owner_id = auth.uid() and user_id <> auth.uid())
);

drop policy if exists "channels read" on public.channels;
create policy "channels read" on public.channels for select to authenticated using (is_server_member(server_id));
drop policy if exists "channels insert" on public.channels;
create policy "channels insert" on public.channels for insert to authenticated with check (is_server_member(server_id));
drop policy if exists "channels update" on public.channels;
create policy "channels update" on public.channels for update to authenticated using (is_server_member(server_id)) with check (is_server_member(server_id));
drop policy if exists "channels delete" on public.channels;
create policy "channels delete" on public.channels for delete to authenticated using (is_server_member(server_id));

-- ao criar servidor: dono vira membro + canais padrão
create or replace function public.on_server_created() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into server_members (server_id, user_id) values (new.id, new.owner_id) on conflict do nothing;
  insert into channels (server_id, name, type, position) values
    (new.id, 'geral', 'text', 0),
    (new.id, 'clipes-e-prints', 'text', 1),
    (new.id, 'Resenha', 'voice', 2),
    (new.id, 'Jogando', 'voice', 3);
  return new;
end $$;
drop trigger if exists server_created on public.servers;
create trigger server_created after insert on public.servers for each row execute function public.on_server_created();

create or replace function public.join_server(code text) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid;
begin
  if not exists (select 1 from profiles where id = auth.uid()) then raise exception 'Perfil não encontrado.'; end if;
  select id into sid from servers where invite = upper(trim(regexp_replace(code, '^.*/', '')));
  if sid is null then raise exception 'Convite inválido ou expirado.'; end if;
  insert into server_members (server_id, user_id) values (sid, auth.uid()) on conflict do nothing;
  return sid;
end $$;
grant execute on function public.join_server(text) to authenticated;

-- ---------- conversas diretas ----------
create table if not exists public.dms (
  id uuid primary key default gen_random_uuid(),
  user_a uuid not null references public.profiles on delete cascade,
  user_b uuid not null references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  check (user_a < user_b),
  unique (user_a, user_b)
);
alter table public.dms enable row level security;
drop policy if exists "dms read" on public.dms;
create policy "dms read" on public.dms for select to authenticated using (auth.uid() in (user_a, user_b));

create or replace function public.open_dm(other uuid) returns public.dms
language plpgsql security definer set search_path = public as $$
declare
  me uuid := auth.uid();
  a uuid := least(me, other);
  b uuid := greatest(me, other);
  r dms;
begin
  if me is null or other is null or me = other then raise exception 'Usuário inválido.'; end if;
  if not exists (select 1 from relations where status = 'accepted' and least(from_id, to_id) = a and greatest(from_id, to_id) = b)
     and not exists (select 1 from server_members m1 join server_members m2 on m1.server_id = m2.server_id where m1.user_id = me and m2.user_id = other)
  then raise exception 'Vocês precisam ser amigos.'; end if;
  insert into dms (user_a, user_b) values (a, b) on conflict (user_a, user_b) do nothing;
  select * into r from dms where user_a = a and user_b = b;
  return r;
end $$;
grant execute on function public.open_dm(uuid) to authenticated;

-- ---------- grupos (conversa com várias pessoas, sem servidor) ----------
create table if not exists public.groups (
  id uuid primary key default gen_random_uuid(),
  name text not null default '' check (char_length(name) <= 48),
  icon_url text,
  owner_id uuid not null default auth.uid() references public.profiles on delete cascade,
  created_at timestamptz not null default now()
);
create table if not exists public.group_members (
  group_id uuid not null references public.groups on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);
alter table public.groups enable row level security;
alter table public.group_members enable row level security;

create or replace function public.is_group_member(gid uuid) returns boolean
language sql security definer set search_path = public stable as $$
  select exists (select 1 from group_members where group_id = gid and user_id = auth.uid());
$$;

drop policy if exists "groups read" on public.groups;
create policy "groups read" on public.groups for select to authenticated using (is_group_member(id));
drop policy if exists "groups update" on public.groups;
create policy "groups update" on public.groups for update to authenticated using (is_group_member(id)) with check (is_group_member(id));
drop policy if exists "groups delete" on public.groups;
create policy "groups delete" on public.groups for delete to authenticated using (owner_id = auth.uid());
drop policy if exists "gm read" on public.group_members;
create policy "gm read" on public.group_members for select to authenticated using (is_group_member(group_id));
drop policy if exists "gm leave or kick" on public.group_members;
create policy "gm leave or kick" on public.group_members for delete to authenticated using (
  user_id = auth.uid() or exists (select 1 from groups g where g.id = group_id and g.owner_id = auth.uid())
);

create or replace function public.are_friends(a uuid, b uuid) returns boolean
language sql security definer set search_path = public stable as $$
  select exists (select 1 from relations where status = 'accepted' and least(from_id, to_id) = least(a, b) and greatest(from_id, to_id) = greatest(a, b));
$$;

create or replace function public.create_group(p_name text, p_members uuid[]) returns uuid
language plpgsql security definer set search_path = public as $$
declare gid uuid; m uuid;
begin
  if auth.uid() is null then raise exception 'Não autenticado.'; end if;
  if coalesce(array_length(p_members, 1), 0) < 1 then raise exception 'Escolha pelo menos um amigo.'; end if;
  if array_length(p_members, 1) > 24 then raise exception 'Máximo de 25 pessoas no grupo.'; end if;
  foreach m in array p_members loop
    if m <> auth.uid() and not are_friends(auth.uid(), m) then raise exception 'Só dá para adicionar amigos.'; end if;
  end loop;
  insert into groups (name, owner_id) values (coalesce(trim(p_name), ''), auth.uid()) returning id into gid;
  insert into group_members (group_id, user_id) values (gid, auth.uid());
  foreach m in array p_members loop
    insert into group_members (group_id, user_id) values (gid, m) on conflict do nothing;
  end loop;
  return gid;
end $$;
grant execute on function public.create_group(text, uuid[]) to authenticated;

create or replace function public.add_group_members(gid uuid, p_members uuid[]) returns void
language plpgsql security definer set search_path = public as $$
declare m uuid;
begin
  if not is_group_member(gid) then raise exception 'Você não está nesse grupo.'; end if;
  if (select count(*) from group_members where group_id = gid) + array_length(p_members, 1) > 25 then raise exception 'Máximo de 25 pessoas no grupo.'; end if;
  foreach m in array p_members loop
    if not are_friends(auth.uid(), m) then raise exception 'Só dá para adicionar amigos.'; end if;
    insert into group_members (group_id, user_id) values (gid, m) on conflict do nothing;
  end loop;
end $$;
grant execute on function public.add_group_members(uuid, uuid[]) to authenticated;

-- ---------- mensagens ----------
create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  channel_id uuid not null,
  author_id uuid not null default auth.uid() references public.profiles on delete cascade,
  content text not null default '' check (char_length(content) <= 4000),
  attachments jsonb not null default '[]'::jsonb,
  reply_to uuid,
  reactions jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  edited_at timestamptz
);
create index if not exists messages_channel_time on public.messages (channel_id, created_at desc);
alter table public.messages enable row level security;

create or replace function public.can_access(cid uuid) returns boolean
language sql security definer set search_path = public stable as $$
  select exists (select 1 from channels c join server_members m on m.server_id = c.server_id
                 where c.id = cid and m.user_id = auth.uid())
      or exists (select 1 from dms where id = cid and auth.uid() in (user_a, user_b))
      or exists (select 1 from group_members where group_id = cid and user_id = auth.uid());
$$;
grant execute on function public.can_access(uuid) to authenticated;

drop policy if exists "msg read" on public.messages;
create policy "msg read" on public.messages for select to authenticated using (can_access(channel_id));
drop policy if exists "msg insert" on public.messages;
create policy "msg insert" on public.messages for insert to authenticated
  with check (author_id = auth.uid() and can_access(channel_id) and reactions = '{}'::jsonb);
drop policy if exists "msg edit" on public.messages;
create policy "msg edit" on public.messages for update to authenticated using (author_id = auth.uid()) with check (author_id = auth.uid());
drop policy if exists "msg delete" on public.messages;
create policy "msg delete" on public.messages for delete to authenticated using (
  author_id = auth.uid()
  or exists (select 1 from channels c join servers s on s.id = c.server_id where c.id = channel_id and s.owner_id = auth.uid())
);

create or replace function public.toggle_reaction(mid uuid, emoji text) returns void
language plpgsql security definer set search_path = public as $$
declare
  m messages;
  list jsonb;
  me text := auth.uid()::text;
begin
  select * into m from messages where id = mid for update;
  if not found or not can_access(m.channel_id) then raise exception 'Sem acesso.'; end if;
  if char_length(emoji) = 0 or char_length(emoji) > 16 then raise exception 'Emoji inválido.'; end if;
  list := coalesce(m.reactions -> emoji, '[]'::jsonb);
  if list ? me then
    list := (select coalesce(jsonb_agg(x), '[]'::jsonb) from jsonb_array_elements_text(list) x where x <> me);
  else
    list := list || to_jsonb(me);
  end if;
  if jsonb_array_length(list) = 0 then
    update messages set reactions = reactions - emoji where id = mid;
  else
    update messages set reactions = jsonb_set(reactions, array[emoji], list) where id = mid;
  end if;
end $$;
grant execute on function public.toggle_reaction(uuid, text) to authenticated;

-- última mensagem de cada sala que o usuário vê (para marcar não lidas)
-- inclui a data da última mensagem: a lista de conversas já abre na ordem certa
drop function if exists public.last_messages();
create or replace function public.last_messages() returns table (channel_id uuid, message_id uuid, created_at timestamptz)
language sql security definer set search_path = public stable as $$
  with rooms as (
    select c.id from channels c join server_members sm on sm.server_id = c.server_id and sm.user_id = auth.uid()
    union
    select d.id from dms d where auth.uid() in (d.user_a, d.user_b)
    union
    select gm.group_id from group_members gm where gm.user_id = auth.uid()
  )
  select r.id, lm.id, lm.created_at
  from rooms r
  left join lateral (select m.id, m.created_at from messages m where m.channel_id = r.id order by m.created_at desc limit 1) lm on true;
$$;
grant execute on function public.last_messages() to authenticated;

-- apaga mensagens de canais/DMs removidos
create or replace function public.on_room_deleted() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from messages where channel_id = old.id;
  return old;
end $$;
drop trigger if exists channel_deleted on public.channels;
create trigger channel_deleted after delete on public.channels for each row execute function public.on_room_deleted();
drop trigger if exists dm_deleted on public.dms;
create trigger dm_deleted after delete on public.dms for each row execute function public.on_room_deleted();
drop trigger if exists group_deleted on public.groups;
create trigger group_deleted after delete on public.groups for each row execute function public.on_room_deleted();

-- ---------- tempo real ----------
do $$
declare t text;
begin
  foreach t in array array['profiles', 'relations', 'servers', 'server_members', 'channels', 'dms', 'messages', 'groups', 'group_members'] loop
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ---------- arquivos ----------
insert into storage.buckets (id, name, public, file_size_limit)
values ('uploads', 'uploads', true, 52428800)
on conflict (id) do update set public = true, file_size_limit = 52428800;

drop policy if exists "uploads insert own" on storage.objects;
create policy "uploads insert own" on storage.objects for insert to authenticated
  with check (bucket_id = 'uploads' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "uploads delete own" on storage.objects;
create policy "uploads delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'uploads' and (storage.foldername(name))[1] = auth.uid()::text);

-- conferência
select (select count(*) from public.profiles) as perfis, (select count(*) from public.groups) as grupos;

-- ---------- registro de chamadas ----------
alter table public.messages add column if not exists type text not null default 'text';
alter table public.messages add column if not exists meta jsonb not null default '{}'::jsonb;
alter table public.messages drop constraint if exists messages_type_check;
alter table public.messages add constraint messages_type_check check (type in ('text', 'call'));

-- qualquer participante da conversa atualiza o status da chamada (só avança, nunca volta)
create or replace function public.set_call_status(mid uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare
  m messages;
  cur text;
  now_ms bigint := (extract(epoch from now()) * 1000)::bigint;
begin
  select * into m from messages where id = mid for update;
  if not found or m.type <> 'call' or not can_access(m.channel_id) then raise exception 'Sem acesso.'; end if;
  if p_status not in ('answered', 'missed', 'declined', 'ended') then raise exception 'Status inválido.'; end if;
  cur := coalesce(m.meta ->> 'status', 'ringing');
  if cur in ('ended', 'missed', 'declined') then return; end if;
  if p_status in ('missed', 'declined') and cur <> 'ringing' then return; end if;
  if p_status = 'answered' and cur <> 'ringing' then return; end if;
  update messages set meta = meta || jsonb_build_object('status', p_status)
    || case when p_status = 'answered' then jsonb_build_object('answeredAt', now_ms, 'answeredBy', auth.uid())
            when p_status = 'ended' then jsonb_build_object('endedAt', now_ms)
            when p_status = 'declined' then jsonb_build_object('declinedBy', auth.uid())
            else '{}'::jsonb end
  where id = mid;
end $$;
grant execute on function public.set_call_status(uuid, text) to authenticated;

-- ---------- bloqueios ----------
-- quem bloqueou não recebe mais as mensagens da pessoa; quem foi bloqueado vê o aviso e a mensagem some em 5 min
create table if not exists public.blocks (
  blocker uuid not null default auth.uid() references public.profiles on delete cascade,
  blocked uuid not null references public.profiles on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker, blocked)
);
alter table public.blocks enable row level security;
drop policy if exists "blocks read" on public.blocks;
create policy "blocks read" on public.blocks for select to authenticated using (auth.uid() in (blocker, blocked));
drop policy if exists "blocks insert" on public.blocks;
create policy "blocks insert" on public.blocks for insert to authenticated with check (blocker = auth.uid() and blocked <> auth.uid());
drop policy if exists "blocks delete" on public.blocks;
create policy "blocks delete" on public.blocks for delete to authenticated using (blocker = auth.uid());
do $$ begin
  alter publication supabase_realtime add table public.blocks;
exception when duplicate_object then null; end $$;

alter table public.messages add column if not exists blocked boolean not null default false;
create index if not exists messages_blocked on public.messages (created_at) where blocked;

create or replace function public.mark_blocked_message() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' then
    new.blocked := old.blocked; -- ninguém desmarca na mão
  else
    new.blocked := exists (
      select 1 from dms d join blocks b
        on b.blocked = new.author_id and b.blocker = case when d.user_a = new.author_id then d.user_b else d.user_a end
      where d.id = new.channel_id);
  end if;
  return new;
end $$;
drop trigger if exists messages_mark_blocked on public.messages;
create trigger messages_mark_blocked before insert or update on public.messages
  for each row execute function public.mark_blocked_message();

-- mensagem bloqueada: só o autor vê, e só por 5 minutos
drop policy if exists "msg read" on public.messages;
create policy "msg read" on public.messages for select to authenticated using (
  can_access(channel_id) and (not blocked or (author_id = auth.uid() and created_at > now() - interval '5 minutes'))
);

create or replace function public.last_messages() returns table (channel_id uuid, message_id uuid, created_at timestamptz)
language sql security definer set search_path = public stable as $$
  with rooms as (
    select c.id from channels c join server_members sm on sm.server_id = c.server_id and sm.user_id = auth.uid()
    union
    select d.id from dms d where auth.uid() in (d.user_a, d.user_b)
    union
    select gm.group_id from group_members gm where gm.user_id = auth.uid()
  )
  select r.id, lm.id, lm.created_at
  from rooms r
  left join lateral (select m.id, m.created_at from messages m where m.channel_id = r.id
                       and (not m.blocked or (m.author_id = auth.uid() and m.created_at > now() - interval '5 minutes'))
                     order by m.created_at desc limit 1) lm on true;
$$;
grant execute on function public.last_messages() to authenticated;

-- apaga de verdade as mensagens bloqueadas com mais de 5 minutos (a cada minuto)
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('apagar-msgs-bloqueadas', '* * * * *',
    $c$delete from public.messages where blocked and created_at < now() - interval '5 minutes'$c$);
exception when others then raise notice 'pg_cron indisponível: %', sqlerrm; end $$;

-- ---------- login por usuário com email de verdade ----------
-- devolve o email da conta só se a senha estiver certa (não expõe o email de ninguém); 10 erros em 15 min bloqueia
create table if not exists public.login_attempts (username text not null, at timestamptz not null default now());
alter table public.login_attempts enable row level security;
create index if not exists login_attempts_user on public.login_attempts (username, at);

create or replace function public.login_email(p_username text, p_password text) returns text
language plpgsql security definer set search_path = public, extensions as $$
declare
  uname text := lower(trim(p_username));
  em text; pw text;
begin
  delete from login_attempts where at < now() - interval '1 day';
  if (select count(*) from login_attempts where username = uname and at > now() - interval '15 minutes') >= 10 then
    raise exception 'Muitas tentativas erradas. Espere 15 minutos e tente de novo.';
  end if;
  select au.email, au.encrypted_password into em, pw from auth.users au join profiles p on p.id = au.id where p.username = uname;
  if pw is null or crypt(p_password, pw) <> pw then
    insert into login_attempts (username) values (uname);
    return null;
  end if;
  return em;
end $$;
revoke all on function public.login_email(text, text) from public;
grant execute on function public.login_email(text, text) to anon, authenticated;

-- ---------- email de verdade nas contas (com código de confirmação) ----------
-- as contas antigas têm email falso (usuario@perfumolandia.app) e o Supabase não manda nada para ele.
-- o email novo entra na conta marcado como "pendente" (app_metadata.email_pending) e o código vai só para ele.
-- (a conta continua "confirmada" para o Supabase: conta não confirmada perde a senha ao pedir código)
create table if not exists public.email_backup (user_id uuid primary key references auth.users on delete cascade, fake text not null);
alter table public.email_backup enable row level security;

create or replace function public.start_email_change(p_email text) returns void
language plpgsql security definer set search_path = public, auth as $$
declare
  uid uuid := auth.uid();
  e text := lower(trim(p_email));
  cur auth.users;
  other auth.users;
begin
  if uid is null then raise exception 'Faça login de novo.'; end if;
  if e !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]{2,}$' or e like '%@perfumolandia.app' then
    raise exception 'Digite um email válido.';
  end if;
  select * into cur from auth.users where id = uid;
  if cur.email not like '%@perfumolandia.app' and coalesce((cur.raw_app_meta_data->>'email_pending')::boolean, false) = false then
    raise exception 'Sua conta já tem um email confirmado.';
  end if;
  select * into other from auth.users where lower(email) = e and id <> uid;
  if other.id is not null then
    if coalesce((other.raw_app_meta_data->>'email_pending')::boolean, false) = false then
      raise exception 'Esse email já está em uso em outra conta.';
    end if;
    -- outra conta pegou esse email e nunca confirmou: devolve o email antigo dela
    update auth.users u set email = b.fake, raw_app_meta_data = u.raw_app_meta_data - 'email_pending'
      from email_backup b where u.id = other.id and b.user_id = other.id;
    update auth.identities i set identity_data = i.identity_data || jsonb_build_object('email', b.fake) from email_backup b
      where i.user_id = other.id and i.provider = 'email' and b.user_id = other.id;
  end if;
  if cur.email like '%@perfumolandia.app' then
    insert into email_backup (user_id, fake) values (uid, cur.email) on conflict (user_id) do update set fake = excluded.fake;
  end if;
  update auth.users set email = e, email_confirmed_at = coalesce(email_confirmed_at, now()),
    raw_app_meta_data = coalesce(raw_app_meta_data, '{}'::jsonb) || '{"email_pending": true}'::jsonb, updated_at = now()
    where id = uid;
  update auth.identities set identity_data = identity_data || jsonb_build_object('email', e)
    where user_id = uid and provider = 'email';
end $$;
revoke all on function public.start_email_change(text) from public;
grant execute on function public.start_email_change(text) to authenticated;

-- depois de entrar com o código: a sessão atual veio de um código de email (amr = otp) nos últimos 15 min
create or replace function public.finish_email_change() returns boolean
language plpgsql security definer set search_path = public, auth as $$
declare uid uuid := auth.uid();
begin
  if uid is null then return false; end if;
  if not exists (select 1 from jsonb_array_elements(coalesce(auth.jwt()->'amr', '[]'::jsonb)) a
                 where a->>'method' in ('otp', 'magiclink', 'email/signup') and (a->>'timestamp')::bigint > extract(epoch from now()) - 900) then
    return false;
  end if;
  update auth.users set raw_app_meta_data = raw_app_meta_data - 'email_pending', updated_at = now() where id = uid;
  return true;
end $$;
revoke all on function public.finish_email_change() from public;
grant execute on function public.finish_email_change() to authenticated;


-- ---------- avisos de ligação no celular (push) ----------
-- web: iPhone/Android com o app na tela inicial (Web Push); fcm: app Android (APK)
create table if not exists public.push_subs (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.profiles on delete cascade,
  kind text not null check (kind in ('web', 'fcm')),
  token text not null unique,          -- endpoint (web) ou token do Firebase (fcm)
  keys jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
alter table public.push_subs enable row level security;
drop policy if exists "push own" on public.push_subs;
create policy "push own" on public.push_subs for all to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
-- o mesmo aparelho trocou de conta: passa a inscrição para a conta nova
create or replace function public.save_push_sub(p_kind text, p_token text, p_keys jsonb) returns void
language sql security definer set search_path = public as $$
  insert into push_subs (user_id, kind, token, keys) values (auth.uid(), p_kind, p_token, coalesce(p_keys, '{}'::jsonb))
  on conflict (token) do update set user_id = auth.uid(), kind = excluded.kind, keys = excluded.keys, created_at = now();
$$;
revoke all on function public.save_push_sub(text, text, jsonb) from public;
grant execute on function public.save_push_sub(text, text, jsonb) to authenticated;

-- configurações do push que só o servidor lê (chaves do Web Push, criadas pela função call-push)
create table if not exists public.push_config (key text primary key, value jsonb not null);
alter table public.push_config enable row level security;

-- ---------- amigos em comum (perfil completo) ----------
-- só devolve amigos que também são seus (não expõe a lista de amigos de ninguém)
create or replace function public.mutual_friends(other uuid) returns setof uuid
language sql security definer set search_path = public stable as $$
  select case when from_id = auth.uid() then to_id else from_id end from relations
    where status = 'accepted' and auth.uid() in (from_id, to_id)
  intersect
  select case when from_id = other then to_id else from_id end from relations
    where status = 'accepted' and other in (from_id, to_id);
$$;
revoke all on function public.mutual_friends(uuid) from public;
grant execute on function public.mutual_friends(uuid) to authenticated;

-- ---------- atividade recente (perfil completo) ----------
-- o app do Windows grava o que você jogou/ouviu; só você e seus amigos veem; guarda os 40 últimos
create table if not exists public.activity_log (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references public.profiles on delete cascade,
  kind text not null check (kind in ('game', 'music')),
  name text not null check (char_length(name) <= 200),
  detail text not null default '' check (char_length(detail) <= 200),
  img text check (img is null or char_length(img) <= 1000),
  wide boolean not null default false,
  started_at timestamptz not null default now(),
  ended_at timestamptz
);
create index if not exists activity_log_user on public.activity_log (user_id, started_at desc);
alter table public.activity_log enable row level security;
drop policy if exists "activity read" on public.activity_log;
create policy "activity read" on public.activity_log for select to authenticated
  using (user_id = auth.uid() or public.are_friends(auth.uid(), user_id));
drop policy if exists "activity insert" on public.activity_log;
create policy "activity insert" on public.activity_log for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "activity update" on public.activity_log;
create policy "activity update" on public.activity_log for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "activity delete" on public.activity_log;
create policy "activity delete" on public.activity_log for delete to authenticated using (user_id = auth.uid());

create or replace function public.trim_activity_log() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  delete from activity_log where user_id = new.user_id and id in (
    select id from activity_log where user_id = new.user_id order by started_at desc offset 40);
  return new;
end $$;
drop trigger if exists activity_log_trim on public.activity_log;
create trigger activity_log_trim after insert on public.activity_log for each row execute function public.trim_activity_log();

-- ---------- loja com imagens (molduras, efeitos, placas e pacotes cadastrados pelo app) ----------
create table if not exists public.app_admins (user_id uuid primary key references public.profiles on delete cascade);
alter table public.app_admins enable row level security;
drop policy if exists "admins read own" on public.app_admins;
create policy "admins read own" on public.app_admins for select to authenticated using (user_id = auth.uid());
insert into public.app_admins (user_id) select id from public.profiles where username = 'stopolliny' on conflict do nothing;

create table if not exists public.shop_items (
  id text primary key check (id ~ '^img-[a-z0-9]{4,24}$'),
  kind text not null check (kind in ('deco', 'fx', 'plate', 'bundle')),
  name text not null check (char_length(name) between 1 and 60),
  description text not null default '' check (char_length(description) <= 200),
  image text check (image is null or char_length(image) <= 600),
  still text check (still is null or char_length(still) <= 600),
  extra jsonb not null default '{}'::jsonb,
  sort int not null default 0,
  created_at timestamptz not null default now()
);
alter table public.shop_items enable row level security;
drop policy if exists "shop read" on public.shop_items;
create policy "shop read" on public.shop_items for select to authenticated using (true);
drop policy if exists "shop write" on public.shop_items;
create policy "shop write" on public.shop_items for all to authenticated
  using (exists (select 1 from public.app_admins a where a.user_id = auth.uid()))
  with check (exists (select 1 from public.app_admins a where a.user_id = auth.uid()));
do $$ begin
  alter publication supabase_realtime add table public.shop_items;
exception when duplicate_object then null; end $$;

-- ========================= CARGOS E PERMISSÕES (estilo Discord) =========================
-- Permissões em bitmask (bigint). ADMIN = tudo. O dono do servidor sempre tem tudo.
--   1 admin · 2 gerenciar servidor · 4 gerenciar cargos · 8 gerenciar canais
--   16 expulsar · 32 banir · 64 gerenciar mensagens · 128 gerenciar apelidos
--   256 mudar o próprio apelido · 512 marcar @everyone
alter table public.server_members add column if not exists nickname text;

create table if not exists public.roles (
  id uuid primary key default gen_random_uuid(),
  server_id uuid not null references public.servers on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  color text,                               -- #rrggbb ou null (sem cor)
  perms bigint not null default 0,
  position int not null default 1,          -- maior = mais alto (hierarquia). @everyone = 0
  hoist boolean not null default false,     -- mostra o cargo separado na lista de membros
  mentionable boolean not null default false,
  is_default boolean not null default false,-- o cargo @everyone (base de todo mundo)
  created_at timestamptz not null default now()
);
create index if not exists roles_server on public.roles (server_id);
create unique index if not exists roles_one_default on public.roles (server_id) where is_default;

create table if not exists public.member_roles (
  server_id uuid not null references public.servers on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  role_id uuid not null references public.roles on delete cascade,
  primary key (server_id, user_id, role_id)
);
create index if not exists member_roles_server on public.member_roles (server_id);

create table if not exists public.server_bans (
  server_id uuid not null references public.servers on delete cascade,
  user_id uuid not null references public.profiles on delete cascade,
  by_id uuid references public.profiles on delete set null,
  reason text,
  created_at timestamptz not null default now(),
  primary key (server_id, user_id)
);

alter table public.roles enable row level security;
alter table public.member_roles enable row level security;
alter table public.server_bans enable row level security;

-- permissões do usuário atual no servidor (dono = todas; ADMIN = todas)
create or replace function public.server_perms(sid uuid) returns bigint
language sql security definer set search_path = public stable as $$
  select case
    when exists (select 1 from servers s where s.id = sid and s.owner_id = auth.uid()) then 9223372036854775807
    else coalesce((
      select bit_or(r.perms) from roles r
      where r.server_id = sid and (r.is_default or r.id in (
        select mr.role_id from member_roles mr where mr.server_id = sid and mr.user_id = auth.uid()))
    ), 0)
  end;
$$;
grant execute on function public.server_perms(uuid) to authenticated;

-- tem a permissão flag? (ADMIN cobre tudo)
create or replace function public.has_perm(sid uuid, flag bigint) returns boolean
language sql security definer set search_path = public stable as $$
  select (server_perms(sid) & (flag | 1)) <> 0 and (
    exists (select 1 from servers s where s.id = sid and s.owner_id = auth.uid())
    or (server_perms(sid) & flag) <> 0 or (server_perms(sid) & 1) <> 0);
$$;
grant execute on function public.has_perm(uuid, bigint) to authenticated;

-- posição do cargo mais alto de um usuário (dono = infinito, pra ficar acima de todos)
create or replace function public.top_role(sid uuid, uid uuid) returns int
language sql security definer set search_path = public stable as $$
  select case
    when exists (select 1 from servers s where s.id = sid and s.owner_id = uid) then 2147483647
    else coalesce((select max(r.position) from roles r
      join member_roles mr on mr.role_id = r.id
      where mr.server_id = sid and mr.user_id = uid), 0)
  end;
$$;
grant execute on function public.top_role(uuid, uuid) to authenticated;

-- leitura: membros do servidor veem cargos, quem tem cada cargo e os banidos
drop policy if exists "roles read" on public.roles;
create policy "roles read" on public.roles for select to authenticated using (is_server_member(server_id));
drop policy if exists "member_roles read" on public.member_roles;
create policy "member_roles read" on public.member_roles for select to authenticated using (is_server_member(server_id));
drop policy if exists "bans read" on public.server_bans;
create policy "bans read" on public.server_bans for select to authenticated using (has_perm(server_id, 32));
-- escrita só pelas funções abaixo (security definer); sem policy de insert/update/delete direto

-- ao criar servidor: cria o cargo @everyone
create or replace function public.on_server_created() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into server_members (server_id, user_id) values (new.id, new.owner_id) on conflict do nothing;
  insert into roles (server_id, name, perms, position, is_default) values (new.id, '@everyone', 256, 0, true);
  insert into channels (server_id, name, type, position) values
    (new.id, 'geral', 'text', 0),
    (new.id, 'clipes-e-prints', 'text', 1),
    (new.id, 'Resenha', 'voice', 2),
    (new.id, 'Jogando', 'voice', 3);
  return new;
end $$;

-- garante o @everyone em servidores que já existiam antes dos cargos
insert into public.roles (server_id, name, perms, position, is_default)
select s.id, '@everyone', 256, 0, true from public.servers s
where not exists (select 1 from public.roles r where r.server_id = s.id and r.is_default);

-- entrar no servidor: barra quem está banido
create or replace function public.join_server(code text) returns uuid
language plpgsql security definer set search_path = public as $$
declare sid uuid;
begin
  if not exists (select 1 from profiles where id = auth.uid()) then raise exception 'Perfil não encontrado.'; end if;
  select id into sid from servers where invite = upper(trim(regexp_replace(code, '^.*/', '')));
  if sid is null then raise exception 'Convite inválido ou expirado.'; end if;
  if exists (select 1 from server_bans where server_id = sid and user_id = auth.uid()) then raise exception 'Você foi banido deste servidor.'; end if;
  insert into server_members (server_id, user_id) values (sid, auth.uid()) on conflict do nothing;
  return sid;
end $$;
grant execute on function public.join_server(text) to authenticated;

-- ---------- gerenciar cargos (precisa de "gerenciar cargos"; respeita a hierarquia) ----------
create or replace function public.create_role(sid uuid, p_name text, p_color text, p_perms bigint, p_hoist bool, p_mentionable bool) returns uuid
language plpgsql security definer set search_path = public as $$
declare rid uuid; mytop int; newpos int;
begin
  if not has_perm(sid, 4) then raise exception 'Sem permissão para gerenciar cargos.'; end if;
  mytop := top_role(sid, auth.uid());
  -- não dá pra criar um cargo com permissões que você não tem (a não ser que seja dono/admin)
  if not (server_perms(sid) & 1) <> 0 and not exists (select 1 from servers s where s.id = sid and s.owner_id = auth.uid())
     and (p_perms & ~server_perms(sid)) <> 0 then raise exception 'Você não pode dar permissões que não tem.'; end if;
  select coalesce(max(position), 0) + 1 into newpos from roles where server_id = sid and not is_default;
  if newpos >= mytop then newpos := greatest(1, mytop - 1); end if;
  insert into roles (server_id, name, color, perms, position, hoist, mentionable)
    values (sid, left(p_name, 40), p_color, coalesce(p_perms, 0), newpos, coalesce(p_hoist, false), coalesce(p_mentionable, false))
    returning id into rid;
  return rid;
end $$;
grant execute on function public.create_role(uuid, text, text, bigint, bool, bool) to authenticated;

create or replace function public.update_role(rid uuid, p_name text, p_color text, p_perms bigint, p_hoist bool, p_mentionable bool) returns void
language plpgsql security definer set search_path = public as $$
declare r roles; mytop int; owner boolean;
begin
  select * into r from roles where id = rid;
  if not found then raise exception 'Cargo não encontrado.'; end if;
  if not has_perm(r.server_id, 4) then raise exception 'Sem permissão para gerenciar cargos.'; end if;
  owner := exists (select 1 from servers s where s.id = r.server_id and s.owner_id = auth.uid());
  mytop := top_role(r.server_id, auth.uid());
  if not owner and r.position >= mytop then raise exception 'Esse cargo está acima do seu.'; end if;
  if not owner and ((coalesce(p_perms, r.perms) # r.perms) & ~server_perms(r.server_id)) <> 0 then
    raise exception 'Você não pode mexer em permissões que não tem.'; end if;
  update roles set
    name = case when r.is_default then name else left(coalesce(p_name, name), 40) end,
    color = case when r.is_default then null else p_color end,
    perms = coalesce(p_perms, perms),
    hoist = case when r.is_default then false else coalesce(p_hoist, hoist) end,
    mentionable = coalesce(p_mentionable, mentionable)
  where id = rid;
end $$;
grant execute on function public.update_role(uuid, text, text, bigint, bool, bool) to authenticated;

create or replace function public.delete_role(rid uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r roles; mytop int; owner boolean;
begin
  select * into r from roles where id = rid;
  if not found then return; end if;
  if r.is_default then raise exception 'O cargo @everyone não pode ser apagado.'; end if;
  if not has_perm(r.server_id, 4) then raise exception 'Sem permissão para gerenciar cargos.'; end if;
  owner := exists (select 1 from servers s where s.id = r.server_id and s.owner_id = auth.uid());
  mytop := top_role(r.server_id, auth.uid());
  if not owner and r.position >= mytop then raise exception 'Esse cargo está acima do seu.'; end if;
  delete from roles where id = rid;
end $$;
grant execute on function public.delete_role(uuid) to authenticated;

-- dar/tirar cargo de um membro (precisa gerenciar cargos; só cargos abaixo do seu)
create or replace function public.set_member_role(sid uuid, uid uuid, rid uuid, give boolean) returns void
language plpgsql security definer set search_path = public as $$
declare r roles; mytop int; owner boolean;
begin
  if not has_perm(sid, 4) then raise exception 'Sem permissão para gerenciar cargos.'; end if;
  select * into r from roles where id = rid and server_id = sid;
  if not found then raise exception 'Cargo não encontrado.'; end if;
  if r.is_default then raise exception 'O @everyone é automático.'; end if;
  if not exists (select 1 from server_members where server_id = sid and user_id = uid) then raise exception 'A pessoa não está no servidor.'; end if;
  owner := exists (select 1 from servers s where s.id = sid and s.owner_id = auth.uid());
  mytop := top_role(sid, auth.uid());
  if not owner and r.position >= mytop then raise exception 'Esse cargo está acima ou no seu nível.'; end if;
  if give then
    insert into member_roles (server_id, user_id, role_id) values (sid, uid, rid) on conflict do nothing;
  else
    delete from member_roles where server_id = sid and user_id = uid and role_id = rid;
  end if;
end $$;
grant execute on function public.set_member_role(uuid, uuid, uuid, boolean) to authenticated;

-- apelido no servidor (o seu: precisa "mudar apelido"; de outro: precisa "gerenciar apelidos" e hierarquia)
create or replace function public.set_server_nick(sid uuid, uid uuid, nick text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if uid = auth.uid() then
    if not has_perm(sid, 256) then raise exception 'Sem permissão para mudar apelido.'; end if;
  else
    if not has_perm(sid, 128) then raise exception 'Sem permissão para mudar o apelido de outros.'; end if;
    if top_role(sid, uid) >= top_role(sid, auth.uid())
       and not exists (select 1 from servers s where s.id = sid and s.owner_id = auth.uid())
       then raise exception 'Essa pessoa está acima de você.'; end if;
  end if;
  update server_members set nickname = nullif(left(trim(nick), 32), '') where server_id = sid and user_id = uid;
end $$;
grant execute on function public.set_server_nick(uuid, uuid, text) to authenticated;

-- expulsar (precisa "expulsar", e a pessoa precisa estar abaixo de você)
create or replace function public.kick_member(sid uuid, uid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if uid = auth.uid() then raise exception 'Use "sair do servidor".'; end if;
  if exists (select 1 from servers s where s.id = sid and s.owner_id = uid) then raise exception 'O dono não pode ser expulso.'; end if;
  if not has_perm(sid, 16) then raise exception 'Sem permissão para expulsar.'; end if;
  if top_role(sid, uid) >= top_role(sid, auth.uid())
     and not exists (select 1 from servers s where s.id = sid and s.owner_id = auth.uid())
     then raise exception 'Essa pessoa está acima ou no seu nível.'; end if;
  delete from server_members where server_id = sid and user_id = uid;
end $$;
grant execute on function public.kick_member(uuid, uuid) to authenticated;

-- banir (precisa "banir" + hierarquia); registra o banimento e remove do servidor
create or replace function public.ban_member(sid uuid, uid uuid, p_reason text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if uid = auth.uid() then raise exception 'Você não pode se banir.'; end if;
  if exists (select 1 from servers s where s.id = sid and s.owner_id = uid) then raise exception 'O dono não pode ser banido.'; end if;
  if not has_perm(sid, 32) then raise exception 'Sem permissão para banir.'; end if;
  if top_role(sid, uid) >= top_role(sid, auth.uid())
     and not exists (select 1 from servers s where s.id = sid and s.owner_id = auth.uid())
     then raise exception 'Essa pessoa está acima ou no seu nível.'; end if;
  insert into server_bans (server_id, user_id, by_id, reason) values (sid, uid, auth.uid(), nullif(left(trim(p_reason), 200), ''))
    on conflict (server_id, user_id) do update set by_id = excluded.by_id, reason = excluded.reason, created_at = now();
  delete from server_members where server_id = sid and user_id = uid;
end $$;
grant execute on function public.ban_member(uuid, uuid, text) to authenticated;

create or replace function public.unban_member(sid uuid, uid uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not has_perm(sid, 32) then raise exception 'Sem permissão.'; end if;
  delete from server_bans where server_id = sid and user_id = uid;
end $$;
grant execute on function public.unban_member(uuid, uuid) to authenticated;

-- canais: criar/editar/apagar agora exige "gerenciar canais"
drop policy if exists "channels insert" on public.channels;
create policy "channels insert" on public.channels for insert to authenticated with check (has_perm(server_id, 8));
drop policy if exists "channels update" on public.channels;
create policy "channels update" on public.channels for update to authenticated using (has_perm(server_id, 8)) with check (has_perm(server_id, 8));
drop policy if exists "channels delete" on public.channels;
create policy "channels delete" on public.channels for delete to authenticated using (has_perm(server_id, 8));

-- servidor: editar nome/ícone/convite agora exige "gerenciar servidor"
drop policy if exists "servers update" on public.servers;
create policy "servers update" on public.servers for update to authenticated using (has_perm(id, 2)) with check (has_perm(id, 2));

-- apagar mensagem dos outros: exige "gerenciar mensagens" no servidor do canal
drop policy if exists "msg delete" on public.messages;
create policy "msg delete" on public.messages for delete to authenticated using (
  author_id = auth.uid()
  or exists (select 1 from channels c where c.id = channel_id and has_perm(c.server_id, 64))
);

-- tempo real
do $$ begin alter publication supabase_realtime add table public.roles; exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.member_roles; exception when duplicate_object then null; end $$;
