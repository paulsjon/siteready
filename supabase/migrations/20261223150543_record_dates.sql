-- A record cannot expire before its effective date (AC3-records). The same day is allowed:
-- a record is valid through its last day. Either date may be empty. As a check constraint it
-- runs after the insert policies, so callers without write access still get 42501.
alter table public.records
  add constraint records_dates_in_order
  check (expires_on >= effective_on);
