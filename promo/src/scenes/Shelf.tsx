import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {
  Btn, MenuBar, MENU_HEIGHT, NotchDrop, NotchHeader, NOTCH_WIDTH, PANEL_TABS, SlideIn, Tabs, typed, UI,
} from '../notch-ui';
import {PixelSprite} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {FONT, WALLPAPER} from '../theme';
import {Cursor, Headline, Ripple, Words} from '../ui';

export const SEND_AT = 54;
export const PICK_AT = 92;

const PANEL = {width: 1240, shelfHeight: 690, replyHeight: 540};
const PANEL_LEFT = (1920 - PANEL.width) / 2;
const CONTENT_TOP = 152;
const FOOTER_TOP = 570;
const ICON = {size: 64, gap: 18, sendIndex: 3};
const SEND = {
  x: PANEL_LEFT + PANEL.width - 40 - 8 * ICON.size - 7 * ICON.gap + ICON.sendIndex * (ICON.size + ICON.gap) + ICON.size / 2,
  y: FOOTER_TOP + 48,
};
const MENU = {left: SEND.x - 24, top: SEND.y + 40, width: 560, item: 42};
const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;
const ease = {...clamp, easing: Easing.inOut(Easing.cubic)};

const SHELF_TABS = PANEL_TABS.map((tab) => (tab.label === 'Shelf' ? {...tab, count: 10} : tab));
const SHELF_TAB = SHELF_TABS.findIndex((tab) => tab.label === 'Shelf');
const SESSIONS_TAB = SHELF_TABS.findIndex((tab) => tab.label === 'Sessions');

type Kind = 'image' | 'doc' | 'video';
const FILES: {name: string; folder: string; size: string; kind: Kind; selected: boolean}[] = [
  {name: 'hero-final@2x.png', folder: '~/Desktop', size: '2.4 MB', kind: 'image', selected: true},
  {name: 'Brand guidelines v3.pdf', folder: '~/Downloads', size: '8.1 MB', kind: 'doc', selected: false},
  {name: 'onboarding-flow.mov', folder: '~/Movies', size: '41 MB', kind: 'video', selected: true},
];

const FOOTER_ICONS = [
  'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18zM9 9l6 6M15 9l-6 6',
  'M2.5 12S6 5.5 12 5.5 21.5 12 21.5 12 18 18.5 12 18.5 2.5 12 2.5 12zM12 9a3 3 0 1 0 0 6 3 3 0 0 0 0-6z',
  'M3 19V5h6l2 2.5h10V19z',
  'M21 3L3 10.5l7 3 3 7z M21 3l-11 10.5',
  'M12 15V3M8 6.5L12 3l4 3.5M7 10H5v11h14V10h-2',
  'M12 12v.01M8.5 15.5a5 5 0 0 1 0-7M15.5 8.5a5 5 0 0 1 0 7M5.5 18.5a9 9 0 0 1 0-13M18.5 5.5a9 9 0 0 1 0 13',
  'M6 3h12v18H6zM12 3v2M12 7v2M12 11v2M10.5 15h3v3h-3z',
  'M5.5 12h1M11.5 12h1M17.5 12h1',
];

const GLYPHS: Record<Kind, string> = {
  image: 'M7 11h10v7H7zM8 17l3-3 2 2 2-2 2 2',
  doc: 'M8 11h8M8 14h8M8 17h5',
  video: 'M7 11h7v6H7zM14 13l3-1.5v5L14 15',
};

const FileIcon: React.FC<{kind: Kind; size: number}> = ({kind, size}) => (
  <svg width={size} height={size} viewBox="0 0 24 24">
    <path d="M4 1.5h11l5 5v16H4z" fill="#f4f4f4" />
    <path d="M15 1.5l5 5h-5z" fill="#c9c9c9" />
    <path d={GLYPHS[kind]} stroke="#8d8d8d" strokeWidth={1.2} fill="none" strokeLinejoin="round" />
  </svg>
);

const Chip: React.FC<{label: string; count: number; active?: boolean}> = ({label, count, active}) => (
  <span style={{background: active ? '#2b2b2b' : undefined, borderRadius: 999, padding: '9px 24px', fontSize: 26, fontWeight: 600, color: active ? UI.text : '#c8c8c8'}}>
    {label} <span style={{color: UI.dim, marginLeft: 4}}>{count}</span>
  </span>
);

