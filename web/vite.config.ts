import react from '@vitejs/plugin-react';
import { defineConfig } from 'vitest/config';

export default defineConfig({
  plugins: [react()],
  // The address supabase/config.jsonc expects (auth.site_url).
  server: { host: '127.0.0.1', port: 3000, strictPort: true },
  test: { environment: 'jsdom' },
});
