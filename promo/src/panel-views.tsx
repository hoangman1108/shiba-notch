import {useCurrentFrame} from 'remotion';
import {AgentRow, Btn, CiIcon, Pill, Ring, SlideIn, typed, UI} from './notch-ui';
import {PixelSprite} from './PixelSprite';
import {SPRITES} from './sprites';
import {MONO} from './theme';

export const SessionsView: React.FC<{at: number}> = ({at}) => {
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
      <SlideIn at={at + 12}>
        <AgentRow
          sprite={SPRITES.rabbitRun}
          name="mobile"
          tool="Bash"
          branch="fix/flaky-checkout"
          line={typed('Running pnpm test --filter checkout', frame, at + 14) || ' '}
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
        icon={<span style={{color: UI.red, fontSize: 34, fontWeight: 700}}>✕</span>}
        title="CI failing"
        meta="acme/mobile#1207 · 22m"
        line="Stop the checkout tests from flaking"
      />
    </SlideIn>
  </div>
);

type Pr = {title: string; number: number; repo: string; ok: boolean};

const PrRow: React.FC<{pr: Pr}> = ({pr}) => {
  const frame = useCurrentFrame();
  const pulse = pr.ok ? 1 : 1 + 0.12 * Math.max(0, Math.sin(frame / 5));
  return (
    <div style={{display: 'flex', alignItems: 'center', gap: 22, padding: '12px 0 12px 10px', fontSize: 27}}>
      <span style={{display: 'flex', transform: `scale(${pulse})`}}>
        <CiIcon ok={pr.ok} size={26} />
      </span>
      <span>{pr.title}</span>
      <span style={{color: UI.dim}}>#{pr.number}</span>
      <span style={{marginLeft: 'auto', color: UI.dim}}>{pr.repo}</span>
    </div>
  );
};

const Section: React.FC<{label: string; count: number; failing: number}> = ({label, count, failing}) => (
  <div style={{display: 'flex', alignItems: 'center', gap: 10, fontSize: 25, fontWeight: 600, color: '#ccc', marginTop: 20}}>
    {label} <span style={{color: UI.dim, fontWeight: 400}}>{count} ·</span>
    <CiIcon ok={false} size={22} />
    <span style={{color: UI.red}}>{failing} failing</span>
  </div>
);

export const PrsView: React.FC<{at: number}> = ({at}) => (
  <div style={{padding: '22px 40px 0'}}>
    <SlideIn at={at}>
      <div style={{display: 'flex', alignItems: 'center'}}>
        <span style={{fontSize: 30, fontWeight: 700}}>Pull requests</span>
        <span style={{fontSize: 26, color: UI.dim, marginLeft: 12}}>5</span>
        <span style={{marginLeft: 'auto', display: 'flex', alignItems: 'center', background: '#1a1a1a', borderRadius: 999, padding: 4}}>
          <span style={{background: '#2b2b2b', borderRadius: 999, padding: '6px 20px', fontSize: 25, fontWeight: 600}}>
            Mine <span style={{color: UI.dim}}>3</span>
          </span>
          <span style={{padding: '6px 20px', fontSize: 25, fontWeight: 600, color: '#ccc'}}>
            Need my review <span style={{color: UI.orange}}>2</span>
          </span>
        </span>
      </div>
    </SlideIn>
    <SlideIn at={at + 4}>
      <Section label="Open" count={2} failing={1} />
      <PrRow pr={{title: 'Add dark mode to the settings page', number: 482, repo: 'webapp', ok: true}} />
      <PrRow pr={{title: 'Stop the checkout tests from flaking', number: 1207, repo: 'mobile', ok: false}} />
    </SlideIn>
    <SlideIn at={at + 8}>
      <Section label="Draft" count={1} failing={1} />
      <PrRow pr={{title: 'Rename spacing tokens', number: 88, repo: 'design-system', ok: false}} />
    </SlideIn>
  </div>
);
