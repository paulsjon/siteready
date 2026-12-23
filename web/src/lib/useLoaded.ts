import { useCallback, useEffect, useRef, useState } from 'react';

// Runs `load` and keeps its result. Pass a stable function (module level or useCallback):
// a new function means new data, and the old data is no longer returned, so one study never
// shows the figures of another. `reload` keeps the old data until the new data is there.
export function useLoaded<T>(load: () => Promise<T>) {
  const [result, setResult] = useState<{ load: () => Promise<T>; data?: T; failed: boolean }>();
  const latest = useRef(0);

  const reload = useCallback(async () => {
    const run = ++latest.current;
    const next = await load().then(
      (data) => ({ load, data, failed: false }),
      () => ({ load, failed: true }),
    );
    if (run === latest.current) setResult(next);
    return !next.failed;
  }, [load]);

  useEffect(() => {
    void reload();
    return () => {
      latest.current++;
    };
  }, [reload]);

  const current = result?.load === load ? result : undefined;
  return { data: current?.data, failed: current?.failed ?? false, reload };
}
