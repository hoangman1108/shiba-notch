import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {MenuBar, NotchDrop, NotchHeader, NOTCH_WIDTH, MENU_HEIGHT, PANEL_TABS, Tabs, UI} from '../notch-ui';
import {SessionsView} from '../panel-views';
import {PixelSprite} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {WALLPAPER} from '../theme';
import {Cursor, Headline, Words} from '../ui';

const WING = 130;
const PANEL = {width: 1100, height: 800};
const MORPH_AT = 100;
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

export const Notch: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const grow = spring({frame: frame - 30, fps, config: {damping: 11}});
  const bump = spring({frame: frame - 52, fps, config: {damping: 8}});
  const count = frame < 52 ? 1 : 2;
  const morph = spring({frame: frame - MORPH_AT, fps, config: {damping: 15, mass: 0.9}});

  const notchWidth = NOTCH_WIDTH + WING * 2 * grow;
  const width = interpolate(morph, [0, 1], [notchWidth, PANEL.width]);
  const height = interpolate(morph, [0, 1], [MENU_HEIGHT, PANEL.height]);
  const hover = interpolate(frame, [70, 96], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const textTop = interpolate(morph, [0, 1], [440, 940]);
  const textScale = interpolate(morph, [0, 1], [1, 0.62]);

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
      <NotchDrop width={width} height={height}>
        <div
          style={{
            height: MENU_HEIGHT,
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '0 30px',
            opacity: 1 - morph * 3,
          }}
        >
          <div style={{transform: `scale(${grow}) translateY(${Math.sin(frame / 4) * 2}px)`}}>
            <PixelSprite sprite={SPRITES.catPlead} size={60} />
          </div>
          <div
            style={{
              fontWeight: 700,
              fontSize: 40,
              color: UI.orange,
              transform: `scale(${grow * (1 + (frame >= 52 ? (1 - bump) * 0.6 : 0))})`,
            }}
          >
            {count}
          </div>
        </div>
        {frame >= MORPH_AT ? (
          <div style={{position: 'absolute', top: 0, left: 0, width: PANEL.width, opacity: interpolate(morph, [0.4, 1], [0, 1], clamp)}}>
            <NotchHeader text="2 need you" />
            <Tabs
              tabs={PANEL_TABS}
              position={1}
            />
            <SessionsView at={MORPH_AT + 10} />
          </div>
        ) : null}
      </NotchDrop>
      <AbsoluteFill
        style={{top: textTop - 540, justifyContent: 'center', alignItems: 'center', transform: `scale(${textScale})`}}
      >
        <Headline size={84} style={{textAlign: 'center', textShadow: '0 2px 30px rgba(0,0,0,0.25)'}}>
          <Words text="The notch stays quiet" delay={6} />
        </Headline>
        <Headline size={84} style={{textAlign: 'center', textShadow: '0 2px 30px rgba(0,0,0,0.25)'}}>
          <Words text="until a session needs you." delay={44} />
        </Headline>
      </AbsoluteFill>
      {frame >= 66 && frame < MORPH_AT + 14 ? (
        <Cursor x={interpolate(hover, [0, 1], [1500, 1000])} y={interpolate(hover, [0, 1], [900, 36])} pressed={false} />
      ) : null}
    </AbsoluteFill>
  );
};
