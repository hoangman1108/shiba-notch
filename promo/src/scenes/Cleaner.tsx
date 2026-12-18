import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {Btn, MenuBar, MENU_HEIGHT, NotchDrop, NotchHeader, NOTCH_WIDTH, PANEL_TABS, Spinner, Tabs, UI} from '../notch-ui';
import {MONO, WALLPAPER} from '../theme';
import {Cursor, Headline, Ripple, Sparkles, Words} from '../ui';

export const ASK_AT = 84;
export const CLEAN_AT = 118;
const SCAN_END = 56;
const DONE_AT = CLEAN_AT + 22;
const GRID_HEIGHT = 360;

const PANEL = {width: 1200, height: 1060, scale: 0.8};
const TONE = {safe: '#1b5e3d', review: '#7a4f10', work: '#8e2b2b'};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

type Tile = {title: string; gb: number; badge: string; caption: string; tone: keyof typeof TONE};

const SAFE: Tile[] = [
  {title: 'Xcode DerivedData', gb: 14.2, badge: 'Safe', caption: 'Rebuilt on the next Xcode build', tone: 'safe'},
  {title: 'Unavailable simulators', gb: 8.4, badge: 'Safe', caption: 'Only devices whose runtime is gone', tone: 'safe'},
  {title: 'pnpm store', gb: 6.1, badge: 'Safe', caption: 'Prunes packages no project uses', tone: 'safe'},
  {title: 'Homebrew cache', gb: 2.3, badge: 'Safe', caption: 'Old downloads and versions', tone: 'safe'},
  {title: 'feat/dark-mode', gb: 1.6, badge: 'Safe', caption: '#482 merged · 2d', tone: 'safe'},
  {title: 'bun cache', gb: 1.1, badge: 'Safe', caption: 'Refilled on the next bun install', tone: 'safe'},
];

const KEPT: Tile[] = [
  {title: 'backfill-invoices', gb: 2.7, badge: 'Has work', caption: 'Uncommitted changes', tone: 'work'},
  {title: 'retry-backoff', gb: 1.2, badge: 'PR open', caption: '#311 open · 2h', tone: 'review'},
];

const TOTAL = SAFE.reduce((sum, tile) => sum + tile.gb, 0);

function gbText(gb: number): string {
  return gb < 0.05 ? 'Zero KB' : `${gb.toFixed(1)} GB`;
}

function toScreen(x: number, y: number) {
  return {x: 960 + (x - PANEL.width / 2) * PANEL.scale, y: y * PANEL.scale};
}

const CLEAN_ALL_BUTTON = toScreen(1060, 376);
const CONFIRM_BUTTON = toScreen(870, 666);

function scanned(frame: number, i: number): number {
  return interpolate(frame, [12 + i * 6, 24 + i * 6], [0, 1], {...clamp, easing: Easing.out(Easing.cubic)});
}

