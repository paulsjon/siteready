// Stand-in for the Supabase client in tests: one signed-in user (or nobody) and a few rows
// per table. It filters like the real client but knows no access rules: each test gives it
// the rows the database would return to that user. The rules are proven in supabase/tests.
import { vi } from 'vitest';

type Row = Record<string, unknown>;
type Failure = { code: string; message: string };

export const fake = {
  userId: null as string | null,
  tables: {} as Record<string, Row[]>,
  signUp: vi.fn(),
  // Called for every insert. Returns the database's refusal, or null to accept the row.
  onInsert: vi.fn<(table: string, row: Row) => Failure | null>(),
};

export function resetFake() {
  fake.userId = null;
  fake.tables = {};
  fake.signUp.mockReset().mockResolvedValue({ data: { user: { id: 'id-new' }, session: null }, error: null });
  fake.onInsert.mockReset().mockReturnValue(null);
}

function query(rows: Row[]) {
  const result = Promise.resolve({ data: rows, error: null });
  return {
    eq: (column: string, value: unknown) => query(rows.filter((row) => row[column] === value)),
    in: (column: string, values: unknown[]) => query(rows.filter((row) => values.includes(row[column]))),
    order: (column: string, options?: { ascending?: boolean }) => {
      const sorted = [...rows].sort((a, b) => String(a[column]).localeCompare(String(b[column])));
      return query(options?.ascending === false ? sorted.reverse() : sorted);
    },
    maybeSingle: async () => ({ data: rows[0] ?? null, error: null }),
    then: result.then.bind(result),
  };
}

export const supabase = {
  auth: {
    onAuthStateChange: (callback: (event: string, session: unknown) => void) => {
      queueMicrotask(() => callback('INITIAL_SESSION', fake.userId ? { user: { id: fake.userId } } : null));
      return { data: { subscription: { unsubscribe: () => {} } } };
    },
    signUp: fake.signUp,
  },
  from: (table: string) => ({
    select: () => query(fake.tables[table] ?? []),
    insert: async (row: Row) => ({ data: null, error: fake.onInsert(table, row) }),
  }),
};
