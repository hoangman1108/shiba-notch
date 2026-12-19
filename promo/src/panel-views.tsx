import {interpolate, useCurrentFrame} from 'remotion';
import {AgentRow, Btn, CiIcon, Pill, Ring, SlideIn, typed, UI} from './notch-ui';
import {PixelSprite} from './PixelSprite';
import {SPRITES} from './sprites';
import {MONO} from './theme';

export const SessionsView: React.FC<{at: number; webappFinished?: boolean}> = ({at, webappFinished = false}) => {
  const frame = useCurrentFrame();
  return (
    <div style={{paddingTop: 12}}>
      <SlideIn at={at}>
        <AgentRow
          sprite={SPRITES.otterSleep}
          name="docs"
          branch="install-guide"
          line="Rewrote the install guide and fixed 3 broken links."
          pr={{number: 57, ok: true}}
          status="Idle"
          statusColor={UI.dim}
          time="3m"
        />
      </SlideIn>
      <SlideIn at={at + 4}>
        <AgentRow
          sprite={SPRITES.shibaAsk}
          name="design-system"
          branch="rename-spacing"
          line="Should spacing.lg stay at 24 or move to 20?"
          pr={{number: 88, ok: false, threads: 2}}
          status="Needs input"
          statusColor={UI.yellow}
          time="now"
        />
      </SlideIn>
      <SlideIn at={at + 8}>
        <AgentRow
          sprite={webappFinished ? SPRITES.otterSleep : SPRITES.rabbitRun}
          name="webapp"
          {...(webappFinished ? {} : {tool: 'Edit'})}
          branch="feat/dark-mode"
          line={webappFinished ? 'Dark mode is in. All 214 tests pass.' : 'Editing ThemeToggle.tsx'}
          pr={{number: 482, ok: true}}
          status={webappFinished ? 'Idle' : 'Working'}
          statusColor={webappFinished ? UI.dim : UI.blue}
          time="now"
        />
      </SlideIn>
      <SlideIn at={at + 12}>
        <AgentRow
          sprite={SPRITES.catPlead}
          name="api"
          branch="backfill-invoices"
          line="Backfill the invoices table from the ledger"
          lineColor={UI.blue}
          status="Waiting for approval"
          statusColor={UI.orange}
          time="now"
        />
      </SlideIn>
      <SlideIn at={at + 16}>
        <AgentRow
          sprite={SPRITES.rabbitRun}
          name="mobile"
          codex
          tool="Bash"
          branch="fix/flaky-checkout"
          line={typed('Running pnpm test --filter checkout', frame, at + 18) || ' '}
          pr={{number: 1207, ok: false, threads: 2}}
          status="Working"
          statusColor={UI.blue}
          time="now"
        />
      </SlideIn>
    </div>
  );
};

const Card: React.FC<{children: React.ReactNode}> = ({children}) => (
  <div
    style={{
      margin: '0 28px',
      background: UI.card,
      border: '2px solid #262626',
      borderRadius: 22,
      padding: '18px 24px',
    }}
  >
    {children}
  </div>
);

const OpenRow: React.FC<{icon: React.ReactNode; title: string; meta: string; line: string}> = ({
  icon,
  title,
  meta,
  line,
}) => (
  <Card>
    <div style={{display: 'flex', alignItems: 'center', gap: 20}}>
      <div style={{width: 52, display: 'flex', justifyContent: 'center'}}>{icon}</div>
      <div style={{flex: 1}}>
        <div style={{fontSize: 27, fontWeight: 700}}>
          {title} <span style={{fontWeight: 400, color: UI.dim, marginLeft: 8}}>{meta}</span>
        </div>
        <div style={{fontSize: 25, color: '#ddd', marginTop: 4}}>{line}</div>
      </div>
      <span style={{color: UI.dim, fontSize: 28, marginRight: 18}}>✕</span>
      <Btn label="Open" kind="deny" width={120} />
    </div>
  </Card>
);

