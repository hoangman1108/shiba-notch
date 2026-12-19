import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {MenuBar, UI} from '../notch-ui';
import {PixelSprite, type SpriteData} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {BEAT, FONT, WALLPAPER} from '../theme';
import {Cursor, Headline, Sparkles, Words} from '../ui';

export const SWAP_AT = 3 * BEAT;
export const MOVE_AT = 70;
export const PRESS_AT = 112;

const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;
const CLOCK = ['3:57', '3:58', '3:59', '4:00'];

const WINDOW = {left: 900, top: 150, width: 960};
const SIDEBAR = 220;
const MOOD = {left: WINDOW.left + 432, top: WINDOW.top + 306, width: 470};
const LILY = {x: MOOD.left + MOOD.width * 0.78, y: MOOD.top + 40};

const Segmented: React.FC<{options: string[]; position: number; width: number}> = ({
  options,
  position,
  width,
}) => {
  const slot = (width - 8) / options.length;
  return (
    <div style={{position: 'relative', display: 'flex', width, height: 52, padding: 4, boxSizing: 'border-box', borderRadius: 12, background: '#2b2b2e'}}>
      <div
        style={{
          position: 'absolute',
          top: 4,
          left: 4 + position * slot,
          width: slot,
          height: 44,
          borderRadius: 9,
          background: '#5a5a60',
          boxShadow: '0 2px 6px rgba(0,0,0,0.35)',
        }}
      />
      {options.map((option) => (
        <div
          key={option}
          style={{position: 'relative', flex: 1, display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 24, fontWeight: 600, whiteSpace: 'nowrap'}}
        >
          {option}
        </div>
      ))}
    </div>
  );
};

const Row: React.FC<{label: string; children: React.ReactNode; last?: boolean}> = ({label, children, last}) => (
  <div
    style={{
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'space-between',
      minHeight: 76,
      padding: '0 26px',
      borderBottom: last ? undefined : '1px solid #333',
      fontSize: 26,
    }}
  >
    <span>{label}</span>
    {children}
  </div>
);

const Group: React.FC<{title: string; children: React.ReactNode}> = ({title, children}) => (
  <div style={{marginTop: 22}}>
    <div style={{fontSize: 22, fontWeight: 700, color: UI.dim, margin: '0 0 10px 8px'}}>{title}</div>
    <div style={{background: '#232326', borderRadius: 16, overflow: 'hidden'}}>{children}</div>
  </div>
);

const PAGES = ['General', 'Appearance', 'Agents', "What's new"];

const Sidebar: React.FC = () => (
  <div style={{position: 'absolute', top: 12, bottom: 12, left: 12, width: SIDEBAR, borderRadius: 18, background: '#28282b', padding: '18px 14px', boxSizing: 'border-box'}}>
    <div style={{display: 'flex', gap: 12, marginBottom: 30, paddingLeft: 4}}>
      {['#ff5f57', '#febc2e', '#28c840'].map((color) => (
        <span key={color} style={{width: 18, height: 18, borderRadius: 9, background: color}} />
      ))}
    </div>
    {PAGES.map((page) => (
      <div
        key={page}
        style={{
          height: 48,
          display: 'flex',
          alignItems: 'center',
          paddingLeft: 18,
          borderRadius: 11,
          background: page === 'Appearance' ? '#47474c' : undefined,
          fontSize: 25,
          fontWeight: 600,
          color: page === 'Appearance' ? UI.text : '#bbb',
        }}
      >
        {page}
      </div>
    ))}
  </div>
);

const HourPopup: React.FC<{value: string}> = ({value}) => (
  <span style={{display: 'flex', alignItems: 'center', gap: 14, background: '#3a3a3f', borderRadius: 9, padding: '6px 16px', fontWeight: 600}}>
    {value}
    <span style={{fontSize: 16, color: '#ccc', lineHeight: 0.8, textAlign: 'center'}}>
      ▴<br />▾
    </span>
  </span>
);

const SettingsWindow: React.FC<{mood: number; finished: SpriteData}> = ({mood, finished}) => (
  <div
    style={{
      position: 'absolute',
      left: WINDOW.left,
      top: WINDOW.top,
      width: WINDOW.width,
      borderRadius: 26,
      background: '#1a1a1c',
      boxShadow: '0 40px 100px rgba(30,10,50,0.55), 0 0 0 1px rgba(255,255,255,0.08)',
      fontFamily: FONT,
      color: UI.text,
      padding: `0 28px 30px ${SIDEBAR + 48}px`,
    }}
  >
    <Sidebar />
    <div style={{height: 24}} />
    <Group title="Avatars">
      <Row label="Style">
        <Segmented options={['Pixel', 'Dots']} position={0} width={240} />
      </Row>
      <div style={{display: 'flex', justifyContent: 'center', gap: 44, padding: '14px 0 18px'}}>
        {[SPRITES.otterSleep, SPRITES.rabbitRun, SPRITES.catPlead, SPRITES.shibaAsk].map((sprite) => (
          <PixelSprite key={sprite.name} sprite={sprite} size={64} />
        ))}
      </div>
    </Group>
    <Group title="Finished">
      <Row label="Mood">
        <Segmented options={['Dark · martini', 'Bright · lily']} position={mood} width={MOOD.width} />
      </Row>
      <div style={{display: 'flex', justifyContent: 'center', padding: '10px 0 14px'}}>
        <PixelSprite sprite={finished} size={96} />
      </div>
    </Group>
    <Group title="Header drink">
      <Row label="Beer from">
        <HourPopup value="4:00 PM" />
      </Row>
      <Row label="Matcha from" last>
        <HourPopup value="9:00 AM" />
      </Row>
    </Group>
    <div style={{fontSize: 21, color: UI.dim, margin: '12px 0 0 8px'}}>
      Beer from 4:00 PM until 9:00 AM, matcha the rest of the day.
    </div>
  </div>
);

