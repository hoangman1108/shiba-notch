import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {MenuBar, MENU_HEIGHT, NotchDrop, NotchHeader, NOTCH_WIDTH, PANEL_TABS, Tabs, typed, UI} from '../notch-ui';
import {WALLPAPER} from '../theme';
import {Cursor, Headline, Ripple, Words} from '../ui';

const PANEL = {width: 1240, height: 790};
const PANEL_LEFT = (1920 - PANEL.width) / 2;
const CONTENT_TOP = 150;
const PHONE = {left: 40, width: 320, height: 540};
const SIDE_LEFT = PHONE.left + PHONE.width + 50;
const FIELD = {top: CONTENT_TOP + 110, height: 70};
const OPEN_BUTTON = {x: PANEL_LEFT + PANEL.width - 40 - 80, y: FIELD.top + FIELD.height / 2};
const RECORD_BUTTON = {x: PANEL_LEFT + PHONE.left + PHONE.width / 2, y: CONTENT_TOP + PHONE.height + 44};
const OPEN_AT = 78;
const RECORD_AT = 118;
const DEEP_LINK = 'acme://notes/42';
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

const NOTES: [string, string, string][] = [
  ['Launch checklist', '9:12', 'Ship the dark icon, then the App Store text'],
  ['Standup', '8:40', 'API retries are in; review the paging PR'],
  ['Groceries', 'Yesterday', 'Oat milk, limes, coffee beans'],
  ['Trip to Da Lat', 'Tuesday', 'Book the bus, pack a jacket'],
  ['Ideas', 'Monday', "A widget that shows today's first note"],
];

const APPS: [string, string][] = [
  ['Acme Notes', 'dev.acme.notes'],
  ['Field Log', 'dev.acme.field'],
  ['Pantry', 'dev.acme.pantry'],
];

const NotesList: React.FC = () => (
  <div style={{padding: '0 14px'}}>
    <div style={{fontSize: 30, fontWeight: 700, margin: '6px 4px 12px'}}>Notes</div>
    <div style={{background: '#1c1c1e', borderRadius: 10, padding: '6px 12px', fontSize: 16, color: UI.dim}}>
      Search
    </div>
    <div style={{background: '#1c1c1e', borderRadius: 12, marginTop: 12}}>
      {NOTES.map(([title, when, line]) => (
        <div key={title} style={{padding: '9px 14px', borderBottom: '1px solid #2c2c2e'}}>
          <div style={{fontSize: 17, fontWeight: 600}}>{title}</div>
          <div style={{fontSize: 13, color: UI.dim, whiteSpace: 'nowrap', overflow: 'hidden'}}>
            {when}&nbsp;&nbsp;{line}
          </div>
        </div>
      ))}
    </div>
  </div>
);

const NoteDetail: React.FC = () => (
  <div style={{padding: '0 18px'}}>
    <div style={{fontSize: 17, color: UI.yellow, margin: '6px 0 14px'}}>‹ Notes</div>
    <div style={{fontSize: 26, fontWeight: 700}}>Launch checklist</div>
    <div style={{fontSize: 14, color: UI.dim, margin: '4px 0 16px'}}>Today at 9:12</div>
    {['Dark app icon', 'App Store screenshots', 'Release notes', 'Submit for review'].map((item, i) => (
      <div key={item} style={{display: 'flex', alignItems: 'center', gap: 10, fontSize: 17, marginBottom: 12}}>
        <span
          style={{
            width: 20,
            height: 20,
            borderRadius: 999,
            border: `2px solid ${i < 2 ? UI.yellow : '#555'}`,
            background: i < 2 ? UI.yellow : 'transparent',
          }}
        />
        <span style={{color: i < 2 ? UI.dim : UI.text}}>{item}</span>
      </div>
    ))}
  </div>
);

const Phone: React.FC<{navigate: number; recording: boolean}> = ({navigate, recording}) => {
  const frame = useCurrentFrame();
  return (
    <div
      style={{
        position: 'absolute',
        top: CONTENT_TOP,
        left: PHONE.left,
        width: PHONE.width,
        height: PHONE.height,
        borderRadius: 44,
        border: '3px solid #2a2a2a',
        background: '#000',
        overflow: 'hidden',
      }}
    >
      <div style={{display: 'flex', justifyContent: 'space-between', padding: '16px 28px 4px', fontSize: 16, fontWeight: 600}}>
        <span>9:41</span>
        {recording ? (
          <span style={{color: UI.red, opacity: frame % 30 < 20 ? 1 : 0.4}}>● REC</span>
        ) : (
          <span style={{color: '#ddd'}}>▮▮▮ ◔</span>
        )}
      </div>
      <div style={{position: 'relative', height: PHONE.height - 50}}>
        <div style={{position: 'absolute', inset: 0, transform: `translateX(${-navigate * 30}%)`, opacity: 1 - navigate * 0.6}}>
          <NotesList />
        </div>
        <div style={{position: 'absolute', inset: 0, background: '#000', transform: `translateX(${(1 - navigate) * 100}%)`}}>
          <NoteDetail />
        </div>
      </div>
    </div>
  );
};

const ControlsBar: React.FC<{recording: boolean}> = ({recording}) => (
  <div
    style={{
      position: 'absolute',
      top: CONTENT_TOP + PHONE.height + 14,
      left: PHONE.left,
      width: PHONE.width,
      height: 60,
      borderRadius: 16,
      background: '#161616',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'space-around',
      fontSize: 24,
      color: '#ddd',
    }}
  >
    <span>❚❚</span>
    <span>◉</span>
    <span style={{color: recording ? UI.red : '#ddd'}}>{recording ? '■' : '⦿'}</span>
    <span>☾</span>
    <span style={{background: '#2b2b2b', borderRadius: 10, padding: '4px 10px', fontWeight: 700, fontSize: 22}}>9:41</span>
  </div>
);