const ApprovalCard: React.FC<{at: number}> = ({at}) => {
  const frame = useCurrentFrame();
  const ticks = Math.max(0, frame - at);
  return (
    <Card>
      <div style={{display: 'flex', alignItems: 'center', gap: 20}}>
        <div style={{width: 52, height: 52, borderRadius: 14, background: '#262626', fontFamily: MONO, fontSize: 22, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>›_</div>
        <div style={{flex: 1, fontSize: 27, fontWeight: 700}}>
          api <div style={{fontSize: 22, color: UI.dim, fontFamily: MONO, fontWeight: 400}}>Bash</div>
        </div>
        <Ring value={23 - Math.floor(ticks / 30)} progress={1 - ticks / 30 / 30} />
      </div>
      <div style={{marginTop: 14, background: UI.field, borderRadius: 12, padding: '12px 18px', fontFamily: MONO, fontSize: 25}}>
        <span style={{color: UI.dim}}>$</span> pnpm db:migrate --env staging
      </div>
      <div style={{display: 'flex', justifyContent: 'flex-end', alignItems: 'center', gap: 14, marginTop: 14}}>
        <span style={{fontSize: 24, color: UI.dim, marginRight: 8}}>Deny with note…</span>
        <Btn label="Deny" kind="deny" />
        <Btn label="Allow" kind="allow" />
      </div>
    </Card>
  );
};

export const InboxView: React.FC<{at: number}> = ({at}) => (
  <div style={{display: 'flex', flexDirection: 'column', gap: 14, paddingTop: 22}}>
    <SlideIn at={at} dx={60}>
      <ApprovalCard at={at} />
    </SlideIn>
    <SlideIn at={at + 5} dx={60}>
      <OpenRow
        icon={<PixelSprite sprite={SPRITES.martiniOlive} size={48} />}
        title="Finished"
        meta="webapp · now"
        line="Dark mode is in. All 214 tests pass."
      />
    </SlideIn>
    <SlideIn at={at + 9} dx={60}>
      <OpenRow
        icon={<PixelSprite sprite={SPRITES.martiniOlive} size={48} />}
        title="Finished"
        meta="docs · 3m"
        line="Rewrote the install guide and fixed 3 broken links."
      />
    </SlideIn>
    <SlideIn at={at + 13} dx={60}>
      <OpenRow
        icon={<PixelSprite sprite={SPRITES.chiliPepper} size={48} />}
        title="CI failing"
        meta="acme/mobile#1207 · 22m"
        line="Stop the checkout tests from flaking"
      />
    </SlideIn>
  </div>
);

type PrState = 'ready' | 'waiting' | 'failing';

const PR_COLORS: Record<PrState, string> = {
  ready: UI.greenDot,
  waiting: UI.greenDot,
  failing: UI.red,
};

const PrIcon: React.FC<{state: PrState; size?: number}> = ({state, size = 26}) => {
  const color = PR_COLORS[state];
  if (state === 'ready') {
    return (
      <svg width={size} height={size} viewBox="0 0 24 24" style={{flexShrink: 0}}>
        <circle cx={12} cy={12} r={10} fill="none" stroke={color} strokeWidth={2} />
        <path d="M7.5 12.5l3 3 6-6.5" stroke={color} strokeWidth={2} fill="none" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    );
  }
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" style={{flexShrink: 0}}>
      <circle cx={7} cy={5} r={2.4} fill="none" stroke={color} strokeWidth={2} />
      <circle cx={7} cy={19} r={2.4} fill="none" stroke={color} strokeWidth={2} />
      <circle cx={18} cy={12} r={2.4} fill="none" stroke={color} strokeWidth={2} />
      <path d="M7 7.4v9.2M7 9c0 3 2.5 3 8.6 3" stroke={color} strokeWidth={2} fill="none" strokeLinecap="round" />
    </svg>
  );
};

type Pr = {title: string; number: number; repo: string; state: PrState};

const PrRow: React.FC<{pr: Pr}> = ({pr}) => {
  const frame = useCurrentFrame();
  const pulse = pr.state === 'failing' ? 1 + 0.12 * Math.max(0, Math.sin(frame / 5)) : 1;
  return (
    <div style={{display: 'flex', alignItems: 'center', gap: 22, padding: '10px 0 10px 10px', fontSize: 27}}>
      <span style={{display: 'flex', transform: `scale(${pulse})`}}>
        <PrIcon state={pr.state} />
      </span>
      <span>{pr.title}</span>
      <span style={{color: UI.dim}}>#{pr.number}</span>
      <span style={{marginLeft: 'auto', color: UI.dim}}>{pr.repo}</span>
    </div>
  );
};

const Section: React.FC<{label: string; count: number; failing: number; folded?: boolean}> = ({label, count, failing, folded}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 10, fontSize: 25, fontWeight: 600, color: '#ccc', marginTop: 18}}>
    {label} <span style={{color: UI.dim, fontWeight: 400}}>{count} ·</span>
    <CiIcon ok={false} size={22} />
    <span style={{color: UI.red}}>{failing} failing</span>
    {folded ? <span style={{color: UI.dim, marginLeft: 4}}>›</span> : null}
  </div>
);

