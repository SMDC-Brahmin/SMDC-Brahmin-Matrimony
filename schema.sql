-- SMDC Brahmin Matrimony: PostgreSQL schema for Supabase
create extension if not exists pgcrypto;
create type public.profile_status as enum ('draft','pending','verified','rejected','suspended');
create type public.profile_gender as enum ('bride','groom','other');
create type public.interest_status as enum ('pending','accepted','declined','withdrawn');
create type public.subscription_status as enum ('pending','active','expired','cancelled','failed');
create type public.app_role as enum ('member','moderator','admin','super_admin');

create table public.member_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  profile_for text not null default 'self' check (profile_for in ('self','son','daughter','brother','sister','relative','friend')),
  gender public.profile_gender not null,
  display_name text not null,
  date_of_birth date not null,
  height_cm smallint check (height_cm between 100 and 230),
  marital_status text not null default 'never_married',
  mother_tongue text,
  languages text[] not null default '{}',
  religion text not null default 'Hindu',
  community text not null default 'Brahmin',
  sub_community text,
  gotra text,
  pravara text,
  rashi text,
  nakshatra text,
  manglik_status text,
  education text,
  occupation text,
  employer text,
  annual_income_band text,
  country text default 'India',
  state text,
  city text,
  about_me text,
  family_details text,
  photo_path text,
  status public.profile_status not null default 'pending',
  is_contact_visible boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (date_of_birth <= current_date - interval '18 years')
);
create index member_profiles_discovery_idx on public.member_profiles(status, gender, city, sub_community);
create index member_profiles_dob_idx on public.member_profiles(date_of_birth);

-- Keep direct identifiers in a separate table. No client-facing SELECT policy is intentionally
-- created for this table; trusted Edge Functions may access it with a service-role key.
create table public.private_member_data (
  member_id uuid primary key references public.member_profiles(id) on delete cascade,
  phone_e164 text,
  email_private text,
  exact_date_of_birth date,
  address_private text,
  identity_document_path text,
  consent_contact_sharing boolean not null default false,
  updated_at timestamptz not null default now()
);

create table public.partner_preferences (
  member_id uuid primary key references public.member_profiles(id) on delete cascade,
  min_age smallint default 21 check (min_age between 18 and 100),
  max_age smallint default 40 check (max_age between 18 and 100),
  min_height_cm smallint,
  max_height_cm smallint,
  marital_statuses text[] not null default '{never_married}',
  communities text[] not null default '{Brahmin}',
  sub_communities text[] not null default '{}',
  preferred_cities text[] not null default '{}',
  education_preferences text[] not null default '{}',
  occupation_preferences text[] not null default '{}',
  horoscope_required boolean not null default false,
  updated_at timestamptz not null default now(),
  check (min_age <= max_age)
);

create table public.profile_photos (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.member_profiles(id) on delete cascade,
  storage_path text not null,
  is_primary boolean not null default false,
  visibility text not null default 'members' check (visibility in ('private','members','connections')),
  moderation_status text not null default 'pending' check (moderation_status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);

create table public.interests (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.member_profiles(id) on delete cascade,
  receiver_id uuid not null references public.member_profiles(id) on delete cascade,
  status public.interest_status not null default 'pending',
  message text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique(sender_id, receiver_id),
  check(sender_id <> receiver_id)
);

create table public.shortlists (
  member_id uuid not null references public.member_profiles(id) on delete cascade,
  saved_member_id uuid not null references public.member_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key(member_id,saved_member_id),
  check(member_id <> saved_member_id)
);

create table public.membership_plans (
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  name text not null,
  duration_days integer not null check(duration_days > 0),
  price_paise bigint not null check(price_paise >= 0),
  features jsonb not null default '[]'::jsonb,
  is_active boolean not null default true,
  display_order smallint not null default 0,
  created_at timestamptz not null default now()
);
insert into public.membership_plans(code,name,duration_days,price_paise,features,display_order) values
('free','Free',0,0,'["Create profile","Limited browsing"]',1),
('silver','Silver',90,99900,'["More profile views","More interests"]',2),
('gold','Gold',180,199900,'["Contact access","Enhanced search"]',3),
('platinum','Platinum',365,299900,'["Priority visibility","Priority support"]',4)
on conflict(code) do nothing;

create table public.member_subscriptions (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.member_profiles(id) on delete cascade,
  plan_id uuid not null references public.membership_plans(id),
  status public.subscription_status not null default 'pending',
  starts_at timestamptz,
  ends_at timestamptz,
  gateway text,
  gateway_order_id text unique,
  gateway_payment_id text unique,
  created_at timestamptz not null default now()
);

create table public.payment_events (
  id uuid primary key default gen_random_uuid(),
  subscription_id uuid references public.member_subscriptions(id) on delete set null,
  provider_event_id text unique,
  event_type text not null,
  amount_paise bigint,
  currency text not null default 'INR',
  payload jsonb not null default '{}'::jsonb,
  processed_at timestamptz,
  created_at timestamptz not null default now()
);

create table public.member_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.member_profiles(id) on delete cascade,
  receiver_id uuid not null references public.member_profiles(id) on delete cascade,
  body text not null check(char_length(body) between 1 and 3000),
  read_at timestamptz,
  created_at timestamptz not null default now(),
  check(sender_id <> receiver_id)
);

