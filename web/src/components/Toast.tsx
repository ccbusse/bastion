import { Info } from 'lucide-react';
import { useEffect, useState } from 'react';

interface ToastMessage {
  id: number;
  text: string;
}

let nextId = 1;
const listeners = new Set<(t: ToastMessage) => void>();

/** Kurzer Hinweis unten in der Mitte, verschwindet nach einigen Sekunden von selbst. */
export function toast(text: string) {
  const msg = { id: nextId++, text };
  listeners.forEach((l) => l(msg));
}

/** Einmal im Layout einbinden; zeigt die Hinweise aus toast(). */
export function Toaster() {
  const [items, setItems] = useState<ToastMessage[]>([]);
  useEffect(() => {
    const add = (m: ToastMessage) => {
      setItems((s) => [...s, m]);
      window.setTimeout(() => setItems((s) => s.filter((x) => x.id !== m.id)), 4500);
    };
    listeners.add(add);
    return () => {
      listeners.delete(add);
    };
  }, []);
  if (!items.length) return null;
  return (
    <div className="pointer-events-none fixed inset-x-0 bottom-6 z-[100] flex flex-col items-center gap-2 px-4" role="status" aria-live="polite">
      {items.map((m) => (
        <div key={m.id} className="theme-fixed flex max-w-md items-center gap-2.5 rounded-lg bg-brand-900 px-4 py-2.5 text-sm text-white shadow-lg ring-1 ring-black/10">
          <Info className="h-4 w-4 shrink-0 text-gold-400" />
          <span>{m.text}</span>
        </div>
      ))}
    </div>
  );
}
