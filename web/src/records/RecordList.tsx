import { Fragment, type ReactNode, useId, useState } from 'react';
import { dateLabel, dayLabel } from '../board/labels';
import type { Study } from '../study/loadStudies';
import type { RecordClass, RecordsData, RecordType, StudyRecord } from './loadRecords';
import { type FormTask, RecordForm } from './RecordForm';

type Props = {
  title: string;
  recordClass: RecordClass;
  ownerId?: string; // personal records: whose
  study: Study;
  data: RecordsData;
  signature: (type: RecordType, record: StudyRecord) => ReactNode;
  reload: () => Promise<boolean>;
};

// One class of records: every type with its current records, and the form to change them.
export function RecordList({ title, recordClass, ownerId, study, data, signature, reload }: Props) {
  const [task, setTask] = useState<FormTask | null>(null);
  const [shownHistory, setShownHistory] = useState<string | null>(null);

  // Convenience only: the database decides who changes which records.
  const canChange =
    study.status !== 'archived' && data.role === (recordClass === 'shared_ip' ? 'pharmacist' : 'crc');
  const types = data.types.filter((t) => t.class === recordClass);
  const byId = new Map(data.records.map((r) => [r.id, r]));
  const currentOf = (type: RecordType) =>
    data.records.filter((r) => r.record_type === type.code && r.is_current && r.owner_id === (ownerId ?? null));
  const addable = types.filter((t) => t.multi_instance || currentOf(t).length === 0);
  // The current protocol first, then the newest.
  const protocols = data.records
    .filter((r) => r.record_type === 'protocol')
    .sort((a, b) => Number(b.is_current) - Number(a.is_current));

  function earlierVersions(record: StudyRecord) {
    const versions: StudyRecord[] = [];
    let older = record.supersedes_id && byId.get(record.supersedes_id);
    while (older) {
      versions.push(older);
      older = older.supersedes_id && byId.get(older.supersedes_id);
    }
    return versions;
  }

  const newVersion = (type: RecordType, record: StudyRecord, action: string, state = record.state) =>
    setTask({ title: `${action}: ${type.name}, ${record.version_label}`, types: [type], previous: record, state, ownerId });

  const titleId = useId();
  return (
    <section aria-labelledby={titleId}>
      <h2 id={titleId}>{title}</h2>
      {task && (
        <RecordForm
          key={task.title}
          study={study}
          task={task}
          protocols={protocols}
          onCancel={() => setTask(null)}
          onSaved={async () => {
            await reload();
            setTask(null);
          }}
        />
      )}
      {canChange && !task && addable.length > 0 && (
        <button type="button" onClick={() => setTask({ title: 'Add record', types: addable, previous: null, state: null, ownerId })}>
          Add record
        </button>
      )}
      <div className="scroll">
        <table>
          <thead>
            <tr>
              <th>Record</th><th>Version</th><th>Valid from</th><th>Valid until</th><th>Storage location</th><th>Details</th><th>Actions</th>
            </tr>
          </thead>
          <tbody>
            {types.map((type) => {
              const current = currentOf(type);
              if (current.length === 0) {
                return (
                  <tr key={type.code}>
                    <td>{type.name}</td>
                    <td colSpan={6} className="muted">No record yet</td>
                  </tr>
                );
              }
              return current.map((record) => {
                const earlier = earlierVersions(record);
                const showsHistory = shownHistory === record.id;
                const label = `${type.name} ${record.version_label ?? ''}`;
                return (
                  <Fragment key={record.id}>
                    <tr>
                      <td>{type.name}</td>
                      <td>{record.version_label}</td>
                      <td>{dayLabel(record.effective_on)}</td>
                      <td>{dayLabel(record.valid_until)}</td>
                      <td>{record.storage_location}</td>
                      <td>
                        <Details record={record} byId={byId} />
                        {signature(type, record)}
                      </td>
                      <td>
                        <div className="row-actions">
                          {canChange && (
                            <button
                              type="button"
                              className="secondary small"
                              aria-label={`New version of ${label}`}
                              onClick={() => newVersion(type, record, 'New version')}
                            >
                              New version
                            </button>
                          )}
                          {canChange && record.state === 'open' && (
                            <button
                              type="button"
                              className="secondary small"
                              aria-label={`Close excursion ${record.version_label ?? ''}`}
                              onClick={() => newVersion(type, record, 'Close excursion', 'closed')}
                            >
                              Close excursion
                            </button>
                          )}
                          {canChange && record.state === 'closed' && (
                            <button
                              type="button"
                              className="secondary small"
                              aria-label={`Reopen ${record.version_label ?? ''}`}
                              onClick={() => newVersion(type, record, 'Reopen excursion', 'open')}
                            >
                              Reopen
                            </button>
                          )}
                          {earlier.length > 0 && (
                            <button
                              type="button"
                              className="secondary small"
                              aria-expanded={showsHistory}
                              aria-label={`${showsHistory ? 'Hide' : 'Show'} history of ${label}`}
                              onClick={() => setShownHistory(showsHistory ? null : record.id)}
                            >
                              {showsHistory ? 'Hide history' : 'Show history'}
                            </button>
                          )}
                        </div>
                      </td>
                    </tr>
                    {showsHistory && (
                      <tr>
                        <td colSpan={7}>
                          <p className="hint">
                            Version {record.version_label} entered by {record.entered_by}, {dateLabel(record.created_at)}. Before that:
                          </p>
                          <ul aria-label={`Earlier versions of ${type.name}`}>
                            {earlier.map((old) => (
                              <li key={old.id}>
                                <strong>{old.version_label}</strong>, valid from {dayLabel(old.effective_on)}
                                {old.valid_until && ` until ${dayLabel(old.valid_until)}`}, {old.storage_location}
                                {old.state && `, ${old.state}`}
                                {old.protocol_record_id && `, for protocol ${byId.get(old.protocol_record_id)?.version_label}`}. Entered
                                by {old.entered_by}, {dateLabel(old.created_at)}
                              </li>
                            ))}
                          </ul>
                        </td>
                      </tr>
                    )}
                  </Fragment>
                );
              });
            })}
          </tbody>
        </table>
      </div>
    </section>
  );
}

function Details({ record, byId }: { record: StudyRecord; byId: Map<string, StudyRecord> }) {
  if (record.state) {
    return <span className={record.state === 'open' ? 'critical-text' : undefined}>{record.state === 'open' ? 'Open' : 'Closed'}</span>;
  }
  const protocol = record.protocol_record_id && byId.get(record.protocol_record_id);
  if (!protocol) return null;
  return protocol.is_current ? (
    <>Covers protocol {protocol.version_label}</>
  ) : (
    <span className="critical-text">Covers protocol {protocol.version_label} (no longer current)</span>
  );
}
