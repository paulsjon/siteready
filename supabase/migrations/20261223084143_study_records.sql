-- Validity rules, records, sign-offs, readiness sign-offs and internal checks.
-- RLS on and no policies yet (deny-all): reads and writes arrive with AC2-AC6,
-- the is_current and void triggers with AC3 and AC5. No DELETE policy, ever (T13).

create table public.validity_rules (
  study_id      uuid not null references public.studies (id),
  record_type   text not null references public.record_types (code),
  required_in   public.study_status[] not null default '{}',
  validity_days integer check (validity_days > 0),
  tier          smallint not null check (tier between 1 and 3),
  needs_signoff boolean not null,
  primary key (study_id, record_type)
);

create table public.records (
  id                 uuid primary key default gen_random_uuid(),
  study_id           uuid not null references public.studies (id),
  record_type        text not null references public.record_types (code),
  owner_id           uuid references public.profiles (id),          -- personal records only
  version_label      text,
  protocol_record_id uuid references public.records (id),           -- protocol training only
  effective_on       date,
  expires_on         date,
  storage_location   text,
  state              text,                                          -- e.g. excursion open/closed
  supersedes_id      uuid references public.records (id),
  is_current         boolean not null default true,
  created_by         uuid not null default auth.uid() references public.profiles (id),
  created_at         timestamptz not null default now()
);

create index records_current_idx on public.records (study_id, record_type) where is_current;

create table public.signoffs (
  id        uuid primary key default gen_random_uuid(),
  record_id uuid not null references public.records (id),
  signer_id uuid not null default auth.uid() references public.profiles (id),
  kind      public.signoff_kind not null,
  signed_at timestamptz not null default now(),
  voided_at timestamptz
);

create index signoffs_record_id_idx on public.signoffs (record_id);

create table public.readiness_signoffs (
  id        uuid primary key default gen_random_uuid(),
  study_id  uuid not null references public.studies (id),
  signed_by uuid not null default auth.uid() references public.profiles (id),
  signed_at timestamptz not null default now(),
  voided_at timestamptz
);

create table public.internal_checks (
  id         uuid primary key default gen_random_uuid(),
  record_id  uuid not null references public.records (id),
  checked_by uuid not null default auth.uid() references public.profiles (id),
  checked_at timestamptz not null default now(),
  note       text
);

create index internal_checks_record_id_idx on public.internal_checks (record_id);

alter table public.validity_rules     enable row level security;
alter table public.records            enable row level security;
alter table public.signoffs           enable row level security;
alter table public.readiness_signoffs enable row level security;
alter table public.internal_checks    enable row level security;

-- New study: copy the record-type defaults into its validity rules (the CRC edits them later).
create or replace function app.seed_validity_rules()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.validity_rules (study_id, record_type, required_in, validity_days, tier, needs_signoff)
  select new.id, rt.code, rt.default_required_in, rt.default_validity_days, rt.default_tier, rt.default_needs_signoff
  from public.record_types rt;
  return null;
end;
$$;

create trigger seed_validity_rules
  after insert on public.studies
  for each row execute function app.seed_validity_rules();
