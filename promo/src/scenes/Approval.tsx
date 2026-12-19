import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {DRAFT, NotesWindow} from '../app-windows';
import {Btn, MenuBar, MENU_HEIGHT, NotchDrop, NOTCH_WIDTH, Ring, typed, UI} from '../notch-ui';
import {PixelSprite} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {COLORS, FONT, MONO, WALLPAPER} from '../theme';
import {Captions, Confetti, Cursor, Ripple, type CaptionEntry} from '../ui';

const BANNER = {width: 1300, height: 250};
export const BANNER_AT = 24;
export const PRESS_AT = 84;
const PAUSE_AT = 58;
const RESUME_AT = PRESS_AT + 12;
const ALLOW = {x: (1920 + BANNER.width) / 2 - 40 - 75, y: MENU_HEIGHT + (BANNER.height - MENU_HEIGHT) / 2};
const CAPTIONS: CaptionEntry[] = [
  {from: BANNER_AT, title: 'Approve without leaving your app.', detail: 'Click Allow. Your caret stays put.'},
  {from: RESUME_AT + 14, title: 'Then keep typing.', detail: 'No answer? The agent asks the usual way.'},
];
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

export const Approval: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const open = spring({frame: frame - BANNER_AT, fps, config: {damping: 14}});
  const close = spring({frame: frame - PRESS_AT - 10, fps, config: {damping: 16}});
  const t = open * (1 - close);
  const width = interpolate(t, [0, 1], [NOTCH_WIDTH, BANNER.width]);
  const height = interpolate(t, [0, 1], [MENU_HEIGHT, BANNER.height]);

  const move = interpolate(frame, [PAUSE_AT, PRESS_AT - 4], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const pressed = frame >= PRESS_AT && frame < PRESS_AT + 6;
  const flash = interpolate(frame, [PRESS_AT, PRESS_AT + 3, PRESS_AT + 12], [0, 1, 0], clamp);
  const toast = spring({frame: frame - PRESS_AT - 18, fps, config: {damping: 10}});
  const typing = frame < PAUSE_AT || frame >= RESUME_AT;
  const typedFrames = Math.min(frame, PAUSE_AT) + Math.max(0, frame - RESUME_AT);
  const seconds = Math.max(0, frame - BANNER_AT) / 30;

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar app="Notes" />
      <NotesWindow draft={typed(DRAFT, typedFrames, 0, 0.85)} typing={typing} />
      <Captions entries={CAPTIONS} box={{top: 560, left: 90, width: 530}} />
      <NotchDrop width={width} height={height}>
        <div style={{height: MENU_HEIGHT, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
          <PixelSprite sprite={SPRITES.catPlead} size={56} />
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
            opacity: interpolate(t, [0.5, 1], [0, 1], clamp),
          }}
        >
          <div
            style={{
              width: 64,
              height: 64,
              borderRadius: 16,
              background: '#262626',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              fontFamily: MONO,
              fontSize: 26,
            }}
          >
            ›_
          </div>
          <div style={{flex: 1}}>
            <div style={{fontSize: 30, fontWeight: 700}}>
              Run this command? <span style={{fontWeight: 400, color: UI.dim}}>api</span>
            </div>
            <div style={{fontFamily: MONO, fontSize: 28, marginTop: 6, height: 36, whiteSpace: 'nowrap'}}>
              {typed('$ pnpm db:migrate --env staging', frame, BANNER_AT + 6, 1.4)}
              <span style={{opacity: frame % 14 < 7 ? 1 : 0}}>▍</span>
            </div>
          </div>
          <Ring value={Math.max(0, 23 - Math.floor(seconds))} progress={1 - seconds / 30} size={60} />
          <span style={{fontSize: 30, color: '#ccc', margin: '0 6px'}}>•••</span>
          <Btn label="Deny" kind="deny" />
          <Btn label="Allow" kind="allow" flash={flash} />
        </div>
      </NotchDrop>
      <Ripple x={ALLOW.x} y={ALLOW.y} at={PRESS_AT} />
      <Confetti x={ALLOW.x} y={ALLOW.y} at={PRESS_AT + 2} />
      <div
        style={{
          position: 'absolute',
          left: '50%',
          top: 130,
          transform: `translateX(-50%) scale(${0.6 + toast * 0.4})`,
          opacity: Math.min(toast * 1.5, 1),
          background: 'rgba(0,0,0,0.85)',
          borderRadius: 999,
          padding: '18px 34px',
          fontFamily: MONO,
          fontSize: 32,
          color: COLORS.text,
          whiteSpace: 'nowrap',
        }}
      >
        <span style={{color: '#7fd18b', fontFamily: FONT, fontWeight: 700}}>✓ Allowed</span>
        &nbsp;&nbsp;pnpm db:migrate --env staging
      </div>
      {frame > PAUSE_AT - 4 && frame < PRESS_AT + 20 ? (
        <Cursor
          x={interpolate(move, [0, 1], [1250, ALLOW.x - 4])}
          y={interpolate(move, [0, 1], [860, ALLOW.y - 4])}
          pressed={pressed}
        />
      ) : null}
    </AbsoluteFill>
  );
};