const LEGEND: [PrState, string][] = [
  ['ready', 'Ready to merge'],
  ['waiting', 'Waiting to merge'],
  ['failing', 'CI failing or conflict'],
];

const RefreshButton: React.FC<{at: number}> = ({at}) => {
  const frame = useCurrentFrame();
  const spin = interpolate(frame, [at + 30, at + 44], [0, 360], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
  return (
    <span style={{width: 50, height: 50, borderRadius: 999, background: '#1a1a1a', display: 'flex', alignItems: 'center', justifyContent: 'center', marginRight: 16}}>
      <svg width={26} height={26} viewBox="0 0 24 24" style={{transform: `rotate(${spin}deg)`}}>
        <path d="M19 12a7 7 0 1 1-2.05-4.95" stroke="#ccc" strokeWidth={2.2} fill="none" strokeLinecap="round" />
        <path d="M17.5 3.5v4h-4" stroke="#ccc" strokeWidth={2.2} fill="none" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    </span>
  );
};

export const PrsView: React.FC<{at: number}> = ({at}) => (
  <div style={{padding: '22px 40px 0'}}>
    <SlideIn at={at}>
      <div style={{display: 'flex', alignItems: 'center'}}>
        <span style={{fontSize: 30, fontWeight: 700}}>Pull requests</span>
        <span style={{fontSize: 26, color: UI.dim, marginLeft: 12}}>6</span>
        <span style={{marginLeft: 'auto'}} />
        <RefreshButton at={at} />
        <span style={{display: 'flex', alignItems: 'center', background: '#1a1a1a', borderRadius: 999, padding: 4}}>
          <span style={{background: '#2b2b2b', borderRadius: 999, padding: '6px 20px', fontSize: 25, fontWeight: 600}}>
            Mine <span style={{color: UI.dim}}>4</span>
          </span>
          <span style={{padding: '6px 20px', fontSize: 25, fontWeight: 600, color: '#ccc'}}>
            Need my review <span style={{color: UI.orange}}>2</span>
          </span>
        </span>
      </div>
    </SlideIn>
    <SlideIn at={at + 4}>
      <Section label="Open" count={3} failing={1} />
      <PrRow pr={{title: 'Add dark mode to the settings page', number: 482, repo: 'webapp', state: 'ready'}} />
      <PrRow pr={{title: 'Cache the avatar images', number: 479, repo: 'webapp', state: 'waiting'}} />
      <PrRow pr={{title: 'Stop the checkout tests from flaking', number: 1207, repo: 'mobile', state: 'failing'}} />
    </SlideIn>
    <SlideIn at={at + 8}>
      <Section label="Draft" count={1} failing={1} folded />
    </SlideIn>
    <SlideIn at={at + 14}>
      <div style={{display: 'flex', gap: 34, marginTop: 18, paddingTop: 20, borderTop: '2px solid #222', fontSize: 23, color: UI.dim}}>
        {LEGEND.map(([state, label]) => (
          <span key={state} style={{display: 'flex', alignItems: 'center', gap: 10}}>
            <PrIcon state={state} size={22} />
            {label}
          </span>
        ))}
      </div>
    </SlideIn>
  </div>
);
