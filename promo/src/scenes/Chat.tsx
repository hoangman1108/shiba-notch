import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {Btn, Ring, Spinner, UI} from '../notch-ui';
import {COLORS, FONT, MONO, WALLPAPER} from '../theme';
import {Cursor, Headline, Ripple, Rise, Words} from '../ui';

const MODES = [
  {name: 'Chat', line: 'Quick answers. Empty folder, tools off.'},
  {name: 'Ask', line: 'Reads a project you pick. Changes nothing.'},
  {name: 'Code', line: 'A full Claude Code session. Each edit waits for your OK.'},
];
const MODE_STARTS = [0, 60, 100];
const CARD_HEIGHT = 128;
const VIEW = {left: 860, top: 160, width: 960, height: 760};
const FLIP = [92, 108];
const PRESS_AT = 145;
const ALLOW = {x: VIEW.left + VIEW.width - 30 - 24 - 70, y: VIEW.top + 410 + 162 + 24};

const ANSWER: [string, '' | 'b' | 'm'][] = [
  ['Use', ''], ['an', ''], ['actor', 'b'], ['when', ''], ['the', ''], ['state', ''], ['is', ''],
  ['touched', ''], ['from', ''], ['async', ''], ['code:', ''], ['callers', ''], ['await', 'm'],
  ['and', ''], ['the', ''], ['compiler', ''], ['checks', ''], ['every', ''], ['access,', ''],
  ['so', ''], ['a', ''], ['forgotten', ''], ['lock', ''], ["can't", ''], ['compile.', ''],
  ['Keep', ''], ['a', ''], ['class', ''], ['with', ''], ['a', ''], ['Mutex', 'm'], ['when', ''],
  ['callers', ''], ['are', ''], ['synchronous', ''], ['or', ''], ['the', ''], ['critical', ''],
  ['section', ''], ['is', ''], ['tiny.', ''],
];

const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

const Frame: React.FC<{children: React.ReactNode}> = ({children}) => (
  <div
    style={{
      position: 'relative',
      width: VIEW.width,
      height: VIEW.height,
      background: UI.bg,
      borderRadius: 40,
      overflow: 'hidden',
      boxShadow: '0 40px 100px rgba(40,10,60,0.45)',
      fontFamily: FONT,
      color: UI.text,
    }}
  >
    <div style={{position: 'absolute', top: 22, left: 36, right: 36, display: 'flex', fontSize: 28, color: '#ddd'}}>
      <span style={{fontWeight: 600}}>‹&nbsp; Chat</span>
      <span style={{marginLeft: 'auto', letterSpacing: 26, color: '#aaa'}}>⌨︎✎⌫</span>
    </div>
    {children}
  </div>
);

const at = (top: number, style: React.CSSProperties = {}): React.CSSProperties => ({
  position: 'absolute',
  top,
  left: 36,
  right: 36,
  ...style,
});

