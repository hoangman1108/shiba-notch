import {AbsoluteFill, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {Btn, MenuBar, MENU_HEIGHT, NotchDrop, NOTCH_WIDTH, typed, UI} from '../notch-ui';
import {PixelSprite} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {WALLPAPER} from '../theme';
import {Headline, Sparkles, Words} from '../ui';

const BANNER = {width: 1150, height: 250};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

export const Finished: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const open = spring({frame: frame - 4, fps, config: {damping: 14}});
  const pop = spring({frame: frame - 24, fps, config: {damping: 8}});
  const count = (to: number) => Math.round(interpolate(frame, [16, 46], [0, to], clamp));
  const bob = Math.sin(frame / 7) * 6;
  const tilt = Math.sin(frame / 11) * 5;

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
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
          <Btn label="Open" kind="deny" width={130} />
        </div>
      </NotchDrop>
      <AbsoluteFill style={{top: 470, alignItems: 'center'}}>
        <Headline size={80} style={{textAlign: 'center'}}>
          <Words text="Know when a turn is done." delay={12} />
        </Headline>
        <Headline size={40} color="rgba(255,255,255,0.9)" style={{fontWeight: 500, marginTop: 24, textAlign: 'center'}}>
          <Words text="Its last line, what it changed, how long it took. Open jumps right to it." delay={26} stagger={2} />
        </Headline>
      </AbsoluteFill>
      <div
        style={{
          position: 'absolute',
          left: 860,
          top: 770 + bob,
          transform: `scale(${pop}) rotate(${(1 - pop) * -30 + tilt}deg)`,
        }}
      >
        <PixelSprite sprite={SPRITES.martiniOlive} size={200} />
      </div>
      <Sparkles x={940} y={840} spread={360} from={30} />
    </AbsoluteFill>
  );
};
