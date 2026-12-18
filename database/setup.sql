-- MA Computer Online Service: initial private, owner-scoped schema
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default 'মোঃ বাশার বিশ্বাস',
  created_at timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', 'মোঃ বাশার বিশ্বাস'))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

create table if not exists public.deed_writers (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  name text not null,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.mutation_applications (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  deed_writer_id uuid references public.deed_writers(id) on delete set null,
  source_name text not null default 'সরাসরি জমির মালিক',
  customer_name text,
  father_name text,
  mother_name text,
  mobile text,
  address text,
  application_number text,
  case_number text,
  land_area text,
  application_date date,
  latest_status text,
  deed_number text,
  deed_date date,
  deed_value numeric(14,2),
  khatian_number text,
  latest_khatian_number text,
  dag_number text,
  mouza text,
  district text,
  upazila text,
  original_pdf_path text,
  notes text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists mutation_application_number_per_owner
on public.mutation_applications(owner_id, application_number)
where application_number is not null and application_number <> '';

create table if not exists public.mutation_status_updates (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  application_id uuid not null references public.mutation_applications(id) on delete cascade,
  status_text text not null,
  checked_at timestamptz not null default now(),
  evidence_path text,
  notes text
);

create table if not exists public.financial_transactions (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade default auth.uid(),
  application_id uuid references public.mutation_applications(id) on delete set null,
  deed_writer_id uuid references public.deed_writers(id) on delete set null,
  transaction_type text not null check (transaction_type in ('income','expense','customer_payment','government_fee','due')),
  description text not null,
  amount numeric(14,2) not null default 0 check (amount >= 0),
  transaction_date date not null default current_date,
  created_at timestamptz not null default now()
);

create index if not exists mutation_owner_created_idx on public.mutation_applications(owner_id, created_at desc);
create index if not exists status_application_checked_idx on public.mutation_status_updates(application_id, checked_at desc);
create index if not exists finance_owner_date_idx on public.financial_transactions(owner_id, transaction_date desc);

alter table public.profiles enable row level security;
alter table public.deed_writers enable row level security;
alter table public.mutation_applications enable row level security;
alter table public.mutation_status_updates enable row level security;
alter table public.financial_transactions enable row level security;

drop policy if exists "profile owner only" on public.profiles;
create policy "profile owner only" on public.profiles for all to authenticated
using (id = (select auth.uid())) with check (id = (select auth.uid()));

drop policy if exists "deed writers owner only" on public.deed_writers;
create policy "deed writers owner only" on public.deed_writers for all to authenticated
using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));

drop policy if exists "applications owner only" on public.mutation_applications;
create policy "applications owner only" on public.mutation_applications for all to authenticated
using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));

drop policy if exists "status updates owner only" on public.mutation_status_updates;
create policy "status updates owner only" on public.mutation_status_updates for all to authenticated
using (owner_id = (select auth.uid())) with check (
  owner_id = (select auth.uid()) and exists (
    select 1 from public.mutation_applications a
    where a.id = application_id and a.owner_id = (select auth.uid())
  )
);

drop policy if exists "finance owner only" on public.financial_transactions;
create policy "finance owner only" on public.financial_transactions for all to authenticated
using (owner_id = (select auth.uid())) with check (
  owner_id = (select auth.uid()) and (
    application_id is null or exists (
      select 1 from public.mutation_applications a
      where a.id = application_id and a.owner_id = (select auth.uid())
    )
  )
);

-- Private bucket for uploaded mutation PDFs
insert into storage.buckets (id, name, public)
values ('mutation-documents', 'mutation-documents', false)
on conflict (id) do nothing;

drop policy if exists "owner can manage own mutation documents" on storage.objects;
create policy "owner can manage own mutation documents"
on storage.objects for all to authenticated
using (bucket_id = 'mutation-documents' and (storage.foldername(name))[1] = (select auth.uid())::text)
with check (bucket_id = 'mutation-documents' and (storage.foldername(name))[1] = (select auth.uid())::text);
