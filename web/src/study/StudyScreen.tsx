import type { ReactNode } from 'react';
import { useSearchParams } from 'react-router';
import { useLoaded } from '../lib/useLoaded';
import { loadStudies, type Study } from './loadStudies';
import { StudyPicker } from './StudyPicker';

type Props = {
  title: string;
  children: (study: Study, reloadStudies: () => Promise<boolean>) => ReactNode;
};

// Title, study picker and loading states of a screen that shows one study at a time.
export function StudyScreen({ title, children }: Props) {
  const { data: studies, failed, reload } = useLoaded(loadStudies);
  const [params, setParams] = useSearchParams();
  // The study in the address, otherwise the first one.
  const study = studies?.find((s) => s.code === params.get('study')) ?? studies?.[0];

  return (
    <>
      <h1>{title}</h1>
      {failed && <LoadError onRetry={reload} />}
      {!studies && !failed && <p role="status">Loading…</p>}
      {studies && !study && <p>There is no study for you yet. The CRC of a study adds its members.</p>}
      {studies && study && (
        <>
          <StudyPicker studies={studies} selected={study} onSelect={(code) => setParams({ study: code })} />
          {children(study, reload)}
        </>
      )}
    </>
  );
}

export function LoadError({ onRetry }: { onRetry: () => Promise<boolean> }) {
  return (
    <div>
      <p role="alert">The data could not be loaded. Check your connection and try again.</p>
      <button type="button" onClick={() => void onRetry()}>Try again</button>
    </div>
  );
}
