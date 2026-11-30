import { Fragment } from 'react';

/** Markiert alle Vorkommen des Suchbegriffs orange (q bereits klein geschrieben, siehe normalizeQuery). */
export function Highlight({ text, q }: { text: string | null | undefined; q: string }) {
  if (!text) return null;
  if (!q) return <>{text}</>;
  const lower = text.toLowerCase();
  const parts: { s: string; hit: boolean }[] = [];
  let pos = 0;
  for (let i = lower.indexOf(q); i !== -1; i = lower.indexOf(q, i + q.length)) {
    if (i > pos) parts.push({ s: text.slice(pos, i), hit: false });
    parts.push({ s: text.slice(i, i + q.length), hit: true });
    pos = i + q.length;
  }
  if (pos < text.length) parts.push({ s: text.slice(pos), hit: false });
  return (
    <>
      {parts.map((p, i) =>
        p.hit ? (
          <mark key={i} className="search-mark">
            {p.s}
          </mark>
        ) : (
          <Fragment key={i}>{p.s}</Fragment>
        ),
      )}
    </>
  );
}
