import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../lib/supabase';

export type Profile = {
  id: string;
  display_name: string;
  status: 'pending' | 'active';
  is_crc_lead: boolean;
};

export type Account =
  | { state: 'loading' }
  | { state: 'signed-out' }
  | { state: 'error' }
  | { state: 'ready'; profile: Profile };

// The signed-in user and their own profile. `reload` reads the profile again, for example
// after the CRC lead has approved the account.
export function useAccount() {
  const [account, setAccount] = useState<Account>({ state: 'loading' });
  const [userId, setUserId] = useState<string | null>();
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    // Only stores the id: calling Supabase inside this callback can block the client.
    const { data } = supabase.auth.onAuthStateChange((_event, session) => {
      setUserId(session?.user.id ?? null);
    });
    return () => data.subscription.unsubscribe();
  }, []);

  useEffect(() => {
    if (userId === undefined) return;
    if (userId === null) {
      setAccount({ state: 'signed-out' });
      return;
    }
    let outdated = false;
    setAccount({ state: 'loading' });
    const load = async () => {
      const { data, error } = await supabase
        .from('profiles')
        .select('id, display_name, status, is_crc_lead')
        .eq('id', userId)
        .maybeSingle<Profile>();
      if (outdated) return;
      setAccount(error || !data ? { state: 'error' } : { state: 'ready', profile: data });
    };
    load().catch(() => {
      if (!outdated) setAccount({ state: 'error' });
    });
    return () => {
      outdated = true;
    };
  }, [userId, attempt]);

  const reload = useCallback(() => setAttempt((n) => n + 1), []);
  return { account, reload };
}

// Ends the session on this device. Works even if the account no longer exists.
export async function signOut() {
  await supabase.auth.signOut({ scope: 'local' });
}
