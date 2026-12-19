import {FONT} from './theme';

export type FileKind = 'image' | 'doc' | 'video' | 'folder';

const ASPECT: Record<FileKind, number> = {image: 1.35, doc: 0.78, video: 1.5, folder: 1.22};

const ART: Record<FileKind, React.ReactNode> = {
  image: (
    <>
      <rect width={135} height={100} fill="#f6b26b" />
      <circle cx={96} cy={36} r={15} fill="#fff1cf" />
      <path d="M0 74L36 40l28 26 18-14 53 44v4H0z" fill="#b8607a" />
      <path d="M0 88l30-18 34 16 30-12 41 18v8H0z" fill="#5d3f86" />
    </>
  ),
  doc: (
    <>
      <rect width={78} height={100} fill="#17263f" />
      <path d="M8 13h34M8 21h24" stroke="#f5f2ee" strokeWidth={4} />
      <circle cx={24} cy={48} r={13} fill="#f2a44e" />
      <circle cx={42} cy={48} r={13} fill="#e0857a" />
      <circle cx={58} cy={48} r={13} fill="#a879c9" />
      <path d="M8 74h62M8 81h62M8 88h40" stroke="#7288ac" strokeWidth={2.5} />
      <path d="M62 0l16 16H62z" fill="#dfe5ef" />
    </>
  ),
  video: (
    <>
      <rect width={150} height={100} fill="#20202a" />
      <rect x={52} y={10} width={46} height={80} rx={8} fill="#8fd0ff" />
      <path d="M60 24h30M60 33h20" stroke="#24516e" strokeWidth={4} />
      <circle cx={75} cy={56} r={17} fill="rgba(0,0,0,0.6)" />
      <path d="M70 47l15 9-15 9z" fill="#fff" />
    </>
  ),
  folder: (
    <>
      <path d="M0 14q0-8 8-8h34l10 11h62q8 0 8 8v60H0z" fill="#3a9fd8" />
      <rect y={27} width={122} height={67} rx={8} fill="#62bff0" />
    </>
  ),
};

export const FileThumb: React.FC<{kind: FileKind; size: number; style?: React.CSSProperties}> = ({kind, size, style}) => {
  const aspect = ASPECT[kind];
  const width = aspect > 1 ? size : size * aspect;
  return (
    <svg
      width={width}
      height={width / aspect}
      viewBox={`0 0 ${aspect * 100} 100`}
      style={{display: 'block', borderRadius: size * 0.05, boxShadow: kind === 'folder' ? undefined : `0 ${size * 0.03}px ${size * 0.1}px rgba(0,0,0,0.45)`, ...style}}
    >
      {ART[kind]}
    </svg>
  );
};

export type FinderFile = {name: string; kind: FileKind};
type Rect = {left: number; top: number; width: number; height: number};

export const FINDER: Rect = {left: 660, top: 500, width: 1180, height: 470};
const SIDEBAR = {width: 270, top: 92, item: 56, names: ['Recents', 'Desktop', 'Documents', 'Downloads', 'Movies']};
const THUMB = 150;

export const fileCenter = (column: number) => ({
  x: FINDER.left + SIDEBAR.width + 160 + column * 290,
  y: FINDER.top + 195,
});

export const sidebarCenter = (name: string) => ({
  x: FINDER.left + 120,
  y: FINDER.top + SIDEBAR.top + (SIDEBAR.names.indexOf(name) + 0.5) * SIDEBAR.item,
});

const SidebarRow: React.FC<{name: string; active: boolean}> = ({name, active}) => (
  <div style={{height: SIDEBAR.item, display: 'flex', alignItems: 'center', gap: 16, margin: '0 16px', padding: '0 16px', borderRadius: 12, background: active ? 'rgba(255,255,255,0.12)' : undefined, fontSize: 26, fontWeight: 500}}>
    <span style={{width: 24, height: 20, boxSizing: 'border-box', border: '3px solid #2f8fff', borderRadius: 6}} />
    {name}
  </div>
);

export const Finder: React.FC<{
  folder: string;
  files: FinderFile[];
  selected: string[];
  style?: React.CSSProperties;
}> = ({folder, files, selected, style}) => (
  <div style={{position: 'absolute', ...FINDER, borderRadius: 28, overflow: 'hidden', background: '#1d1c20', boxShadow: '0 30px 80px rgba(30,8,50,0.5), 0 0 0 1px rgba(255,255,255,0.14)', fontFamily: FONT, color: '#f2f2f2', ...style}}>
    <div style={{position: 'absolute', inset: 0, right: 'auto', width: SIDEBAR.width, background: '#28262c'}}>
      <div style={{display: 'flex', gap: 14, padding: '32px 30px'}}>
        {['#ff5f57', '#febc2e', '#28c840'].map((color) => (
          <span key={color} style={{width: 22, height: 22, borderRadius: 999, background: color}} />
        ))}
      </div>
      <div style={{position: 'absolute', top: SIDEBAR.top, left: 0, right: 0}}>
        {SIDEBAR.names.map((name) => (
          <SidebarRow key={name} name={name} active={name === folder} />
        ))}
      </div>
    </div>
    <div style={{position: 'absolute', left: SIDEBAR.width + 34, top: 26, fontSize: 30, fontWeight: 700}}>{folder}</div>
    {files.map((file, i) => {
      const active = selected.includes(file.name);
      const center = fileCenter(i);
      return (
        <div key={file.name} style={{position: 'absolute', left: center.x - FINDER.left - 140, top: center.y - FINDER.top - 95, width: 280, display: 'flex', flexDirection: 'column', alignItems: 'center'}}>
          <div style={{width: 190, height: 190, borderRadius: 18, background: active ? 'rgba(255,255,255,0.14)' : undefined, display: 'flex', alignItems: 'center', justifyContent: 'center'}}>
            <FileThumb kind={file.kind} size={THUMB} />
          </div>
          <span style={{marginTop: 12, padding: '3px 12px', borderRadius: 8, background: active ? '#2f6fe0' : undefined, fontSize: 23, fontWeight: 500, whiteSpace: 'nowrap'}}>{file.name}</span>
        </div>
      );
    })}
  </div>
);
