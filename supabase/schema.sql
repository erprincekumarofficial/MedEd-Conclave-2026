-- MedEd Conclave app: run once in Supabase → SQL Editor → New query → Run

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  code text unique not null,
  salutation text, first_name text not null default '', last_name text,
  job_title text, department text, organization text, city text, state text, country text,
  hpe_experience boolean not null default false, years_experience int, expertise text,
  workshop text, reg_type text default 'Attendee',
  show_in_directory boolean not null default true,
  created_at timestamptz not null default now()
);
create table public.profile_private (            -- never visible to other delegates
  id uuid primary key references public.profiles(id) on delete cascade,
  mobile text, age int, gender text, pincode text
);
create table public.connections (
  id bigint generated always as identity primary key,
  requester uuid not null references public.profiles(id) on delete cascade,
  addressee uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined')),
  created_at timestamptz not null default now(),
  unique (requester, addressee), check (requester <> addressee)
);
create table public.messages (
  id bigint generated always as identity primary key,
  sender uuid not null references public.profiles(id) on delete cascade,
  receiver uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 2000),
  created_at timestamptz not null default now()
);
create table public.posts (
  id bigint generated always as identity primary key,
  author uuid not null references public.profiles(id) on delete cascade,
  body text not null check (char_length(body) between 1 and 1000),
  created_at timestamptz not null default now()
);
create table public.post_likes (
  post_id bigint references public.posts(id) on delete cascade,
  user_id uuid references public.profiles(id) on delete cascade,
  primary key (post_id, user_id)
);
create table public.announcements (
  id bigint generated always as identity primary key,
  title text not null, body text, created_at timestamptz not null default now()
);

-- Create profile automatically when someone registers
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare m jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
begin
  insert into public.profiles (id, code, salutation, first_name, last_name, job_title, department, organization,
    city, state, country, hpe_experience, years_experience, expertise, workshop, reg_type, show_in_directory)
  values (new.id, upper(substr(replace(new.id::text, '-', ''), 1, 8)), m->>'salutation', coalesce(m->>'first_name', ''),
    m->>'last_name', m->>'job_title', m->>'department', m->>'organization', m->>'city', m->>'state',
    coalesce(nullif(m->>'country', ''), 'India'), coalesce(m->>'hpe_experience', 'false') = 'true',
    case when (m->>'years_experience') ~ '^\d+$' then (m->>'years_experience')::int end,
    m->>'expertise', m->>'workshop', coalesce(nullif(m->>'reg_type', ''), 'Attendee'),
    coalesce(m->>'show_in_directory', 'true') = 'true');
  insert into public.profile_private (id, mobile, age, gender, pincode)
  values (new.id, m->>'mobile', case when (m->>'age') ~ '^\d+$' then (m->>'age')::int end, m->>'gender', m->>'pincode');
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- Helpers used by security rules
create or replace function public.linked(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from connections where (requester = a and addressee = b) or (requester = b and addressee = a));
$$;
create or replace function public.connected(a uuid, b uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from connections where status = 'accepted'
    and ((requester = a and addressee = b) or (requester = b and addressee = a)));
$$;

-- Connect by QR / code (works even if the other person is hidden from the directory)
create or replace function public.request_by_code(p_code text) returns uuid
language plpgsql security definer set search_path = public as $$
declare target uuid;
begin
  if auth.uid() is null then raise exception 'Please log in first'; end if;
  select id into target from profiles where code = upper(p_code);
  if target is null then raise exception 'No delegate with that code'; end if;
  if target = auth.uid() then raise exception 'That is your own code'; end if;
  if exists (select 1 from connections where requester = target and addressee = auth.uid()) then
    update connections set status = 'accepted' where requester = target and addressee = auth.uid();
  else
    insert into connections (requester, addressee) values (auth.uid(), target) on conflict do nothing;
  end if;
  return target;
end $$;
revoke execute on function public.request_by_code(text) from public, anon;
grant execute on function public.request_by_code(text) to authenticated;

-- Row-level security
alter table public.profiles enable row level security;
alter table public.profile_private enable row level security;
alter table public.connections enable row level security;
alter table public.messages enable row level security;
alter table public.posts enable row level security;
alter table public.post_likes enable row level security;
alter table public.announcements enable row level security;

create policy "read visible profiles" on public.profiles for select to authenticated
  using (id = auth.uid() or show_in_directory or public.linked(auth.uid(), id));
create policy "update own profile" on public.profiles for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());
revoke update on public.profiles from authenticated;
grant update (salutation, first_name, last_name, job_title, department, organization, city, state, country,
  hpe_experience, years_experience, expertise, workshop, show_in_directory) on public.profiles to authenticated;

create policy "own private details" on public.profile_private for all to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

create policy "see own connections" on public.connections for select to authenticated
  using (auth.uid() in (requester, addressee));
create policy "send requests" on public.connections for insert to authenticated
  with check (requester = auth.uid() and status = 'pending');
create policy "answer requests" on public.connections for update to authenticated
  using (addressee = auth.uid()) with check (addressee = auth.uid());

create policy "read own messages" on public.messages for select to authenticated
  using (auth.uid() in (sender, receiver));
create policy "message connections only" on public.messages for insert to authenticated
  with check (sender = auth.uid() and public.connected(sender, receiver));

create policy "read wall" on public.posts for select to authenticated using (true);
create policy "write own posts" on public.posts for insert to authenticated with check (author = auth.uid());
create policy "delete own posts" on public.posts for delete to authenticated using (author = auth.uid());

create policy "read likes" on public.post_likes for select to authenticated using (true);
create policy "like" on public.post_likes for insert to authenticated with check (user_id = auth.uid());
create policy "unlike" on public.post_likes for delete to authenticated using (user_id = auth.uid());

create policy "read announcements" on public.announcements for select using (true);
-- Organisers add announcements in Table Editor (dashboard bypasses RLS)

-- Real-time updates
alter publication supabase_realtime add table public.messages, public.connections, public.posts,
  public.post_likes, public.announcements;

insert into public.announcements (title, body) values
  ('Welcome to MedEd Conclave', 'Use Delegates to find people, and Connections to accept requests.');