const HeaderHero: React.FC<{frame: number}> = ({frame}) => {
  const {fps} = useVideoConfig();
  const out = spring({frame: frame - SWAP_AT, fps, config: {damping: 16, mass: 0.5}});
  const pop = spring({frame: frame - SWAP_AT - 3, fps, config: {damping: 7, mass: 0.6}});
  const tick = Math.min(Math.floor(frame / BEAT), CLOCK.length - 1);
  const bump = 1 + 0.08 * Math.exp(-(frame - tick * BEAT) / 4);
  const evening = frame >= SWAP_AT;
  return (
    <div style={{position: 'relative', display: 'flex', flexDirection: 'column', alignItems: 'center'}}>
      <div
        style={{
          fontFamily: FONT,
          fontSize: 130,
          fontWeight: 700,
          fontVariantNumeric: 'tabular-nums',
          letterSpacing: -3,
          color: evening ? '#fff3d6' : '#fff',
          textShadow: '0 4px 30px rgba(60,20,60,0.3)',
          transform: `scale(${bump})`,
        }}
      >
        {CLOCK[tick]} <span style={{fontSize: 70}}>PM</span>
      </div>
      <div
        style={{
          position: 'relative',
          marginTop: 30,
          display: 'flex',
          alignItems: 'center',
          gap: 40,
          padding: '40px 70px',
          borderRadius: 60,
          background: UI.bg,
          boxShadow: '0 30px 80px rgba(40,10,60,0.45)',
        }}
      >
        <div style={{position: 'relative', width: 150, height: 188}}>
          {out < 0.98 ? (
            <div style={{position: 'absolute', inset: 0, transform: `scale(${1 - out}) rotate(${-40 * out}deg)`}}>
              <PixelSprite sprite={SPRITES.matchaCup} size={150} />
            </div>
          ) : null}
          {evening ? (
            <div style={{position: 'absolute', inset: 0, transform: `scale(${pop}) rotate(${(1 - pop) * 30}deg)`}}>
              <PixelSprite sprite={SPRITES.beerMug} size={150} />
            </div>
          ) : null}
        </div>
        <PixelSprite sprite={SPRITES.dachshundRun} size={330} />
      </div>
      <Sparkles x={20} y={170} spread={260} from={SWAP_AT + 2} />
    </div>
  );
};

export const Settings: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const move = interpolate(frame, [MOVE_AT, MOVE_AT + 22], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const windowIn = spring({frame: frame - MOVE_AT - 6, fps, config: {damping: 15}});
  const evening = frame >= SWAP_AT;
  const lily = frame >= PRESS_AT;
  const mood = interpolate(frame, [PRESS_AT, PRESS_AT + 8], [0, 1], {...clamp, easing: Easing.out(Easing.cubic)});

  const cursorT = interpolate(frame, [88, PRESS_AT - 4], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const cursor = {x: interpolate(cursorT, [0, 1], [1700, LILY.x]), y: interpolate(cursorT, [0, 1], [1060, LILY.y])};
  const pressed = frame >= PRESS_AT && frame < PRESS_AT + 6;

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
      <div
        style={{
          position: 'absolute',
          left: 0,
          right: 0,
          top: 190,
          display: 'flex',
          justifyContent: 'center',
          transform: `translateX(${-500 * move}px) scale(${1 - 0.22 * move})`,
          transformOrigin: '50% 30%',
        }}
      >
        <HeaderHero frame={frame} />
      </div>
      <AbsoluteFill style={{top: 850 - 40 * move, transform: `translateX(${-500 * move}px)`, alignItems: 'center'}}>
        <Headline size={72} style={{textAlign: 'center', whiteSpace: 'nowrap', textShadow: '0 4px 30px rgba(60,20,60,0.35)'}}>
          {frame < MOVE_AT ? (
            evening ? (
              <span key="beer" style={{color: '#fff3d6'}}>
                <Words text="A beer from four." delay={SWAP_AT + 2} />
              </span>
            ) : (
              <Words key="matcha" text="Iced matcha by day." delay={4} />
            )
          ) : (
            <Words key="yours" text="Make it yours. ⌘," delay={MOVE_AT + 8} />
          )}
        </Headline>
      </AbsoluteFill>
      <div style={{transform: `translateX(${(1 - windowIn) * 900}px)`, opacity: Math.min(windowIn * 2, 1)}}>
        <SettingsWindow mood={mood} finished={lily ? SPRITES.lilyBloom : SPRITES.martiniOlive} />
        {frame >= 88 ? <Cursor x={cursor.x} y={cursor.y} pressed={pressed} /> : null}
      </div>
    </AbsoluteFill>
  );
};
