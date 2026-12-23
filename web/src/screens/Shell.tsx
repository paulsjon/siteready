import { NavLink, Outlet, useLocation } from 'react-router';
import { type Profile, signOut } from '../auth/useAccount';

export function Shell({ profile }: { profile: Profile }) {
  // Keeps the chosen study (`?study=…`) when changing the screen.
  const { search } = useLocation();
  return (
    <>
      <header className="topbar">
        <strong>SiteReady</strong>
        <nav aria-label="Main">
          <NavLink to={`/board${search}`}>Board</NavLink>
          <NavLink to={`/records${search}`}>Records</NavLink>
          <NavLink to={`/team${search}`}>Team</NavLink>
          {/* Convenience only: the database refuses admin actions by anyone else. */}
          {profile.is_crc_lead && <NavLink to="/admin">Admin</NavLink>}
        </nav>
        <span className="user">{profile.display_name}</span>
        <button type="button" className="secondary" onClick={() => void signOut()}>Sign out</button>
      </header>
      <main className="page">
        <Outlet />
      </main>
    </>
  );
}
