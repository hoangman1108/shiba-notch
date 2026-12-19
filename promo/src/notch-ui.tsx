import {interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {PixelSprite, type SpriteData} from './PixelSprite';
import {SPRITES} from './sprites';
import {FONT, MONO} from './theme';

export const UI = {
  bg: '#000',
  card: '#161616',
  field: '#1d1d1d',
  chip: '#2a2a2a',
  text: '#f2f2f2',
  dim: '#9a9a9a',
  orange: '#f0a04b',
  yellow: '#f3dc4a',
  blue: '#5aa2ff',
  green: '#3d8a48',
  greenDot: '#4cc35a',
  red: '#e5534b',
};

export const MENU_HEIGHT = 84;
export const NOTCH_WIDTH = 420;

const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

export function typed(text: string, frame: number, start: number, perFrame = 1.5): string {
  return text.slice(0, Math.max(0, Math.floor((frame - start) * perFrame)));
}

export const MenuBar: React.FC<{app?: string}> = ({app = 'Claude'}) => (
  <div
    style={{
      position: 'absolute',
      inset: '0 0 auto 0',
      height: MENU_HEIGHT,
      background: 'rgba(80, 40, 30, 0.22)',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'space-between',
      padding: '0 48px',
      fontFamily: FONT,
      fontSize: 34,
      fontWeight: 600,
      color: 'white',
    }}
  >
    <span>{app}&nbsp;&nbsp;&nbsp;File&nbsp;&nbsp;&nbsp;Edit</span>
    <span>Fri 18 Dec&nbsp;&nbsp;9:41</span>
  </div>
);

export const NotchDrop: React.FC<{
  width: number;
  height: number;
  children?: React.ReactNode;
  style?: React.CSSProperties;
}> = ({width, height, children, style}) => (
  <div
    style={{
      position: 'absolute',
      top: 0,
      left: (1920 - width) / 2,
      width,
      height,
      background: UI.bg,
      borderRadius: `0 0 ${Math.min(44, height / 3)}px ${Math.min(44, height / 3)}px`,
      overflow: 'hidden',
      boxShadow: height > MENU_HEIGHT + 20 ? '0 30px 80px rgba(40,10,60,0.4)' : undefined,
      fontFamily: FONT,
      color: UI.text,
      ...style,
    }}
  >
    {children}
  </div>
);

export const Pill: React.FC<{children: React.ReactNode; mono?: boolean; size?: number}> = ({
  children,
  mono,
  size = 24,
}) => (
  <span
    style={{
      display: 'inline-block',
      background: UI.chip,
      borderRadius: 10,
      padding: '2px 12px',
      fontFamily: mono ? MONO : FONT,
      fontSize: size,
      color: '#d8d8d8',
      fontWeight: mono ? 400 : 600,
    }}
  >
    {children}
  </span>
);

export const Btn: React.FC<{label: string; kind: 'allow' | 'deny'; width?: number; flash?: number}> = ({
  label,
  kind,
  width = 150,
  flash = 0,
}) => (
  <div
    style={{
      position: 'relative',
      width,
      height: 48,
      borderRadius: 12,
      background: kind === 'allow' ? UI.green : UI.chip,
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'center',
      fontSize: 24,
      fontWeight: 700,
      color: 'white',
      transform: `scale(${1 - flash * 0.06})`,
      boxShadow: flash > 0 ? `0 0 0 ${flash * 8}px rgba(127,209,139,${flash * 0.5})` : undefined,
    }}
  >
    {label}
  </div>
);

export const Ring: React.FC<{value: number; progress: number; size?: number}> = ({
  value,
  progress,
  size = 52,
}) => {
  const r = size / 2 - 4;
  const c = 2 * Math.PI * r;
  return (
    <div style={{position: 'relative', width: size, height: size}}>
      <svg width={size} height={size} style={{transform: 'rotate(-90deg)'}}>
        <circle cx={size / 2} cy={size / 2} r={r} stroke="#3a2a18" strokeWidth={4} fill="none" />
        <circle
          cx={size / 2}
          cy={size / 2}
          r={r}
          stroke={UI.orange}
          strokeWidth={4}
          fill="none"
          strokeDasharray={c}
          strokeDashoffset={c * (1 - progress)}
          strokeLinecap="round"
        />
      </svg>
      <div
        style={{
          position: 'absolute',
          inset: 0,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
          fontSize: size * 0.36,
          fontWeight: 700,
        }}
      >
        {value}
      </div>
    </div>
  );
};

export const Spinner: React.FC<{size?: number; color?: string}> = ({size = 24, color = UI.yellow}) => {
  const frame = useCurrentFrame();
  return (
    <svg width={size} height={size} viewBox="-12 -12 24 24">
      {Array.from({length: 8}, (_, i) => (
        <rect
          key={i}
          x={-1.5}
          y={-11}
          width={3}
          height={6}
          rx={1.5}
          fill={color}
          opacity={((i - Math.floor(frame / 2)) % 8 + 8) % 8 / 8 + 0.1}
          transform={`rotate(${i * 45})`}
        />
      ))}
    </svg>
  );
};

export const CiIcon: React.FC<{ok: boolean; size?: number}> = ({ok, size = 24}) => (
  <svg width={size} height={size} viewBox="0 0 24 24" style={{flexShrink: 0}}>
    <circle cx={12} cy={12} r={11} fill={ok ? UI.greenDot : UI.red} />
    {ok ? (
      <path d="M7 12.5l3.2 3.2L17 9" stroke="#000" strokeWidth={2.6} fill="none" strokeLinecap="round" strokeLinejoin="round" />
    ) : (
      <path d="M8.5 8.5l7 7M15.5 8.5l-7 7" stroke="#000" strokeWidth={2.6} strokeLinecap="round" />
    )}
  </svg>
);

export const NotchHeader: React.FC<{text: string; color?: string}> = ({text, color = UI.orange}) => (
  <div style={{display: 'flex', alignItems: 'center', height: 76, padding: '0 40px', gap: 14}}>
    <PixelSprite sprite={SPRITES.matchaCup} size={30} />
    <PixelSprite sprite={SPRITES.dachshundRun} size={64} />
    <span style={{fontSize: 30, fontWeight: 700, color, marginLeft: 6}}>{text}</span>
    <span style={{marginLeft: 'auto', fontSize: 34, color: '#bbb'}}>⚙</span>
  </div>
);

export type Tab = {label: string; count?: number; badge?: number};
const TAB_WIDTHS = [175, 213, 157, 120, 170];

export const PANEL_TABS: Tab[] = [
  {label: 'Inbox', badge: 1},
  {label: 'Sessions', count: 5},
  {label: 'PRs', count: 2},
  {label: 'Chat'},
  {label: 'Shelf'},
];

type TabIconName = 'storage' | 'phone';

const TAB_ICONS: [TabIconName, React.ReactNode][] = [
  ['storage', <path d="M3 13l3-7h12l3 7v5H3zM3 13h18M7 15.5h3" />],
  ['phone', <path d="M7.5 3h9a1 1 0 0 1 1 1v16a1 1 0 0 1-1 1h-9a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM10.5 18h3" />],
];

const TabIcons: React.FC<{active?: TabIconName; dot?: string}> = ({active, dot}) => (
  <div style={{marginLeft: 'auto', display: 'flex', alignItems: 'center', gap: 8}}>
    {TAB_ICONS.map(([name, shape]) => (
      <span
        key={name}
        style={{
          position: 'relative',
          width: 54,
          height: 54,
          borderRadius: 999,
          background: name === active ? '#2b2b2b' : undefined,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'center',
        }}
      >
        <svg width={30} height={30} viewBox="0 0 24 24" stroke="#ccc" strokeWidth={1.8} fill="none" strokeLinejoin="round" strokeLinecap="round">
          {shape}
        </svg>
        {name === 'phone' && dot ? (
          <span style={{position: 'absolute', top: 8, right: 10, width: 12, height: 12, borderRadius: 999, background: dot}} />
        ) : null}
      </span>
    ))}
  </div>
);

/** `icon` selects one of the trailing icon tabs instead of the text tab at `position`. */
export const Tabs: React.FC<{tabs: Tab[]; position?: number; icon?: TabIconName; phoneDot?: string}> = ({
  tabs,
  position = 0,
  icon,
  phoneDot,
}) => {
  const pill = !icon;
  const lefts = TAB_WIDTHS.map((_, i) => TAB_WIDTHS.slice(0, i).reduce((a, b) => a + b, 0));
  const pillLeft = interpolate(position, lefts.map((_, i) => i), lefts, clamp);
  const pillWidth = interpolate(position, TAB_WIDTHS.map((_, i) => i), TAB_WIDTHS, clamp);
  return (
    <div style={{position: 'relative', display: 'flex', height: 58, margin: '0 28px', fontSize: 27, fontWeight: 600}}>
      <div
        style={{
          position: 'absolute',
          left: pillLeft,
          width: pillWidth,
          height: 58,
          borderRadius: 999,
          background: '#2b2b2b',
          opacity: pill ? 1 : 0,
        }}
      />
      {tabs.map((tab, i) => (
        <div
          key={tab.label}
          style={{
            position: 'relative',
            width: TAB_WIDTHS[i],
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            gap: 10,
            color: pill && Math.round(position) === i ? UI.text : '#c8c8c8',
          }}
        >
          {tab.label}
          {tab.badge ? (
            <span
              style={{
                background: UI.orange,
                color: '#000',
                borderRadius: 999,
                width: 32,
                height: 32,
                fontSize: 20,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
              }}
            >
              {tab.badge}
            </span>
          ) : null}
          {tab.count ? <span style={{color: UI.dim}}>{tab.count}</span> : null}
        </div>
      ))}
      <TabIcons active={icon} dot={phoneDot} />
    </div>
  );
};

export const SlideIn: React.FC<{at: number; children: React.ReactNode; dx?: number}> = ({
  at,
  children,
  dx = 0,
}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const t = spring({frame: frame - at, fps, config: {damping: 16}});
  return (
    <div style={{opacity: t, transform: `translate(${(1 - t) * dx}px, ${(1 - t) * 30}px)`}}>{children}</div>
  );
};

export type AgentRowProps = {
  sprite: SpriteData;
  name: string;
  codex?: boolean;
  tool?: string;
  branch: string;
  line: string;
  lineColor?: string;
  pr?: {number: number; ok: boolean; threads?: number};
  status: string;
  statusColor: string;
  time: string;
};

export const AgentRow: React.FC<AgentRowProps> = (row) => (
  <div style={{display: 'flex', gap: 22, padding: '9px 40px', alignItems: 'flex-start'}}>
    <div style={{width: 60, paddingTop: 18}}>
      <PixelSprite sprite={row.sprite} size={56} />
    </div>
    <div style={{flex: 1, display: 'flex', flexDirection: 'column', gap: 3}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 12, fontSize: 29, fontWeight: 700}}>
        {row.name}
        {row.codex ? <span style={{fontSize: 23, fontWeight: 500, color: UI.dim}}>Codex</span> : null}
        {row.tool ? <Pill size={22}>{row.tool}</Pill> : null}
      </div>
      <div>
        <Pill mono size={22}>
          {row.branch}
        </Pill>
      </div>
      <div style={{fontSize: 25, color: row.lineColor ?? '#e6e6e6', whiteSpace: 'nowrap'}}>{row.line}</div>
    </div>
    <div style={{display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 8, fontSize: 25}}>
      <div style={{display: 'flex', gap: 18, alignItems: 'center'}}>
        {row.pr ? (
          <span style={{display: 'flex', alignItems: 'center', gap: 8}}>
            <CiIcon ok={row.pr.ok} />
            #{row.pr.number}
            {row.pr.threads ? <span style={{color: UI.orange}}>{row.pr.threads} threads</span> : null}
          </span>
        ) : null}
        <span style={{color: row.statusColor, fontWeight: 600}}>{row.status}</span>
      </div>
      <span style={{color: UI.dim}}>{row.time}</span>
    </div>
  </div>
);