create table public.user_roles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  role public.app_role not null default 'member',
  created_at timestamptz not null default now()
);

create table public.profile_reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.member_profiles(id) on delete cascade,
  reported_member_id uuid not null references public.member_profiles(id) on delete cascade,
  reason text not null,
  details text,
  status text not null default 'open' check(status in ('open','investigating','resolved','dismissed')),
  created_at timestamptz not null default now(),
  check(reporter_id <> reported_member_id)
);

create or replace function public.set_updated_at() returns trigger language plpgsql as $$ begin new.updated_at = now(); return new; end; $$;
create trigger member_profiles_updated before update on public.member_profiles for each row execute function public.set_updated_at();
create trigger interests_updated before update on public.interests for each row execute function public.set_updated_at();

create or replace function public.has_role(required_role public.app_role)
returns boolean language sql stable security definer set search_path=public as $$
 select exists(select 1 from public.user_roles r where r.user_id=auth.uid() and
 case required_role when 'moderator' then r.role in ('moderator','admin','super_admin') when 'admin' then r.role in ('admin','super_admin') when 'super_admin' then r.role='super_admin' else true end)
$$;

alter table public.member_profiles enable row level security;
alter table public.private_member_data enable row level security;
alter table public.partner_preferences enable row level security;
alter table public.profile_photos enable row level security;
alter table public.interests enable row level security;
alter table public.shortlists enable row level security;
alter table public.membership_plans enable row level security;
alter table public.member_subscriptions enable row level security;
alter table public.payment_events enable row level security;
alter table public.member_messages enable row level security;
alter table public.user_roles enable row level security;
alter table public.profile_reports enable row level security;

create policy "members read own profile or moderator" on public.member_profiles for select to authenticated using (id=auth.uid() or public.has_role('moderator'));
create policy "members create own profile" on public.member_profiles for insert to authenticated with check(id=auth.uid());
create policy "members update own profile" on public.member_profiles for update to authenticated using(id=auth.uid() or public.has_role('admin')) with check(id=auth.uid() or public.has_role('admin'));
-- Public discovery uses a safe view, not the base table, to avoid exposing full DOB or private fields.
create or replace view public.public_member_profiles with (security_invoker=true) as
 select id, display_name, gender, extract(year from age(date_of_birth))::int as age, height_cm,
 marital_status, mother_tongue, languages, community, sub_community, gotra, rashi, nakshatra,
 education, occupation, annual_income_band, country, state, city, about_me, photo_path, status, created_at
 from public.member_profiles where status='verified';
grant select on public.public_member_profiles to authenticated;
create policy "members manage own preferences" on public.partner_preferences for all to authenticated using(member_id=auth.uid() or public.has_role('admin')) with check(member_id=auth.uid() or public.has_role('admin'));
create policy "approved photos visible to authenticated" on public.profile_photos for select to authenticated using((moderation_status='approved' and visibility='members') or member_id=auth.uid() or public.has_role('moderator'));
create policy "members manage own photos" on public.profile_photos for insert to authenticated with check(member_id=auth.uid());
create policy "members delete own photos" on public.profile_photos for delete to authenticated using(member_id=auth.uid() or public.has_role('moderator'));
create policy "interest participants read" on public.interests for select to authenticated using(sender_id=auth.uid() or receiver_id=auth.uid() or public.has_role('moderator'));
create policy "members send own interest" on public.interests for insert to authenticated with check(sender_id=auth.uid());
create policy "receiver responds to interest" on public.interests for update to authenticated using(receiver_id=auth.uid() or public.has_role('moderator')) with check(receiver_id=auth.uid() or public.has_role('moderator'));
create policy "members manage own shortlist" on public.shortlists for all to authenticated using(member_id=auth.uid()) with check(member_id=auth.uid());
create policy "active plans readable" on public.membership_plans for select to anon,authenticated using(is_active=true);
create policy "members read own subscriptions" on public.member_subscriptions for select to authenticated using(member_id=auth.uid() or public.has_role('admin'));
create policy "members create own subscription" on public.member_subscriptions for insert to authenticated with check(member_id=auth.uid());
create policy "payment events admin only" on public.payment_events for select to authenticated using(public.has_role('admin'));
create policy "message participants read" on public.member_messages for select to authenticated using(sender_id=auth.uid() or receiver_id=auth.uid());
create policy "members send own messages" on public.member_messages for insert to authenticated with check(sender_id=auth.uid());
create policy "users read own role" on public.user_roles for select to authenticated using(user_id=auth.uid() or public.has_role('admin'));
create policy "members create reports" on public.profile_reports for insert to authenticated with check(reporter_id=auth.uid());
create policy "reporter and moderators read reports" on public.profile_reports for select to authenticated using(reporter_id=auth.uid() or public.has_role('moderator'));
create policy "moderators update reports" on public.profile_reports for update to authenticated using(public.has_role('moderator')) with check(public.has_role('moderator'));

-- IMPORTANT: public_member_profiles is the only discovery surface. Do not query member_profiles
-- directly for other members. private_member_data intentionally has no client SELECT policy.
-- Reveal contact only via a trusted Edge Function after accepted interest + active subscription.
-- Never use service-role keys in mobile/web apps.