const ShelfFooter: React.FC<{pressed: boolean}> = ({pressed}) => (
  <div style={{position: 'absolute', top: FOOTER_TOP, left: 28, right: 40, height: 96, display: 'flex', alignItems: 'center'}}>
    <div style={{display: 'flex', alignItems: 'center', gap: 18, height: 96, padding: '0 28px 0 18px', borderRadius: 22, border: `3px solid ${UI.orange}`, background: '#2a1b0b'}}>
      <FileIcon kind="video" size={56} />
      <div>
        <div style={{fontSize: 27, fontWeight: 700, color: UI.orange}}>Drag 2 selected</div>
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

const ShelfView: React.FC<{pressed: boolean}> = ({pressed}) => (
  <>
    <div style={{position: 'absolute', top: CONTENT_TOP, left: 28, right: 40}}>
      <div style={{display: 'flex', alignItems: 'center', height: 52}}>
        <Chip label="Send to design" count={5} active />
        <Chip label="Invoices Dec" count={3} />
        <Chip label="Clipboard" count={2} />
        <span style={{fontSize: 34, color: '#ccc', marginLeft: 12}}>+</span>
      </div>
      <div style={{display: 'flex', fontSize: 24, color: UI.dim, margin: '12px 0 10px 12px'}}>
        Pinned · 5 files from 5 folders · 54.7 MB
        <span style={{marginLeft: 'auto', color: '#ccc', fontWeight: 600}}>Select All&nbsp;&nbsp;&nbsp;Clear</span>
      </div>
      {FILES.map((file, i) => (
        <SlideIn key={file.name} at={10 + i * 5} dx={-160 + i * 160}>
          <div style={{display: 'flex', alignItems: 'center', gap: 22, height: 92, padding: '0 24px', borderRadius: 18, background: file.selected ? '#10233f' : undefined}}>
            <FileIcon kind={file.kind} size={60} />
            <div style={{flex: 1}}>
              <div style={{fontSize: 28, fontWeight: 600}}>{file.name}</div>
              <div style={{fontSize: 23, color: UI.dim}}>{file.folder}</div>
            </div>
            <span style={{fontSize: 25, color: UI.dim}}>{file.size}</span>
          </div>
        </SlideIn>
      ))}
    </div>
    <div style={{position: 'absolute', top: FOOTER_TOP - 14, left: 28, right: 28, height: 2, background: '#222'}} />
    <ShelfFooter pressed={pressed} />
  </>
);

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
        <PixelSprite sprite={SPRITES.rabbitRun} size={60} />
        <div style={{flex: 1}}>
          <div style={{fontSize: 30, fontWeight: 700}}>webapp</div>
          <div style={{fontSize: 24, color: UI.dim}}>
            Claude Code · <span style={{color: UI.blue}}>Working</span> · now
          </div>
        </div>
        <Btn label="Open session" kind="deny" width={200} />
      </div>
      <div style={{display: 'flex', gap: 16, marginTop: 24, height: 104}}>
        {FILES.filter((file) => file.selected).map((file, i) => {
          const pop = spring({frame: frame - PICK_AT - 12 - i * 4, fps, config: {damping: 11}});
          return (
            <div key={file.name} style={{position: 'relative', width: 104, height: 104, borderRadius: 16, background: '#222', display: 'flex', alignItems: 'center', justifyContent: 'center', transform: `scale(${pop})`}}>
              <FileIcon kind={file.kind} size={66} />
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

export const Shelf: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const open = spring({frame, fps, config: {damping: 15}});
  const swap = interpolate(frame, [PICK_AT + 4, PICK_AT + 16], [0, 1], ease);
  const menuIn = interpolate(frame, [SEND_AT + 2, SEND_AT + 8], [0, 1], clamp);
  const menuOut = interpolate(frame, [PICK_AT + 3, PICK_AT + 8], [0, 1], clamp);
  const toSend = interpolate(frame, [26, SEND_AT - 4], [0, 1], ease);
  const toPick = interpolate(frame, [SEND_AT + 10, PICK_AT - 6], [0, 1], ease);
  const cursor =
    frame < SEND_AT + 10
      ? {x: interpolate(toSend, [0, 1], [1720, SEND.x]), y: interpolate(toSend, [0, 1], [960, SEND.y])}
      : {x: interpolate(toPick, [0, 1], [SEND.x, PICK.x]), y: interpolate(toPick, [0, 1], [SEND.y, PICK.y])};
  const pressing = (at: number) => frame >= at && frame < at + 6;
  const panelHeight = interpolate(swap, [0, 1], [PANEL.shelfHeight, PANEL.replyHeight]);
  const picked = frame >= PICK_AT + 6;

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
      <NotchDrop
        width={interpolate(open, [0, 1], [NOTCH_WIDTH, PANEL.width])}
        height={interpolate(open, [0, 1], [MENU_HEIGHT, panelHeight])}
      >
        <div style={{position: 'absolute', top: 0, left: 0, width: PANEL.width, opacity: open}}>
          <NotchHeader text="2 need you" />
          <Tabs tabs={SHELF_TABS} position={interpolate(swap, [0, 1], [SHELF_TAB, SESSIONS_TAB])} />
          <div style={{opacity: 1 - swap}}>
            <ShelfView pressed={frame >= SEND_AT} />
          </div>
          {swap > 0 ? (
            <div style={{opacity: swap}}>
              <ReplyView />
            </div>
          ) : null}
        </div>
      </NotchDrop>
      <AbsoluteFill style={{top: 750, left: 110, width: 1010}}>
        <Headline size={64} style={{textShadow: '0 2px 30px rgba(0,0,0,0.25)'}}>
          {picked ? (
            <Words key="send" text="Hand them to a chat or a session." delay={PICK_AT + 8} stagger={2} />
          ) : (
            <Words key="gather" text="Gather files from anywhere." delay={8} />
          )}
        </Headline>
        <Headline size={34} color="rgba(255,255,255,0.9)" style={{fontWeight: 500, marginTop: 18}}>
          {picked ? (
            <Words key="send" text="They wait in the message field until you hit Send." delay={PICK_AT + 18} stagger={2} />
          ) : (
            <Words key="gather" text="Drag them out together, zip, AirDrop or Send to." delay={20} stagger={2} />
          )}
        </Headline>
      </AbsoluteFill>
      {menuIn > 0 && menuOut < 1 ? <SendMenu show={menuIn * (1 - menuOut)} hovered={frame >= PICK_AT - 10} /> : null}
      <Ripple x={SEND.x} y={SEND.y} at={SEND_AT} />
      <Ripple x={PICK.x} y={PICK.y} at={PICK_AT} />
      {frame > 22 && frame < PICK_AT + 20 ? (
        <Cursor x={cursor.x - 4} y={cursor.y - 4} pressed={pressing(SEND_AT) || pressing(PICK_AT)} />
      ) : null}
    </AbsoluteFill>
  );
};
