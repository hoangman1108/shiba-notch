import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {fileCenter, FileThumb, Finder, sidebarCenter, type FileKind, type FinderFile} from '../finder';
import {
  Btn, MenuBar, MENU_HEIGHT, NotchDrop, NotchHeader, NOTCH_WIDTH, PANEL_TABS, SlideIn, Tabs, typed, UI,
} from '../notch-ui';
import {PixelSprite} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {FONT, WALLPAPER} from '../theme';
import {Cursor, Headline, Ripple, Words} from '../ui';

type Kind = Exclude<FileKind, 'folder'>;
type ShelfFile = {name: string; folder: string; size: string; kind: Kind};
const HERO: ShelfFile = {name: 'hero-final@2x.png', folder: '~/Desktop', size: '2.4 MB', kind: 'image'};
const GUIDE: ShelfFile = {name: 'Brand guidelines.pdf', folder: '~/Downloads', size: '8.1 MB', kind: 'doc'};
const CLIP: ShelfFile = {name: 'onboarding.mov', folder: '~/Downloads', size: '41 MB', kind: 'video'};

type Drag = {files: ShelfFile[]; grab: number; hit: number; over: number; drop: number};
export const DRAGS: [Drag, Drag] = [
  {files: [HERO], grab: 28, hit: 52, over: 62, drop: 72},
  {files: [GUIDE, CLIP], grab: 125, hit: 149, over: 158, drop: 168},
];
const [FIRST, SECOND] = DRAGS;
const CLOSE_AT = 91;
export const SWITCH_AT = 101;
const MARQUEE = {from: 106, to: 115, left: 975, top: 590, right: 1500, bottom: 850};
const FINDER_OUT = 176;
export const SEND_AT = 204;
export const PICK_AT = 242;

const DESKTOP: FinderFile[] = [{name: 'Launch', kind: 'folder'}, HERO, {name: 'Old drafts', kind: 'folder'}];
const DOWNLOADS: FinderFile[] = [GUIDE, CLIP, {name: 'icon-set', kind: 'folder'}];

const PANEL = {width: 1240, replyHeight: 540};
const PANEL_LEFT = (1920 - PANEL.width) / 2;
const WING = 110;
const CONTENT_TOP = 152;
const ROW = 100;
const ZONES = {height: 150, space: 166};
const ZONE_CENTER = {x: PANEL_LEFT + 415, y: CONTENT_TOP + ZONES.height / 2};
const ICON = {size: 64, gap: 18, sendIndex: 2};
const FULL_HEIGHT = 690;
const SEND = {
  x: PANEL_LEFT + PANEL.width - 40 - 7 * ICON.size - 6 * ICON.gap + ICON.sendIndex * (ICON.size + ICON.gap) + ICON.size / 2,
  y: FULL_HEIGHT - 72,
};
const MENU = {left: SEND.x - 24, top: SEND.y + 40, width: 560, item: 42};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;
const ease = {...clamp, easing: Easing.inOut(Easing.cubic)};

const SHELF_TAB = PANEL_TABS.findIndex((tab) => tab.label === 'Shelf');
const SESSIONS_TAB = PANEL_TABS.findIndex((tab) => tab.label === 'Sessions');

const landedAt = (drag: Drag, index: number) => drag.drop + 3 + index * 5;
const ARRIVALS = DRAGS.flatMap((drag) => drag.files.map((file, i) => ({file, at: landedAt(drag, i)})));
const SHELVED = ARRIVALS.map((arrival) => arrival.file);

const FOOTER_ICONS = [
  'M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12zM12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6z',
  'M3 19V5h6l2 2.5h10V19z',
  'M21 3L3 10.5l7 3 3 7z M21 3l-11 10.5',
  'M12 15V3M8 6.5L12 3l4 3.5M7 10H5v11h14V10h-2',
  'M12 12v.01M8.5 15.5a5 5 0 0 1 0-7M15.5 8.5a5 5 0 0 1 0 7M5.5 18.5a9 9 0 0 1 0-13M18.5 5.5a9 9 0 0 1 0 13',
  'M6 3h12v18H6zM12 3v2M12 7v2M12 11v2M10.5 15h3v3h-3z',
  'M5.5 12h1M11.5 12h1M17.5 12h1',
];

