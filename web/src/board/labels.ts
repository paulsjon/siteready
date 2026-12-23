import type { StudyRole, StudyStatus } from '../study/loadStudies';
import type { ItemState, Summary } from './loadBoard';

export const stateLabels: Record<ItemState, string> = {
  missing: 'Missing',
  outdated: 'Outdated',
  unsigned: 'Unsigned',
  open: 'Open',
  expiring: 'Expiring',
  ok: 'In order',
};

export const statusLabels: Record<StudyStatus, string> = {
  feasibility: 'Feasibility',
  start_up: 'Start-up',
  active: 'Active',
  close_out: 'Close-out',
  archived: 'Archived',
};

export const roleLabels: Record<StudyRole, string> = {
  crc: 'CRC',
  pi: 'PI',
  study_staff: 'Study staff',
  pharmacist: 'Pharmacist',
  site_monitor: 'Site monitor',
  site_qm: 'Site QM',
  sponsor_cra: 'Sponsor CRA',
};

export const tierLabel = (tier: number) => (tier === 3 ? 'Critical' : tier === 2 ? 'Major' : 'Standard');

// Records without an owner belong to the whole study.
export const personLabel = (person: string | null) => person ?? 'Study';

export const gapsLabel = (count: number) => (count === 1 ? '1 gap' : `${count} gaps`);

export const percentLabel = (summary: Summary) => `${summary.readiness_pct.toFixed(1)} %`;

const dateTime = new Intl.DateTimeFormat('en-GB', { dateStyle: 'medium', timeStyle: 'short' });
export const dateLabel = (iso: string) => dateTime.format(new Date(iso));

// A day without a time (`yyyy-mm-dd`), the same in every time zone.
const day = new Intl.DateTimeFormat('en-GB', { dateStyle: 'medium', timeZone: 'UTC' });
export const dayLabel = (date: string | null) => (date ? day.format(new Date(date)) : '–');
