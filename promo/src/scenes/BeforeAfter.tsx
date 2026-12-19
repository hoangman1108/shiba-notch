import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {Btn, MenuBar, MENU_HEIGHT, NotchDrop, NotchHeader, NOTCH_WIDTH, UI} from '../notch-ui';
import {PixelSprite} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {FONT, MONO, WALLPAPER} from '../theme';
import {Captions, Cursor, Ripple, type CaptionEntry} from '../ui';

export const DRAG = {grab: 42, drop: 108};
export const SIDE_AT = 124;

const PANEL = {width: 960, height: 930};
const PANEL_LEFT = (1920 - PANEL.width) / 2;
const PAGE = {width: 880, height: 550};
const STAGE_TOP = 334;
const STAGE_LEFT = PANEL_LEFT + 40;
const HANDLE_Y = STAGE_TOP + PAGE.height / 2;
const MODES = ['Split', 'Side by side', 'Blink', 'Changes'];
const MODE_WIDTH = PAGE.width / MODES.length;
const SIDE = {x: STAGE_LEFT + MODE_WIDTH * 1.5, y: 272};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;
const ease = {...clamp, easing: Easing.inOut(Easing.cubic)};

const CAPTIONS: CaptionEntry[] = [
  {from: 4, title: 'See what it changed.', detail: 'Your localhost page, shot before and after the turn.'},
];

const SettingsPage: React.FC<{dark: boolean}> = ({dark}) => {
  const ink = dark ? '#f4f1ec' : '#26221f';
  const card = dark ? '#24222b' : '#ffffff';
  return (
    <div style={{width: PAGE.width, height: PAGE.height, boxSizing: 'border-box', padding: '62px 56px', background: dark ? '#131217' : '#f3ede4', color: ink, fontFamily: FONT}}>
      <div style={{display: 'flex', alignItems: 'center', gap: 22, marginBottom: 28}}>
        <span style={{width: 62, height: 62, borderRadius: 999, background: 'linear-gradient(135deg, #f2a44e, #a879c9)'}} />
        <span style={{fontSize: 46, fontWeight: 700}}>Settings</span>
      </div>
      {['Email me about replies', 'Weekly summary', 'Dark mode'].map((label) => {
        const on = label !== 'Dark mode' || dark;
        return (
          <div key={label} style={{display: 'flex', alignItems: 'center', justifyContent: 'space-between', height: 92, marginBottom: 14, padding: '0 28px', borderRadius: 20, background: card, fontSize: 29, fontWeight: 500}}>
            {label}
            <span style={{width: 72, height: 42, boxSizing: 'border-box', padding: 5, borderRadius: 999, background: on ? '#f2a44e' : '#cfc7bb', display: 'flex', justifyContent: on ? 'flex-end' : 'flex-start'}}>
              <span style={{width: 32, height: 32, borderRadius: 999, background: '#fff'}} />
            </span>
          </div>
        );
      })}
    </div>
  );
};

const StageLabel: React.FC<{text: string; right?: boolean; bottom?: boolean}> = ({text, right, bottom}) => (
  <span style={{position: 'absolute', [bottom ? 'bottom' : 'top']: 14, [right ? 'right' : 'left']: 14, padding: '4px 14px', borderRadius: 999, background: 'rgba(0,0,0,0.62)', color: '#fff', fontSize: 22, fontWeight: 700}}>{text}</span>
);

const Split: React.FC<{fraction: number}> = ({fraction}) => (
  <div style={{position: 'relative', ...PAGE, borderRadius: 18, overflow: 'hidden'}}>
    <SettingsPage dark />
    <div style={{position: 'absolute', inset: 0, clipPath: `inset(0 ${(1 - fraction) * 100}% 0 0)`}}>
      <SettingsPage dark={false} />
    </div>
    <div style={{position: 'absolute', top: 0, bottom: 0, left: fraction * PAGE.width - 2, width: 4, background: '#fff'}} />
    <div style={{position: 'absolute', top: PAGE.height / 2 - 23, left: fraction * PAGE.width - 23, width: 46, height: 46, borderRadius: 999, background: '#fff', color: '#000', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 28, fontWeight: 700, boxShadow: '0 3px 12px rgba(0,0,0,0.4)'}}>↔</div>
    <StageLabel text="Before" />
    <StageLabel text="After" right />
  </div>
);

