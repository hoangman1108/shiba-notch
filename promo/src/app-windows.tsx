import {useCurrentFrame} from 'remotion';
import {FONT, MONO} from './theme';

const WINDOW = {left: 660, top: 400, width: 1180, height: 570};

const AppWindow: React.FC<{
  title: string;
  dark?: boolean;
  style?: React.CSSProperties;
  children: React.ReactNode;
}> = ({title, dark = false, style, children}) => (
  <div style={{position: 'absolute', ...WINDOW, borderRadius: 28, overflow: 'hidden', background: dark ? '#17161b' : '#fdfbf7', color: dark ? '#ececec' : '#26221f', boxShadow: '0 30px 80px rgba(30,8,50,0.45), 0 0 0 1px rgba(0,0,0,0.12)', fontFamily: FONT, ...style}}>
    <div style={{height: 74, display: 'flex', alignItems: 'center', gap: 14, padding: '0 30px', background: dark ? '#232129' : '#f0ebe3'}}>
      {['#ff5f57', '#febc2e', '#28c840'].map((color) => (
        <span key={color} style={{width: 22, height: 22, borderRadius: 999, background: color}} />
      ))}
      <span style={{marginLeft: 18, fontSize: 26, fontWeight: 600, opacity: 0.75}}>{title}</span>
    </div>
    {children}
  </div>
);

const Caret: React.FC<{steady: boolean}> = ({steady}) => {
  const frame = useCurrentFrame();
  return <span style={{display: 'inline-block', width: 4, height: 40, marginLeft: 3, verticalAlign: 'middle', background: '#e08a2e', opacity: steady || frame % 20 < 11 ? 1 : 0}} />;
};

export const DRAFT =
  'Dark mode lands on the settings page. It follows your Mac, so there is nothing to turn on. Old accounts get it too.';

export const NotesWindow: React.FC<{draft: string; typing: boolean}> = ({draft, typing}) => (
  <AppWindow title="Release notes">
    <div style={{padding: '40px 64px', fontSize: 34, lineHeight: 1.55}}>
      <div style={{fontSize: 52, fontWeight: 700, lineHeight: 1.2, marginBottom: 22}}>What ships on Thursday</div>
      <div style={{marginBottom: 20, opacity: 0.8}}>Invoices load faster and export as one file.</div>
      <div>
        {draft}
        <Caret steady={typing} />
      </div>
    </div>
  </AppWindow>
);

const LINES: {mark: string; color: string; text: string; detail?: string}[] = [
  {mark: '›', color: '#9a9a9a', text: 'Add dark mode to the settings page'},
  {mark: '●', color: '#4cc35a', text: 'Write ThemeToggle.tsx', detail: '+64'},
  {mark: '●', color: '#4cc35a', text: 'Edit colors.ts', detail: '+41 −9'},
  {mark: '●', color: '#4cc35a', text: 'pnpm test', detail: '214 passed'},
  {mark: '●', color: '#f2f2f2', text: 'Dark mode is in. All 214 tests pass.'},
];

export const TerminalWindow: React.FC<{style?: React.CSSProperties}> = ({style}) => (
  <AppWindow title="webapp — claude" dark style={style}>
    <div style={{padding: '36px 48px', fontFamily: MONO, fontSize: 31}}>
      {LINES.map(({mark, color, text, detail}) => (
        <div key={text} style={{display: 'flex', gap: 22, height: 64, whiteSpace: 'nowrap'}}>
          <span style={{color}}>{mark}</span>
          {text}
          <span style={{color: '#8b8b95'}}>{detail}</span>
        </div>
      ))}
      <div style={{marginTop: 22, padding: '18px 24px', borderRadius: 14, border: '2px solid #45424f', color: '#8b8b95'}}>
        › <Caret steady={false} />
      </div>
    </div>
  </AppWindow>
);
