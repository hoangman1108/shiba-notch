import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {DRAFT, NotesWindow, TerminalWindow} from '../app-windows';
import {Btn, MenuBar, MENU_HEIGHT, NotchDrop, NOTCH_WIDTH, typed, UI} from '../notch-ui';
import {PixelSprite} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {WALLPAPER} from '../theme';
import {Captions, Cursor, Ripple, Sparkles, type CaptionEntry} from '../ui';

const BANNER = {width: 1150, height: 250};
export const OPEN_AT = 88;
const OPEN = {x: (1920 + BANNER.width) / 2 - 40 - 65, y: MENU_HEIGHT + (BANNER.height - MENU_HEIGHT) / 2};
const CAPTIONS: CaptionEntry[] = [
  {from: 4, title: 'Know when a turn is done.', detail: 'What it changed and how long it took.'},
  {from: OPEN_AT + 8, title: 'Open jumps right to it.', detail: 'The Claude app, a tmux pane or a terminal.'},
];
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

export const Finished: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const close = spring({frame: frame - OPEN_AT - 8, fps, config: {damping: 16}});
  const open = spring({frame: frame - 4, fps, config: {damping: 14}}) * (1 - close);
  const raise = spring({frame: frame - OPEN_AT - 4, fps, config: {damping: 15}});
  const move = interpolate(frame, [56, OPEN_AT - 4], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const flash = interpolate(frame, [OPEN_AT, OPEN_AT + 3, OPEN_AT + 12], [0, 1, 0], clamp);
  const pop = spring({frame: frame - 24, fps, config: {damping: 8}});
  const count = (to: number) => Math.round(interpolate(frame, [16, 46], [0, to], clamp));
  const bob = Math.sin(frame / 7) * 6;
  const tilt = Math.sin(frame / 11) * 5;

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar app={frame < OPEN_AT + 6 ? 'Notes' : 'Terminal'} />
      <NotesWindow draft={DRAFT} typing={false} />
      {raise > 0 ? (
        <TerminalWindow style={{opacity: Math.min(1, raise * 1.5), transform: `translateY(${(1 - raise) * 90}px) scale(${0.94 + raise * 0.06})`}} />
      ) : null}
      <Captions entries={CAPTIONS} box={{top: 400, left: 90, width: 530}} />
      <NotchDrop
        width={interpolate(open, [0, 1], [NOTCH_WIDTH, BANNER.width])}
        height={interpolate(open, [0, 1], [MENU_HEIGHT, BANNER.height])}
      >
        <div style={{height: MENU_HEIGHT, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
          <PixelSprite sprite={SPRITES.rabbitRun} size={56} />
        </div>
        <div
          style={{
            position: 'absolute',
            top: MENU_HEIGHT,
            left: 0,
            width: BANNER.width,
            height: BANNER.height - MENU_HEIGHT,
            display: 'flex',
            alignItems: 'center',
            gap: 24,
            padding: '0 40px',
            opacity: interpolate(open, [0.5, 1], [0, 1], clamp),
          }}
        >
          <PixelSprite sprite={SPRITES.martiniOlive} size={64} />
          <div style={{flex: 1}}>
            <div style={{fontSize: 30, fontWeight: 700}}>
              Finished <span style={{fontWeight: 400, color: UI.dim, marginLeft: 6}}>webapp</span>
              <span style={{color: UI.greenDot, marginLeft: 12, fontWeight: 600}}>+1</span>
            </div>
            <div style={{fontSize: 27, marginTop: 6, color: '#ddd', height: 36}}>
              {typed('Dark mode is in. All 214 tests pass.', frame, 14, 1.6)}
            </div>
          </div>
          <div style={{fontSize: 27, color: UI.dim, display: 'flex', gap: 16, fontVariantNumeric: 'tabular-nums'}}>
            <span>{count(6)} files</span>
            <span style={{color: UI.greenDot}}>+{count(184)}</span>
            <span style={{color: UI.red}}>−{count(22)}</span>
            <span style={{marginLeft: 10}}>5m 12s</span>
          </div>
          <Btn label="Open" kind="deny" width={130} flash={flash} />
        </div>
      </NotchDrop>
      <div
        style={{
          position: 'absolute',
          left: 220,
          top: 780 + bob,
          transform: `scale(${pop}) rotate(${(1 - pop) * -30 + tilt}deg)`,
        }}
      >
        <PixelSprite sprite={SPRITES.martiniOlive} size={200} />
      </div>
      <Sparkles x={300} y={860} spread={340} from={30} />
      <Ripple x={OPEN.x} y={OPEN.y} at={OPEN_AT} />
      {frame > 50 ? (
        <Cursor x={interpolate(move, [0, 1], [1250, OPEN.x - 4])} y={interpolate(move, [0, 1], [860, OPEN.y - 4])} pressed={frame >= OPEN_AT && frame < OPEN_AT + 6} />
      ) : null}
    </AbsoluteFill>
  );
};