const TRAY = 'M3 13l3-8h12l3 8v6H3zM3 13h5l1.5 3h5L16 13h5';

const Zone: React.FC<{title: string; detail?: string; path: string; targeted: boolean; flex: number}> = ({title, detail, path, targeted, flex}) => (
  <div style={{flex, height: ZONES.height, boxSizing: 'border-box', borderRadius: 26, border: `3px dashed ${targeted ? UI.orange : '#4a4a4a'}`, background: targeted ? 'rgba(240,160,75,0.16)' : undefined, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 5, whiteSpace: 'nowrap'}}>
    <svg width={42} height={42} viewBox="0 0 24 24" stroke={targeted ? UI.orange : '#ccc'} strokeWidth={1.8} fill="none" strokeLinecap="round" strokeLinejoin="round">
      <path d={path} />
    </svg>
    <span style={{fontSize: 27, fontWeight: 600}}>{title}</span>
    {detail ? <span style={{fontSize: 23, color: UI.dim}}>{detail}</span> : null}
  </div>
);

const DropZones: React.FC<{show: number; targeted: boolean; count: number}> = ({show, targeted, count}) => (
  <div style={{height: ZONES.space * show, opacity: show, overflow: 'hidden'}}>
    <div style={{display: 'flex', gap: 16}}>
      <Zone flex={2} title="Add to “Landing page”" detail={count === 0 ? 'Empty now' : `${count} ${count === 1 ? 'file' : 'files'} on it now`} path="M12 3v9M8.5 8.5L12 12l3.5-3.5M7 8H5.5L3 14v5h18v-5l-2.5-6H17M3 14h5l1.5 2.5h5L16 14h5" targeted={targeted} />
      <Zone flex={1} title="New shelf" path="M12 5v14M5 12h14" targeted={false} />
    </div>
  </div>
);

const ThumbStack: React.FC<{files: ShelfFile[]; size: number; spread: number}> = ({files, size, spread}) => (
  <div style={{position: 'relative', width: size + spread * (files.length - 1), height: size}}>
    {files.map((file, i) => (
      <div key={file.name} style={{position: 'absolute', left: i * spread, top: 0, width: size, height: size, display: 'flex', alignItems: 'center', justifyContent: 'center', transform: `rotate(${(i - (files.length - 1) / 2) * 7}deg)`}}>
        <FileThumb kind={file.kind} size={size} />
      </div>
    ))}
  </div>
);