const Title: React.FC<{title: string; meta: React.ReactNode}> = ({title, meta}) => (
  <>
    <div style={at(78, {fontSize: 34, fontWeight: 700, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis'})}>
      {title}
    </div>
    <div style={at(124, {fontSize: 26, color: UI.dim})}>{meta}</div>
  </>
);

const Bubble: React.FC<{text: string; show: number}> = ({text, show}) => (
  <div style={at(178, {display: 'flex', justifyContent: 'flex-end', opacity: show, transform: `translateY(${(1 - show) * 20}px)`})}>
    <span style={{background: '#2a2a2a', borderRadius: 999, padding: '10px 24px', fontSize: 26}}>{text}</span>
  </div>
);

const Input: React.FC<{placeholder: string; action: string}> = ({placeholder, action}) => (
  <div
    style={{
      position: 'absolute',
      left: 30,
      right: 30,
      top: VIEW.height - 100,
      height: 70,
      background: UI.field,
      borderRadius: 18,
      display: 'flex',
      alignItems: 'center',
      padding: '0 10px 0 26px',
      fontSize: 27,
      color: UI.dim,
    }}
  >
    {placeholder}
    <span style={{marginLeft: 'auto'}}>
      <Btn label={action} kind="deny" width={124} />
    </span>
  </div>
);

const ChatPanel: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const bubble = spring({frame: frame - 6, fps, config: {damping: 14}});
  const words = Math.floor(interpolate(frame, [16, 58], [0, ANSWER.length], clamp));
  return (
    <Frame>
      <Title title="When should I reach for a Swift actor instead of a class with a lock?" meta="Claude · Sonnet · now" />
      <Bubble text="When should I reach for a Swift actor instead of a class with a lock?" show={bubble} />
      <div style={at(272, {fontSize: 28, lineHeight: 1.5})}>
        {ANSWER.slice(0, words).map(([word, style], i) => (
          <span key={i}>
            {i === 25 ? <div style={{height: 18}} /> : null}
            <span style={{fontWeight: style === 'b' ? 700 : 400, fontFamily: style === 'm' ? MONO : FONT}}>{word}</span>{' '}
          </span>
        ))}
        {words < ANSWER.length ? <span style={{color: UI.orange}}>▍</span> : null}
      </div>
      {words >= ANSWER.length ? <div style={at(580, {fontSize: 26, fontWeight: 600, color: '#ccc'})}>⎘ Copy</div> : null}
      <Input placeholder="Message Claude" action="Send" />
    </Frame>
  );
};

const CodePanel: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const allowed = spring({frame: frame - PRESS_AT - 4, fps, config: {damping: 16}});
  const flash = interpolate(frame, [PRESS_AT, PRESS_AT + 3, PRESS_AT + 12], [0, 1, 0], clamp);
  const seconds = Math.max(0, frame - 108) / 30;
  const done = frame >= PRESS_AT + 4;
  return (
    <Frame>
      <Title
        title="Cap the retry backoff at 30 seconds"
        meta={<>Code · api · Claude · Default · <span style={{color: UI.blue}}>Answering</span></>}
      />
      <Bubble text="Cap the retry backoff at 30 seconds" show={1} />
      <div style={at(262, {fontSize: 28, lineHeight: 1.4})}>
        The retry delay doubles after each failure. I'll cap it at 30 s and add a test for the cap.
      </div>
      <div style={at(352, {display: 'flex', alignItems: 'center', gap: 14, fontSize: 28, fontWeight: 600})}>
        <Spinner color={done ? UI.blue : UI.yellow} />
        <span style={{color: done ? UI.blue : UI.yellow}}>{done ? 'Editing retry.ts' : 'Edit is waiting for your OK'}</span>
        <span style={{marginLeft: 'auto'}}>
          <Btn label="■  Stop" kind="deny" width={130} />
        </span>
      </div>
      <div
        style={{
          position: 'absolute',
          top: 410,
          left: 30,
          right: 30,
          height: 230,
          background: UI.card,
          border: '2px solid #2a2a2a',
          borderRadius: 24,
          opacity: 1 - allowed,
          transform: `scale(${1 - allowed * 0.08})`,
        }}
      >
        <div style={{position: 'absolute', top: 18, left: 22, right: 22, display: 'flex', alignItems: 'center', gap: 16}}>
          <div style={{width: 56, height: 56, borderRadius: 14, background: '#262626', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 28}}>
            ✎
          </div>
          <div style={{fontSize: 28, fontWeight: 700}}>
            api<div style={{fontFamily: MONO, fontSize: 22, color: UI.dim, fontWeight: 400}}>Edit</div>
          </div>
          <span style={{marginLeft: 'auto'}}>
            <Ring value={99 - Math.floor(seconds)} progress={1 - seconds / 100} size={56} />
          </span>
        </div>
        <div style={{position: 'absolute', top: 92, left: 22, right: 22, height: 56, background: UI.field, borderRadius: 12, display: 'flex', alignItems: 'center', padding: '0 20px', fontFamily: MONO, fontSize: 26}}>
          Edit retry.ts
        </div>
        <div style={{position: 'absolute', top: 162, right: 24, display: 'flex', gap: 14, alignItems: 'center'}}>
          <span style={{fontSize: 24, color: UI.dim, marginRight: 8}}>Deny with note…</span>
          <Btn label="Deny" kind="deny" width={140} />
          <Btn label="Allow" kind="allow" width={140} flash={flash} />
        </div>
      </div>
      <Input placeholder="Message Claude about api" action="Queue" />
    </Frame>
  );
};

export const Chat: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const mode = MODE_STARTS.filter((start) => frame >= start).length - 1;
  const highlight = interpolate(frame, [56, 64, 96, 104], [0, 1, 1, 2], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const flip = interpolate(frame, FLIP, [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const showCode = flip >= 0.5;
  const rotate = showCode ? (1 - flip) * 90 : flip * -90;
  const enter = spring({frame: frame - 2, fps, config: {damping: 14}});
  const move = interpolate(frame, [112, PRESS_AT - 3], [0, 1], {...clamp, easing: Easing.inOut(Easing.cubic)});
  const toast = spring({frame: frame - PRESS_AT - 4, fps, config: {damping: 10}});

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <div style={{position: 'absolute', left: 110, top: 150, width: 700}}>
        <Headline size={68}>
          <Words text="Ask Claude or Codex, right from the notch." delay={4} />
        </Headline>
        <div style={{position: 'relative', marginTop: 56}}>
          <div
            style={{
              position: 'absolute',
              top: highlight * CARD_HEIGHT,
              width: 700,
              height: CARD_HEIGHT - 16,
              borderRadius: 24,
              background: 'rgba(0,0,0,0.78)',
              boxShadow: '0 16px 40px rgba(40,10,60,0.3)',
            }}
          />
          {MODES.map((m, i) => (
            <Rise key={m.name} delay={14 + i * 5}>
              <div style={{position: 'relative', height: CARD_HEIGHT, padding: '20px 30px', fontFamily: FONT, opacity: i === mode ? 1 : 0.6}}>
                <div style={{fontSize: 38, fontWeight: 700, color: i === mode ? COLORS.shiba : 'white'}}>{m.name}</div>
                <div style={{fontSize: 26, fontWeight: 500, color: 'rgba(255,255,255,0.9)', marginTop: 6}}>{m.line}</div>
              </div>
            </Rise>
          ))}
        </div>
        <Rise delay={150}>
          <Headline size={30} color="rgba(255,255,255,0.9)" style={{fontWeight: 500, marginTop: 18, paddingLeft: 30}}>
            Continue any chat in Terminal.
          </Headline>
        </Rise>
      </div>
      <div style={{position: 'absolute', left: VIEW.left, top: VIEW.top + (1 - enter) * 80, opacity: enter, perspective: 2200}}>
        <div style={{transform: `rotateY(${rotate}deg)`}}>{showCode ? <CodePanel /> : <ChatPanel />}</div>
      </div>
      <Ripple x={ALLOW.x} y={ALLOW.y} at={PRESS_AT} />
      <div
        style={{
          position: 'absolute',
          left: VIEW.left + VIEW.width / 2,
          top: VIEW.top + VIEW.height + 24,
          transform: `translateX(-50%) scale(${0.6 + toast * 0.4})`,
          opacity: Math.min(toast * 1.5, 1),
          background: 'rgba(0,0,0,0.85)',
          borderRadius: 999,
          padding: '12px 30px',
          fontFamily: FONT,
          fontSize: 30,
          fontWeight: 600,
          color: COLORS.text,
          whiteSpace: 'nowrap',
        }}
      >
        <span style={{color: '#7fd18b'}}>✓ Allowed</span>&nbsp;&nbsp;Edit retry.ts
      </div>
      {frame > 108 && frame < PRESS_AT + 20 ? (
        <Cursor
          x={interpolate(move, [0, 1], [1700, ALLOW.x - 4])}
          y={interpolate(move, [0, 1], [1040, ALLOW.y - 4])}
          pressed={frame >= PRESS_AT && frame < PRESS_AT + 6}
        />
      ) : null}
    </AbsoluteFill>
  );
};
