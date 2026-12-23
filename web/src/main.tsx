import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import { BrowserRouter } from 'react-router';
import './styles.css';

const root = createRoot(document.getElementById('root')!);

// Loaded here, not at the top, so that a wrong configuration shows a message instead of a
// blank page (lib/config.ts).
import('./App')
  .then(({ App }) =>
    root.render(
      <StrictMode>
        <BrowserRouter>
          <App />
        </BrowserRouter>
      </StrictMode>,
    ),
  )
  .catch((error: unknown) =>
    root.render(
      <main className="card">
        <h1>SiteReady could not start</h1>
        <p role="alert">{error instanceof Error ? error.message : 'Unknown error'}</p>
      </main>,
    ),
  );