function collapsed(frame: number): number {
  return interpolate(frame, [DONE_AT, DONE_AT + 10], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
}

function cleared(frame: number, i: number): number {
  return interpolate(frame, [CLEAN_AT + 4 + i * 3, CLEAN_AT + 12 + i * 3], [0, 1], {...clamp, easing: Easing.in(Easing.cubic)});
}

const HeatTile: React.FC<{tile: Tile; size: string; style?: React.CSSProperties}> = ({tile, size, style}) => (
  <div
    style={{
      width: 368,
      height: 170,
      borderRadius: 24,
      background: TONE[tile.tone],
      padding: '22px 24px',
      boxSizing: 'border-box',
      display: 'flex',
      flexDirection: 'column',
      justifyContent: 'space-between',
      ...style,
    }}
  >
    <div style={{fontFamily: MONO, fontSize: 25, fontWeight: 700, whiteSpace: 'nowrap'}}>{tile.title}</div>
    <div style={{display: 'flex', alignItems: 'center'}}>
      <span style={{fontFamily: MONO, fontSize: 42, fontWeight: 700, fontVariantNumeric: 'tabular-nums'}}>{size}</span>
      <span style={{marginLeft: 'auto', fontSize: 20, fontWeight: 700, background: 'rgba(0,0,0,0.25)', borderRadius: 999, padding: '4px 14px'}}>
        {tile.badge}
      </span>
    </div>
    <div style={{fontSize: 21, color: 'rgba(255,255,255,0.8)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis'}}>
      {tile.caption}
    </div>
  </div>
);

const Legend: React.FC = () => (
  <div style={{display: 'flex', alignItems: 'center', gap: 22, fontSize: 22, color: UI.dim}}>
    {[
      ['Safe', TONE.safe],
      ['Review', TONE.review],
      ['Has work', TONE.work],
      ['In progress', '#8a8a8a'],
    ].map(([label, color]) => (
      <span key={label} style={{display: 'flex', alignItems: 'center', gap: 8}}>
        <span style={{width: 14, height: 14, borderRadius: 7, background: color}} />
        {label}
      </span>
    ))}
  </div>
);

const DriveIcon: React.FC = () => (
  <div style={{position: 'absolute', right: 40, top: 80, width: 58, height: 58, borderRadius: 29, background: '#2b2b2b', display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
    <svg width={30} height={22} viewBox="0 0 30 22">
      <path d="M5 2h20l4 10v8H1v-8z" fill="none" stroke="#eee" strokeWidth={2.4} strokeLinejoin="round" />
      <path d="M1 12h28M8 16h2M13 16h2M18 16h2" stroke="#eee" strokeWidth={2.4} strokeLinecap="round" />
    </svg>
  </div>
);

const ConfirmSheet: React.FC<{frame: number; pressed: number}> = ({frame, pressed}) => {
  const {fps} = useVideoConfig();
  const show = spring({frame: frame - ASK_AT - 2, fps, config: {damping: 16}});
  const hide = interpolate(frame, [CLEAN_AT + 2, CLEAN_AT + 8], [0, 1], clamp);
  if (frame < ASK_AT || hide >= 1) return null;
  return (
    <div style={{position: 'absolute', inset: 0, background: `rgba(0,0,0,${0.55 * show * (1 - hide)})`}}>
      <div
        style={{
          position: 'absolute',
          left: 220,
          top: 300,
          width: 760,
          height: 420,
          boxSizing: 'border-box',
          borderRadius: 28,
          background: '#1c1c1e',
          border: '1px solid #333',
          padding: '30px 32px',
          opacity: show * (1 - hide),
          transform: `scale(${0.92 + 0.08 * show})`,
        }}
      >
        <div style={{fontSize: 34, fontWeight: 700}}>Clean 6 safe items?</div>
        <div style={{fontFamily: MONO, fontSize: 19, color: '#bbb', lineHeight: 1.55, marginTop: 14}}>
          {SAFE.map((tile) => (
            <div key={tile.title}>
              {tile.title} ({gbText(tile.gb)})
            </div>
          ))}
        </div>
        <div style={{fontSize: 19, color: UI.dim, marginTop: 10}}>Each item is checked again first, and one that changed is skipped.</div>
        <div style={{position: 'absolute', right: 32, bottom: 28, display: 'flex', gap: 14}}>
          <Btn label="Cancel" kind="deny" width={150} />
          <div
            style={{
              width: 170,
              height: 48,
              borderRadius: 12,
              background: '#b3332b',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              fontSize: 24,
              fontWeight: 700,
              transform: `scale(${1 - pressed * 0.06})`,
            }}
          >
            Clean all
          </div>
        </div>
      </div>
    </div>
  );
};

const CleanerView: React.FC<{frame: number}> = ({frame}) => {
  const shown = SAFE.reduce((sum, tile, i) => sum + tile.gb * scanned(frame, i) * (1 - cleared(frame, i)), 0);
  const scanning = frame < SCAN_END;
  const done = frame >= DONE_AT;
  const remaining = SAFE.filter((_, i) => cleared(frame, i) < 1).length;
  const askPress = frame >= ASK_AT - 2 && frame < ASK_AT + 4 ? 1 : 0;
  return (
    <div style={{position: 'absolute', top: 150, left: 28, right: 28}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 26, height: 60, padding: '0 8px'}}>
        <span style={{fontSize: 32, fontWeight: 700}}>Storage</span>
        <Legend />
        <span style={{marginLeft: 'auto', opacity: scanning ? 1 : 0}}>
          <Spinner size={26} color="#aaa" />
        </span>
        <span style={{background: '#2b2b2b', borderRadius: 12, padding: '10px 26px', fontSize: 24, fontWeight: 700}}>Rescan</span>
      </div>
      <div
        style={{
          position: 'relative',
          marginTop: 16,
          height: 104,
          borderRadius: 24,
          border: '1px solid #333',
          background: '#111',
          padding: '18px 26px',
          boxSizing: 'border-box',
        }}
      >
        <div style={{fontFamily: MONO, fontSize: 34, fontWeight: 700, color: done ? '#7fd18b' : UI.text, fontVariantNumeric: 'tabular-nums'}}>
          {done ? `✓ ${gbText(TOTAL)} reclaimed` : `${gbText(shown)} safe to reclaim`}
        </div>
        <div style={{fontSize: 21, color: '#888', marginTop: 4}}>
          {scanning ? 'Scanning worktrees and caches' : done ? '6 items cleaned' : 'Select a tile to act on it'}
        </div>
        {done ? <Sparkles x={560} y={10} spread={260} from={DONE_AT} /> : null}
      </div>
      <div style={{display: 'flex', alignItems: 'center', gap: 14, height: 70, marginTop: 20, padding: '0 8px'}}>
        <span style={{fontSize: 32, fontWeight: 700}}>Safe to delete</span>
        <span style={{fontSize: 24, color: UI.dim, fontVariantNumeric: 'tabular-nums'}}>
          {remaining} items · {gbText(shown)}
        </span>
        <span
          style={{
            marginLeft: 'auto',
            background: '#b3332b',
            borderRadius: 12,
            padding: '10px 26px',
            fontSize: 24,
            fontWeight: 700,
            opacity: scanning || done ? 0.45 : 1,
            transform: `scale(${1 - askPress * 0.06})`,
          }}
        >
          Clean all…
        </span>
      </div>
      <div style={{display: 'flex', flexWrap: 'wrap', gap: 20, marginTop: 14, height: GRID_HEIGHT * (1 - collapsed(frame)), overflow: 'hidden'}}>
        {SAFE.map((tile, i) => {
          const gone = cleared(frame, i);
          const size = scanned(frame, i) === 0 ? '…' : gbText(tile.gb * scanned(frame, i));
          return (
            <HeatTile key={tile.title} tile={tile} size={size} style={{opacity: 1 - gone, transform: `scale(${1 - 0.4 * gone})`}} />
          );
        })}
      </div>
      <div style={{display: 'flex', alignItems: 'center', gap: 14, height: 60, marginTop: 24, padding: '0 8px'}}>
        <span style={{fontSize: 32, fontWeight: 700}}>api</span>
        <span style={{fontSize: 24, color: UI.dim}}>2 worktrees · 3.9 GB</span>
      </div>
      <div style={{display: 'flex', gap: 20, marginTop: 10}}>
        {KEPT.map((tile, i) => (
          <HeatTile key={tile.title} tile={tile} size={scanned(frame, i + 2) === 0 ? '…' : gbText(tile.gb * scanned(frame, i + 2))} />
        ))}
      </div>
    </div>
  );
};

export const Cleaner: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const open = spring({frame, fps, config: {damping: 15}});

  const toAsk = interpolate(frame, [60, ASK_AT - 4], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const toConfirm = interpolate(frame, [ASK_AT + 14, CLEAN_AT - 4], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const cursor = {
    x: interpolate(toAsk, [0, 1], [1500, CLEAN_ALL_BUTTON.x]) + (CONFIRM_BUTTON.x - CLEAN_ALL_BUTTON.x) * toConfirm,
    y: interpolate(toAsk, [0, 1], [1000, CLEAN_ALL_BUTTON.y]) + (CONFIRM_BUTTON.y - CLEAN_ALL_BUTTON.y) * toConfirm,
  };
  const pressing = (at: number) => frame >= at - 2 && frame < at + 4;
  const confirmPress = pressing(CLEAN_AT) ? 1 : 0;
  const afterClean = frame >= CLEAN_AT;
  const panelHeight = PANEL.height - GRID_HEIGHT * collapsed(frame);

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
      <div style={{position: 'absolute', inset: 0, transform: `scale(${PANEL.scale})`, transformOrigin: '50% 0'}}>
        <NotchDrop
          width={interpolate(open, [0, 1], [NOTCH_WIDTH, PANEL.width])}
          height={interpolate(open, [0, 1], [MENU_HEIGHT, panelHeight])}
        >
          <div style={{position: 'absolute', top: 0, left: 0, width: PANEL.width, height: PANEL.height, opacity: open}}>
            <NotchHeader text="1 working" color={UI.text} />
            <Tabs tabs={PANEL_TABS} position={0} pill={false} />
            <DriveIcon />
            <CleanerView frame={frame} />
            <ConfirmSheet frame={frame} pressed={confirmPress} />
          </div>
        </NotchDrop>
      </div>
      {frame >= ASK_AT && frame < ASK_AT + 20 ? <Ripple x={CLEAN_ALL_BUTTON.x} y={CLEAN_ALL_BUTTON.y} at={ASK_AT} /> : null}
      {afterClean && frame < CLEAN_AT + 20 ? <Ripple x={CONFIRM_BUTTON.x} y={CONFIRM_BUTTON.y} at={CLEAN_AT} /> : null}
      {frame >= 58 && frame < DONE_AT + 4 ? (
        <Cursor x={cursor.x} y={cursor.y} pressed={pressing(ASK_AT) || pressing(CLEAN_AT)} />
      ) : null}
      <AbsoluteFill style={{top: panelHeight * PANEL.scale + 50, alignItems: 'center'}}>
        <Headline size={58} style={{textAlign: 'center', whiteSpace: 'nowrap', textShadow: '0 2px 30px rgba(0,0,0,0.25)'}}>
          {afterClean ? (
            <Words key="after" text="Each item is checked again before it goes." delay={CLEAN_AT + 4} stagger={2} />
          ) : (
            <Words key="before" text="Find the gigabytes that are safe to delete." delay={6} stagger={2} />
          )}
        </Headline>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