const ShelfFooter: React.FC<{files: ShelfFile[]; pressed: boolean; show: number}> = ({files, pressed, show}) => (
  <div style={{position: 'absolute', bottom: 0, left: 0, right: 0, height: 120, padding: '0 40px 24px 28px', boxSizing: 'border-box', background: UI.bg, opacity: show, display: 'flex', alignItems: 'center'}}>
    <div style={{display: 'flex', alignItems: 'center', gap: 22, height: 90, padding: '0 28px 0 20px', borderRadius: 22, border: `3px solid ${UI.orange}`, background: '#2a1b0b'}}>
      <ThumbStack files={files} size={54} spread={24} />
      <div>
        <div style={{fontSize: 27, fontWeight: 700, color: UI.orange}}>Drag {files.length} {files.length === 1 ? 'file' : 'files'}</div>
        <div style={{fontSize: 22, color: '#ddd'}}>into any app at once</div>
      </div>
    </div>
    <div style={{marginLeft: 'auto', display: 'flex', gap: ICON.gap}}>
      {FOOTER_ICONS.map((path, i) => {
        const active = i === ICON.sendIndex && pressed;
        return (
          <span key={path} style={{width: ICON.size, height: ICON.size, borderRadius: 14, background: active ? '#333' : undefined, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <svg width={36} height={36} viewBox="0 0 24 24" stroke={active ? UI.orange : '#ddd'} strokeWidth={1.7} fill="none" strokeLinecap="round" strokeLinejoin="round">
              <path d={path} />
            </svg>
          </span>
        );
      })}
    </div>
  </div>
);

const SUMMARY = ['', '1 file from 1 folder · 2.4 MB', '2 files from 2 folders · 10.5 MB', '3 files from 2 folders · 51.5 MB'];

const ShelfView: React.FC<{zones: number; targeted: boolean; pressed: boolean}> = ({zones, targeted, pressed}) => {
  const frame = useCurrentFrame();
  const arrived = ARRIVALS.filter((arrival) => frame >= arrival.at);
  const files = arrived.map((arrival) => arrival.file);
  return (
    <>
      <div style={{position: 'absolute', top: CONTENT_TOP, left: 28, right: 40}}>
        <DropZones show={zones} targeted={targeted} count={files.length} />
        <div style={{display: 'flex', alignItems: 'center', height: 52}}>
          <span style={{background: '#2b2b2b', borderRadius: 999, padding: '9px 24px', fontSize: 26, fontWeight: 600}}>
            Landing page <span style={{color: UI.dim, marginLeft: 4}}>{files.length}</span>
          </span>
          <span style={{fontSize: 34, color: '#ccc', marginLeft: 20}}>+</span>
        </div>
        {files.length > 0 ? (
          <div style={{display: 'flex', height: 36, fontSize: 24, color: UI.dim, margin: '10px 0 0 12px'}}>
            {SUMMARY[files.length]}
            <span style={{marginLeft: 'auto', color: '#ccc', fontWeight: 600}}>Select All&nbsp;&nbsp;&nbsp;Clear</span>
          </div>
        ) : null}
        {arrived.map(({file, at}) => (
          <SlideIn key={file.name} at={at}>
            <div style={{display: 'flex', alignItems: 'center', gap: 22, height: ROW, padding: '0 24px'}}>
              <div style={{width: 78, display: 'flex', justifyContent: 'center'}}>
                <FileThumb kind={file.kind} size={72} />
              </div>
              <div style={{flex: 1}}>
                <div style={{fontSize: 28, fontWeight: 600}}>{file.name}</div>
                <div style={{fontSize: 23, color: UI.dim}}>{file.folder}</div>
              </div>
              <span style={{fontSize: 25, color: UI.dim}}>{file.size}</span>
            </div>
          </SlideIn>
        ))}
      </div>
      {files.length > 0 ? <ShelfFooter files={files} pressed={pressed} show={interpolate(frame, [FIRST.drop + 8, FIRST.drop + 14], [0, 1], clamp)} /> : null}
    </>
  );
};

const MENU_ROWS: {text: string; header?: boolean; line?: boolean}[] = [
  {text: 'New Chat'},
  {text: 'Chats', header: true, line: true},
  {text: 'Cap the retry backoff at 30 seconds'},
  {text: 'Reply to a session', header: true, line: true},
  {text: 'design-system · Rename spacing'},
  {text: 'webapp · Add dark mode'},
  {text: 'docs · Rewrite the install guide'},
];
const PICKED = MENU_ROWS.findIndex((row) => row.text.startsWith('webapp'));
const PICK = {x: MENU.left + 200, y: MENU.top + 10 + (PICKED + 0.5) * MENU.item};

const SendMenu: React.FC<{show: number; hovered: boolean}> = ({show, hovered}) => (
  <div
    style={{
      position: 'absolute',
      left: MENU.left,
      top: MENU.top,
      width: MENU.width,
      padding: 10,
      boxSizing: 'border-box',
      borderRadius: 18,
      background: 'rgba(38,36,42,0.97)',
      boxShadow: '0 24px 60px rgba(20,5,40,0.5), 0 0 0 1px rgba(255,255,255,0.14)',
      fontFamily: FONT,
      color: UI.text,
      opacity: show,
      transform: `scale(${0.94 + show * 0.06})`,
      transformOrigin: '10% 0%',
    }}
  >
    {MENU_ROWS.map((row, i) => {
      const active = hovered && i === PICKED;
      return (
        <div
          key={row.text}
          style={{
            height: MENU.item,
            boxSizing: 'border-box',
            display: 'flex',
            alignItems: 'center',
            padding: '0 18px',
            borderRadius: active ? 10 : 0,
            borderTop: row.line ? '1px solid rgba(255,255,255,0.14)' : undefined,
            background: active ? '#2f6fe0' : undefined,
            fontSize: row.header ? 21 : 25,
            fontWeight: row.header ? 600 : 500,
            color: row.header ? UI.dim : UI.text,
            whiteSpace: 'nowrap',
          }}
        >
          {row.text}
        </div>
      );
    })}
  </div>
);

const ReplyView: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const draft = typed('Use these on the landing page', frame, PICK_AT + 22, 0.9);
  return (
    <div style={{position: 'absolute', top: CONTENT_TOP, left: 40, right: 40}}>
      <div style={{fontSize: 24, fontWeight: 600, color: UI.dim}}>‹&nbsp; Sessions</div>
      <div style={{display: 'flex', alignItems: 'center', gap: 22, marginTop: 18}}>
        <PixelSprite sprite={SPRITES.otterSleep} size={60} />
        <div style={{flex: 1}}>
          <div style={{fontSize: 30, fontWeight: 700}}>webapp</div>
          <div style={{fontSize: 24, color: UI.dim}}>
            Claude Code · Idle · 4m
          </div>
        </div>
        <Btn label="Open session" kind="deny" width={200} />
      </div>
      <div style={{display: 'flex', gap: 16, marginTop: 24, height: 104}}>
        {SHELVED.map((file, i) => {
          const pop = spring({frame: frame - PICK_AT - 12 - i * 4, fps, config: {damping: 11}});
          return (
            <div key={file.name} style={{position: 'relative', width: 104, height: 104, borderRadius: 16, background: '#222', display: 'flex', alignItems: 'center', justifyContent: 'center', transform: `scale(${pop})`}}>
              <FileThumb kind={file.kind} size={76} />
              <span style={{position: 'absolute', top: 5, right: 7, width: 26, height: 26, borderRadius: 999, background: '#444', fontSize: 17, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>✕</span>
            </div>
          );
        })}
      </div>
      <div style={{display: 'flex', alignItems: 'center', height: 68, marginTop: 18, background: UI.card, borderRadius: 18, padding: '0 10px 0 24px', fontSize: 27}}>
        <span style={{flex: 1, color: draft ? UI.text : UI.dim}}>
          {draft || 'Message webapp, or paste an image'}
          {draft ? <span style={{opacity: frame % 14 < 7 ? 1 : 0}}>▍</span> : null}
        </span>
        <Btn label="Send" kind="deny" width={120} />
      </div>
      <div style={{fontSize: 21, color: '#777', margin: '12px 0 0 14px'}}>
        Claude receives this as a message from another session.
      </div>
    </div>
  );
};

type Point = {x: number; y: number};
type Stop = Point & {at: number};

const NOTCH_POINT = {x: 960, y: 44};
const DROP_POINT = {x: ZONE_CENTER.x + 265, y: ZONE_CENTER.y + 6};
const dragStops = (drag: Drag, from: Point): Stop[] => [
  {at: drag.grab - 3, ...from},
  {at: drag.grab + 2, ...from},
  {at: drag.hit + 1, ...NOTCH_POINT},
  {at: drag.over, ...DROP_POINT},
  {at: drag.drop + 3, ...DROP_POINT},
];
const STOPS: Stop[] = [
  {at: 8, x: 1600, y: 1010},
  ...dragStops(FIRST, fileCenter(1)),
  {at: SWITCH_AT - 3, ...sidebarCenter('Downloads')},
  {at: SWITCH_AT + 1, ...sidebarCenter('Downloads')},
  {at: MARQUEE.from, x: MARQUEE.left, y: MARQUEE.top},
  {at: MARQUEE.to, x: MARQUEE.right, y: MARQUEE.bottom},
  ...dragStops(SECOND, fileCenter(0)),
  {at: SEND_AT - 4, ...SEND},
  {at: SEND_AT + 8, ...SEND},
  {at: PICK_AT - 6, ...PICK},
];

function cursorAt(frame: number): Point {
  const next = STOPS.findIndex((stop) => stop.at > frame);
  const to = STOPS[next];
  const from = STOPS[next - 1];
  if (!to || !from) return next === 0 && to ? to : PICK;
  const t = interpolate(frame, [from.at, to.at], [0, 1], ease);
  return {x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t};
}

const DragGhost: React.FC<{drag: Drag}> = ({drag}) => {
  const frame = useCurrentFrame();
  if (frame < drag.grab || frame > drag.drop + 8) return null;
  const at = cursorAt(frame);
  const lift = interpolate(frame, [drag.grab, drag.grab + 5], [0, 1], clamp);
  const sink = interpolate(frame, [drag.drop, drag.drop + 8], [0, 1], {...clamp, easing: Easing.in(Easing.cubic)});
  const tilt = Math.max(-14, Math.min(14, (cursorAt(frame - 2).x - at.x) * -0.35));
  const size = 150;
  const count = drag.files.length;
  return (
    <div style={{position: 'absolute', left: at.x - (size + (count - 1) * 40) / 2, top: at.y - size / 2, opacity: 0.95 * (1 - sink), transform: `rotate(${tilt}deg) scale(${(1 + lift * 0.08) * (1 - sink * 0.75)})`, filter: `drop-shadow(0 ${lift * 22}px ${lift * 24}px rgba(20,5,40,0.45))`}}>
      <ThumbStack files={drag.files} size={size} spread={40} />
      {count > 1 ? (
        <span style={{position: 'absolute', top: -6, right: -14, width: 46, height: 46, borderRadius: 999, background: '#e5342b', color: '#fff', fontFamily: FONT, fontSize: 27, fontWeight: 700, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>{count}</span>
      ) : null}
    </div>
  );
};

const FinderStage: React.FC = () => {
  const frame = useCurrentFrame();
  const out = interpolate(frame, [FINDER_OUT, FINDER_OUT + 14], [0, 1], {...clamp, easing: Easing.in(Easing.cubic)});
  if (out >= 1) return null;
  const switched = frame >= SWITCH_AT;
  const box = cursorAt(Math.min(frame, MARQUEE.to));
  const swept = DOWNLOADS.slice(0, 2).filter((_, i) => frame >= MARQUEE.from + 3 && box.x > fileCenter(i).x - 60);
  const selected = switched ? swept.map((file) => file.name) : frame >= FIRST.grab - 1 ? [HERO.name] : [];
  return (
    <div style={{opacity: 1 - out, transform: `translateY(${out * 260}px)`}}>
      <Finder folder={switched ? 'Downloads' : 'Desktop'} files={switched ? DOWNLOADS : DESKTOP} selected={selected} />
      {frame > MARQUEE.from && frame <= MARQUEE.to ? (
        <div style={{position: 'absolute', left: MARQUEE.left, top: MARQUEE.top, width: box.x - MARQUEE.left, height: box.y - MARQUEE.top, background: 'rgba(255,255,255,0.12)', border: '2px solid rgba(255,255,255,0.45)'}} />
      ) : null}
    </div>
  );
};

const Wings: React.FC<{opacity: number; count: number}> = ({opacity, count}) => (
  <div style={{position: 'absolute', inset: 0, height: MENU_HEIGHT, display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: '0 34px', opacity}}>
    <svg width={46} height={46} viewBox="0 0 24 24" fill={UI.orange} stroke={UI.orange} strokeWidth={1.8} strokeLinejoin="round">
      <path d={TRAY} fillOpacity={0.35} />
    </svg>
    <span style={{fontSize: 36, fontWeight: 700, color: '#cfcfcf'}}>{count}</span>
  </div>
);

const CAPTIONS: {from: number; title: string; detail: string; narrow?: boolean}[] = [
  {from: 0, title: 'Drag a file onto the notch.', detail: 'It opens and takes it.', narrow: true},
  {from: SWITCH_AT, title: 'Then grab more from any folder.', detail: 'The tray keeps count.', narrow: true},
  {from: FINDER_OUT + 4, title: 'Kept until you need them.', detail: 'Drag them all out together, zip, AirDrop or Send to.'},
  {from: PICK_AT + 6, title: 'Hand them to a chat or a session.', detail: 'They wait in the message field until you hit Send.'},
];

const Caption: React.FC = () => {
  const frame = useCurrentFrame();
  const caption = CAPTIONS.filter((entry) => frame >= entry.from).at(-1);
  if (!caption) return null;
  const {title, detail, from, narrow} = caption;
  return (
    <AbsoluteFill style={{top: narrow ? 690 : 750, left: narrow ? 90 : 110, width: narrow ? 520 : 1010}}>
      <Headline size={64} style={{textShadow: '0 2px 30px rgba(0,0,0,0.25)'}}>
        <Words key={title} text={title} delay={from + 4} stagger={2} />
      </Headline>
      <Headline size={34} color="rgba(255,255,255,0.9)" style={{fontWeight: 500, marginTop: 18}}>
        <Words key={detail} text={detail} delay={from + 14} stagger={2} />
      </Headline>
    </AbsoluteFill>
  );
};

const PRESSES: [number, number][] = [
  [FIRST.grab, FIRST.drop], [SWITCH_AT, SWITCH_AT + 5], [MARQUEE.from, MARQUEE.to],
  [SECOND.grab, SECOND.drop], [SEND_AT, SEND_AT + 6], [PICK_AT, PICK_AT + 6],
];

function usePanel() {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const at = (start: number) => spring({frame: frame - start, fps, config: {damping: 16}});
  const open = at(FIRST.hit) - at(CLOSE_AT) + at(SECOND.hit);
  const zones = DRAGS.reduce(
    (sum, drag) => sum + (frame >= drag.hit ? interpolate(frame, [drag.drop + 2, drag.drop + 10], [1, 0], ease) : 0), 0);
  const rows = ARRIVALS.reduce((sum, arrival) => sum + at(arrival.at), 0);
  const filled = at(ARRIVALS[0]?.at ?? 0);
  const shelfHeight = 204 + zones * ZONES.space + filled * 186 + (1 - filled) * 20 + rows * ROW;
  return {open, zones, shelfHeight, wing: at(CLOSE_AT)};
}

export const Shelf: React.FC = () => {
  const frame = useCurrentFrame();
  const {open, zones, shelfHeight, wing} = usePanel();
  const swap = interpolate(frame, [PICK_AT + 4, PICK_AT + 16], [0, 1], ease);
  const menuIn = interpolate(frame, [SEND_AT + 2, SEND_AT + 8], [0, 1], clamp);
  const menuOut = interpolate(frame, [PICK_AT + 3, PICK_AT + 8], [0, 1], clamp);
  const cursor = cursorAt(frame);
  const count = ARRIVALS.filter((arrival) => frame >= arrival.at).length;
  const tabs = PANEL_TABS.map((tab) =>
    tab.label === 'Shelf' ? {label: tab.label, count} : tab.label === 'Inbox' ? {label: tab.label} : tab);
  const targeted = DRAGS.some((drag) => frame >= drag.over - 3 && frame < drag.drop + 4);

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
      <Caption />
      <FinderStage />
      <NotchDrop
        width={interpolate(open, [0, 1], [NOTCH_WIDTH + WING * 2 * wing, PANEL.width])}
        height={interpolate(open, [0, 1], [MENU_HEIGHT, interpolate(swap, [0, 1], [shelfHeight, PANEL.replyHeight])])}
      >
        <Wings opacity={wing * Math.max(0, 1 - open * 3)} count={count} />
        <div style={{position: 'absolute', top: 0, left: '50%', marginLeft: -PANEL.width / 2, width: PANEL.width, height: shelfHeight, opacity: interpolate(open, [0.3, 0.9], [0, 1], clamp)}}>
          <NotchHeader text="All quiet" color={UI.dim} />
          <Tabs tabs={tabs} position={interpolate(swap, [0, 1], [SHELF_TAB, SESSIONS_TAB])} />
          <div style={{opacity: 1 - swap}}>
            <ShelfView zones={zones} targeted={targeted} pressed={frame >= SEND_AT} />
          </div>
          {swap > 0 ? (
            <div style={{opacity: swap}}>
              <ReplyView />
            </div>
          ) : null}
        </div>
      </NotchDrop>
      {menuIn > 0 && menuOut < 1 ? <SendMenu show={menuIn * (1 - menuOut)} hovered={frame >= PICK_AT - 10} /> : null}
      {DRAGS.map((drag) => (
        <DragGhost key={drag.grab} drag={drag} />
      ))}
      {DRAGS.map((drag) => (
        <Ripple key={drag.drop} x={DROP_POINT.x} y={DROP_POINT.y} at={drag.drop + 2} />
      ))}
      <Ripple x={SEND.x} y={SEND.y} at={SEND_AT} />
      <Ripple x={PICK.x} y={PICK.y} at={PICK_AT} />
      {frame < PICK_AT + 20 ? (
        <Cursor x={cursor.x - 4} y={cursor.y - 4} pressed={PRESSES.some(([from, to]) => frame >= from && frame < to)} />
      ) : null}
    </AbsoluteFill>
  );
};
