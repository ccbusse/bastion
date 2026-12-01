import { ExternalLink, Lock, MousePointerClick, Puzzle, ShieldCheck, Timer } from 'lucide-react';
import { useTranslation } from 'react-i18next';
import chromeLogo from '../../assets/chrome.svg';
import firefoxLogo from '../../assets/firefox.svg';
import { Alert, Card, CopyButton, PageHeader } from '../../components/ui';

/** Eintrag im Chrome Web Store (nicht gelistet, nur über diesen Link auffindbar). Gilt auch für Edge, Brave und Opera. */
const CHROME_WEB_STORE_URL = 'https://chromewebstore.google.com/detail/bastion/fkdcleihlodonenjchpdcjmgfnpadono';

/** Eintrag auf addons.mozilla.org; ohne Sprachkürzel zeigt Mozilla die Seite in der Sprache des Browsers. */
const FIREFOX_ADDONS_URL = 'https://addons.mozilla.org/firefox/addon/bastion-vault/';

/** Großer Store-Button mit Browser-Logo. Weißes Logo-Feld und heller Untertitel bewusst mit festen Farben, die der Nachtmodus nicht umfärbt. */
function StoreButton({ href, logo, title, text }: { href: string; logo: string; title: string; text: string }) {
  return (
    <a
      href={href}
      target="_blank"
      rel="noopener noreferrer"
      className="group flex min-h-[72px] items-center gap-4 rounded-lg bg-brand-900 py-3 pl-3 pr-4 text-white transition-colors hover:bg-brand-800 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-gold-500 focus-visible:ring-offset-2"
    >
      <span className="flex h-12 w-12 shrink-0 items-center justify-center rounded-lg bg-[#fff]">
        <img src={logo} alt="" className="h-9 w-9" />
      </span>
      <span className="min-w-0 flex-1">
        <span className="block text-[17px] font-semibold leading-tight">{title}</span>
        <span className="mt-0.5 block text-xs text-white/80">{text}</span>
      </span>
      <ExternalLink className="h-4 w-4 shrink-0 opacity-60 transition-opacity group-hover:opacity-100" />
    </a>
  );
}

function Step({ n, children }: { n: number; children: React.ReactNode }) {
  return (
    <li className="flex gap-3">
      <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-brand-900 text-xs font-bold text-white">{n}</span>
      <span className="pt-0.5 text-sm text-slate-700">{children}</span>
    </li>
  );
}

/** Installation der Browser-Erweiterung über den Chrome Web Store bzw. Firefox Add-ons. */
export function ExtensionPage() {
  const { t } = useTranslation();
  const vaultUrl = window.location.origin;

  return (
    <div className="mx-auto max-w-4xl space-y-6 p-6">
      <PageHeader title={t('extension.title')} description={t('extension.description')} help="extension" />

      <div className="grid gap-3 sm:grid-cols-3">
        {[
          [MousePointerClick, 'fill'],
          [Lock, 'readOnly'],
          [Timer, 'lock'],
        ].map(([Icon, k]) => {
          const I = Icon as typeof Lock;
          return (
            <div key={k as string} className="rounded-lg border border-slate-200 bg-white p-4">
              <I className="h-5 w-5 text-gold-500" />
              <p className="mt-2 text-sm font-semibold text-slate-900">{t(`extension.features.${k}.title`)}</p>
              <p className="mt-1 text-xs leading-relaxed text-slate-500">{t(`extension.features.${k}.text`)}</p>
            </div>
          );
        })}
      </div>

      <Card
        title={
          <span className="flex items-center gap-2">
            <Puzzle className="h-4 w-4 text-brand-500" /> {t('extension.install')}
          </span>
        }
      >
        <div className="space-y-5">
          <div className="grid gap-3 sm:grid-cols-2">
            <StoreButton href={CHROME_WEB_STORE_URL} logo={chromeLogo} title={t('extension.chrome.title')} text={t('extension.chrome.text')} />
            <StoreButton href={FIREFOX_ADDONS_URL} logo={firefoxLogo} title={t('extension.firefox.title')} text={t('extension.firefox.text')} />
          </div>
          <ol className="space-y-3">
            <Step n={1}>{t('extension.steps.install')}</Step>
            <Step n={2}>{t('extension.steps.pin')}</Step>
            <Step n={3}>
              <span className="block">{t('extension.steps.connect')}</span>
              <span className="mt-2 flex items-center gap-2 rounded-md border border-slate-200 bg-white px-3 py-2">
                <code className="min-w-0 flex-1 truncate font-mono text-sm text-slate-900">{vaultUrl}</code>
                <CopyButton value={vaultUrl} />
              </span>
            </Step>
          </ol>
          <Alert kind="info">{t('extension.storeHint')}</Alert>
        </div>
      </Card>

      <div className="flex gap-3 rounded-lg border border-emerald-200 bg-emerald-50 p-4 text-sm text-emerald-800">
        <ShieldCheck className="mt-0.5 h-5 w-5 shrink-0" />
        <p>{t('extension.security')}</p>
      </div>
    </div>
  );
}