const SidePanel: React.FC<{frame: number; pressed: number}> = ({frame, pressed}) => (
  <div style={{position: 'absolute', top: CONTENT_TOP, left: SIDE_LEFT, right: 40}}>
    <div style={{fontSize: 32, fontWeight: 700}}>iPhone 17 Pro ⌄</div>
    <div style={{fontSize: 25, color: UI.dim, marginTop: 6}}>iOS 26.5 · 1206 × 2622</div>
    <div
      style={{
        position: 'absolute',
        top: FIELD.top - CONTENT_TOP,
        left: 0,
        right: 0,
        height: FIELD.height,
        background: '#161616',
        borderRadius: 16,
        display: 'flex',
        alignItems: 'center',
        padding: '0 10px 0 22px',
        fontSize: 28,
      }}
    >
      <span style={{flex: 1}}>
        {typed(DEEP_LINK, frame, 22, 1.2)}
        {frame < OPEN_AT ? <span style={{opacity: frame % 14 < 7 ? 1 : 0}}>▍</span> : null}
      </span>
      <span
        style={{
          background: pressed > 0 ? '#3a3a3a' : '#2b2b2b',
          borderRadius: 12,
          padding: '8px 36px',
          fontWeight: 700,
          fontSize: 26,
        }}
      >
        Open
      </span>
    </div>
    <div style={{position: 'absolute', top: FIELD.top - CONTENT_TOP + 110, left: 0, right: 0}}>
      <div style={{fontSize: 23, fontWeight: 700, color: UI.dim, letterSpacing: 1, marginLeft: 14}}>YOUR APPS 3</div>
      {APPS.map(([name, id]) => (
        <div key={id} style={{display: 'flex', alignItems: 'center', gap: 20, marginTop: 22, marginLeft: 12}}>
          <span style={{width: 50, height: 50, borderRadius: 12, background: '#1d1d1d', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 26, fontWeight: 700}}>
            {name[0]}
          </span>
          <div>
            <div style={{fontSize: 27, fontWeight: 600}}>{name}</div>
            <div style={{fontSize: 22, color: UI.dim}}>{id}</div>
          </div>
        </div>
      ))}
    </div>
  </div>
);

const TabIcons: React.FC<{recording: boolean}> = ({recording}) => (
  <div style={{position: 'absolute', top: 76, right: 34, height: 58, display: 'flex', alignItems: 'center', gap: 18, fontSize: 26, color: '#ccc'}}>
    <span>⛁</span>
    <span style={{position: 'relative', background: '#2b2b2b', borderRadius: 999, width: 54, height: 54, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
      ▯
      <span style={{position: 'absolute', top: 8, right: 10, width: 12, height: 12, borderRadius: 999, background: recording ? UI.red : UI.greenDot}} />
    </span>
  </div>
);

export const Simulator: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const open = spring({frame, fps, config: {damping: 15}});
  const navigate = interpolate(frame, [OPEN_AT + 4, OPEN_AT + 16], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const recording = frame >= RECORD_AT;
  const toOpen = interpolate(frame, [40, OPEN_AT - 4], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const toRecord = interpolate(frame, [OPEN_AT + 10, RECORD_AT - 4], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const cursorX = frame < OPEN_AT + 10 ? interpolate(toOpen, [0, 1], [1700, OPEN_BUTTON.x]) : interpolate(toRecord, [0, 1], [OPEN_BUTTON.x, RECORD_BUTTON.x]);
  const cursorY = frame < OPEN_AT + 10 ? interpolate(toOpen, [0, 1], [900, OPEN_BUTTON.y]) : interpolate(toRecord, [0, 1], [OPEN_BUTTON.y, RECORD_BUTTON.y]);
  const pressedOpen = frame >= OPEN_AT && frame < OPEN_AT + 6;
  const pressedRecord = frame >= RECORD_AT && frame < RECORD_AT + 6;

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
      <NotchDrop
        width={interpolate(open, [0, 1], [NOTCH_WIDTH, PANEL.width])}
        height={interpolate(open, [0, 1], [MENU_HEIGHT, PANEL.height])}
      >
        <div style={{position: 'absolute', top: 0, left: 0, width: PANEL.width, height: PANEL.height, opacity: open}}>
          <NotchHeader text="2 need you" />
          <Tabs tabs={PANEL_TABS} position={0} pill={false} />
          <TabIcons recording={recording} />
          <Phone navigate={navigate} recording={recording} />
          <ControlsBar recording={recording} />
          <SidePanel frame={frame} pressed={pressedOpen ? 1 : 0} />
        </div>
      </NotchDrop>
      <Ripple x={OPEN_BUTTON.x} y={OPEN_BUTTON.y} at={OPEN_AT} />
      <Ripple x={RECORD_BUTTON.x} y={RECORD_BUTTON.y} at={RECORD_AT} />
      {frame > 30 && frame < RECORD_AT + 24 ? (
        <Cursor x={cursorX - 4} y={cursorY - 4} pressed={pressedOpen || pressedRecord} />
      ) : null}
      <AbsoluteFill style={{top: PANEL.height + 50, alignItems: 'center'}}>
        <Headline size={64} style={{textAlign: 'center', textShadow: '0 2px 30px rgba(0,0,0,0.25)'}}>
          <Words text="Your iOS Simulator, live in the notch." delay={8} />
        </Headline>
        <Headline size={34} color="rgba(255,255,255,0.9)" style={{fontWeight: 500, marginTop: 18, textAlign: 'center'}}>
          <Words text="Deep links, your apps, screenshots and recordings, one click away." delay={22} stagger={2} />
        </Headline>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
