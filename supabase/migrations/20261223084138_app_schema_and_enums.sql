-- Schema `app` for helper functions (not exposed through the Data API) and the
-- enums of docs/data-model.md. Enums live in `public` with the tables that use them.

create schema if not exists app;

create type public.account_status as enum ('pending', 'active');

create type public.study_status as enum (
  'feasibility', 'start_up', 'active', 'close_out', 'archived'
);

create type public.study_role as enum (
  'crc', 'pi', 'study_staff', 'pharmacist', 'site_monitor', 'site_qm', 'sponsor_cra'
);

create type public.record_class as enum ('shared_study', 'shared_ip', 'personal');

create type public.signoff_kind as enum (
  'owner', 'delegation_creator', 'delegation_member', 'delegation_approver', 'ip_closure'
);
