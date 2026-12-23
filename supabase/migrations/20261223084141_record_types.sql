-- Reference list of the 18 v1 record types; they cover the 21 RACI artifacts
-- (CV 05.02.04-.06 is one type `cv`; protocol and amendments are one type `protocol`
-- with versions). Tiers from docs/spec.md (risk weighting). Read-only for everyone.
--
-- default_required_in (Jon, 2026-12-23):
--   feasibility: confidentiality agreement, feasibility documentation
--   start_up:    + protocol, ethics, contract, source template, personal records,
--                  IP handling instructions
--   active:      + IP shipment receipt, accountability log, storage/temperature log
--   close_out:   + end-of-trial notification, IP return, IP destruction certificate
--   archived:    nothing
-- IP excursions are never required_in: an open excursion is a gap in any status.
-- default_validity_days is null (no expiry) until the CRC sets a period per study.

create table public.record_types (
  code                  text primary key,
  name                  text not null,
  tmf_ref               text,
  class                 public.record_class not null,
  default_tier          smallint not null check (default_tier between 1 and 3),
  default_needs_signoff boolean not null default false,
  default_required_in   public.study_status[] not null default '{}',
  default_validity_days integer check (default_validity_days > 0)
);

alter table public.record_types enable row level security;

create policy record_types_select on public.record_types
  for select to authenticated
  using (app.is_active());

insert into public.record_types
  (code, name, tmf_ref, class, default_tier, default_needs_signoff, default_required_in)
values
  -- Shared study records
  ('confidentiality_agreement', 'Confidentiality agreement',                   '05.01.02',
     'shared_study', 1, false, '{feasibility,start_up,active,close_out}'),
  ('feasibility',               'Feasibility documentation',                   '05.01.03',
     'shared_study', 1, false, '{feasibility,start_up,active,close_out}'),
  ('protocol',                  'Protocol and amendments',                     '02.01.02/02.01.04',
     'shared_study', 2, false, '{start_up,active,close_out}'),
  ('ethics_approval',           'Ethics approval of the current protocol version', '04.01.02',
     'shared_study', 3, false, '{start_up,active,close_out}'),
  ('contract',                  'Contract',                                    '05.02.12',
     'shared_study', 2, false, '{start_up,active,close_out}'),
  ('source_template',           'Blank source-document template',              null,
     'shared_study', 2, false, '{start_up,active,close_out}'),
  ('end_of_trial_notification', 'End-of-trial notification',                   '04.03.03',
     'shared_study', 2, false, '{close_out}'),
  -- Shared IP records (shipment/log level)
  ('ip_handling_instructions',  'IP handling instructions',                    '06.01.02',
     'shared_ip', 2, false, '{start_up,active,close_out}'),
  ('ip_shipment_receipt',       'IP shipment receipt',                         '06.01.04',
     'shared_ip', 3, false, '{active,close_out}'),
  ('ip_accountability_log',     'IP accountability log',                       '06.01.05',
     'shared_ip', 3, false, '{active,close_out}'),
  ('ip_return',                 'IP return to sponsor',                        '06.01.10',
     'shared_ip', 2, false, '{close_out}'),
  ('ip_destruction',            'IP destruction certificate',                  '06.01.11',
     'shared_ip', 2, false, '{close_out}'),
  ('ip_storage_log',            'IP storage/temperature log',                  '06.04.01',
     'shared_ip', 3, false, '{active,close_out}'),
  ('ip_excursion',              'IP temperature excursion (open/closed)',      '06.04.02',
     'shared_ip', 3, false, '{}'),
  -- Personal records (owner signs off)
  ('cv',                        'Curriculum vitae',                            '05.02.04-05.02.06',
     'personal', 2, true, '{start_up,active,close_out}'),
  ('gcp_training',              'GCP training / qualification',                '05.02.07',
     'personal', 2, true, '{start_up,active,close_out}'),
  ('protocol_training',         'Protocol training (per protocol version)',    '05.03.03',
     'personal', 3, true, '{start_up,active,close_out}'),
  ('delegation_entry',          'Delegation-log entry',                        '05.02.18',
     'personal', 3, true, '{start_up,active,close_out}');
