// Stands in for a screen that a later slice builds.
export function Placeholder({ title }: { title: string }) {
  return (
    <>
      <h1>{title}</h1>
      <p>This screen is not built yet.</p>
    </>
  );
}
