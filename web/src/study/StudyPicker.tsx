import type { Study } from './loadStudies';

export function StudyPicker({ studies, selected, onSelect }: { studies: Study[]; selected: Study; onSelect: (code: string) => void }) {
  return (
    <div className="picker">
      <label htmlFor="study">Study</label>
      <select id="study" value={selected.code} onChange={(e) => onSelect(e.target.value)}>
        {studies.map((study) => (
          <option key={study.id} value={study.code}>{`${study.code} – ${study.title}`}</option>
        ))}
      </select>
    </div>
  );
}
