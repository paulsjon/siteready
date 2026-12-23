// Stand-in for the Supabase client in tests: one signed-in user (or nobody) and a few rows
// per table. It filters like the real client but knows no access rules: each test gives it
// the rows the database would return to that user. The rules are proven in supabase/tests.
import { vi } from 'vitest';

type Row = Record<string, unknown>;
type Failure = { code: string; message: string };

export const fake = {
  userId: null as string | null,
  // Rows per table; database functions (`rpc`) read the entry with their name.
  tables: {} as Record<string, Row[]>,
  signUp: vi.fn(),
  // Called for every insert. Returns the database's refusal, or null to accept the row.
  onInsert: vi.fn<(table: string, row: Row) => Failure | null>(),
  // Called for every update, before it is applied to the rows that match the filters.
  onUpdate: vi.fn<(table: string, values: Row, filters: Row) => Failure | null>(),
};

export function resetFake() {
  fake.userId = null;
  fake.tables = {};
  fake.signUp.mockReset().mockResolvedValue({ data: { user: { id: 'id-new' }, session: null }, error: null });
  fake.onInsert.mockReset().mockReturnValue(null);
  fake.onUpdate.mockReset().mockReturnValue(null);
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

function insert(table: string, row: Row) {
  const error = fake.onInsert(table, row);
  const result = Promise.resolve({ data: null, error });
  return {
    then: result.then.bind(result),
    // The saved row: a test that needs it adds it to the table in `onInsert`.
    select: () => ({ single: async () => ({ data: error ? null : fake.tables[table]!.at(-1), error }) }),
  };
}

function update(table: string, values: Row) {
  const filters: Row = {};
  const builder = {
    eq: (column: string, value: unknown) => {
      filters[column] = value;
      return builder;
    },
    select: async () => {
      const error = fake.onUpdate(table, values, filters);
      if (error) return { data: null, error };
      const rows = (fake.tables[table] ?? []).filter((row) => Object.entries(filters).every(([c, v]) => row[c] === v));
      for (const row of rows) Object.assign(row, values);
      return { data: rows, error: null };
    },
  };
  return builder;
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
    insert: (row: Row) => insert(table, row),
    update: (values: Row) => update(table, values),
  }),
  rpc: (name: string) => query(fake.tables[name] ?? []),
};