const SideBySide: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const scale = (PAGE.width - 20) / 2 / PAGE.width;
  return (
    <div style={{display: 'flex', gap: 20}}>
      {[false, true].map((dark, i) => {
        const pop = spring({frame: frame - SIDE_AT - i * 4, fps, config: {damping: 14}});
        return (
          <div key={String(dark)} style={{position: 'relative', width: PAGE.width * scale, height: PAGE.height * scale, borderRadius: 14, overflow: 'hidden', opacity: pop, transform: `scale(${0.9 + pop * 0.1})`}}>
            <div style={{transform: `scale(${scale})`, transformOrigin: '0 0'}}>
              <SettingsPage dark={dark} />
            </div>
            <StageLabel text={dark ? 'After' : 'Before'} bottom />
          </div>
        );
      })}
    </div>
  );
};

const SessionHeader: React.FC = () => (
  <div style={{display: 'flex', alignItems: 'center', gap: 20, height: 84}}>
    <PixelSprite sprite={SPRITES.otterSleep} size={60} />
    <div style={{flex: 1}}>
      <div style={{fontSize: 29, fontWeight: 700}}>webapp</div>
      <div style={{fontSize: 23, color: UI.dim}}>Claude Code · Idle · now</div>
    </div>
    <Btn label="Open session" kind="deny" width={200} />
  </div>
);

const Modes: React.FC<{active: string}> = ({active}) => (
  <div style={{display: 'flex', height: 56, borderRadius: 14, background: UI.field}}>
    {MODES.map((mode) => (
      <span key={mode} style={{width: MODE_WIDTH, borderRadius: 12, background: mode === active ? '#383838' : undefined, display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 25, fontWeight: 600}}>{mode}</span>
    ))}
  </div>
);

export const BeforeAfter: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const open = spring({frame: frame - 2, fps, config: {damping: 16}});
  const side = frame >= SIDE_AT;
  const shrink = spring({frame: frame - SIDE_AT, fps, config: {damping: 18}});
  const height = PANEL.height - shrink * (PAGE.height / 2 + 10);
  const fraction = interpolate(frame, [DRAG.grab + 2, 60, 86, DRAG.drop], [0.5, 0.1, 0.93, 0.34], ease);
  const arrive = interpolate(frame, [14, DRAG.grab - 3], [0, 1], ease);
  const leave = interpolate(frame, [DRAG.drop + 2, SIDE_AT - 2], [0, 1], ease);
  const handleX = STAGE_LEFT + fraction * PAGE.width;
  const x = interpolate(leave, [0, 1], [interpolate(arrive, [0, 1], [1620, handleX]), SIDE.x]);
  const y = interpolate(leave, [0, 1], [interpolate(arrive, [0, 1], [1000, HANDLE_Y]), SIDE.y]);
  const pressed = (frame >= DRAG.grab && frame < DRAG.drop) || (frame >= SIDE_AT && frame < SIDE_AT + 6);

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
      <Captions entries={CAPTIONS} box={{top: 380, left: 60, width: 400}} size={58} />
      <NotchDrop width={interpolate(open, [0, 1], [NOTCH_WIDTH, PANEL.width])} height={interpolate(open, [0, 1], [MENU_HEIGHT, height])}>
        <div style={{position: 'absolute', top: 0, left: '50%', marginLeft: -PANEL.width / 2, width: PANEL.width, opacity: interpolate(open, [0.3, 0.9], [0, 1], clamp)}}>
          <NotchHeader text="All quiet" color={UI.dim} />
          <div style={{position: 'absolute', top: 72, left: 40, right: 40}}>
            <SessionHeader />
            <div style={{display: 'flex', justifyContent: 'space-between', margin: '28px 0 16px', height: 44, alignItems: 'center', fontSize: 23, fontWeight: 700, color: UI.dim}}>
              <span style={{letterSpacing: 1.5}}>BEFORE / AFTER</span>
              <span style={{fontFamily: MONO, fontWeight: 400}}>localhost:3000 /settings · now</span>
            </div>
            <Modes active={side ? 'Side by side' : 'Split'} />
          </div>
          <div style={{position: 'absolute', top: STAGE_TOP, left: 40}}>{side ? <SideBySide /> : <Split fraction={fraction} />}</div>
        </div>
      </NotchDrop>
      <Ripple x={SIDE.x} y={SIDE.y} at={SIDE_AT} />
      {frame > 10 ? <Cursor x={x - 4} y={y - 4} pressed={pressed} /> : null}
    </AbsoluteFill>
  );
};
