import {AbsoluteFill, Sequence} from 'remotion';
import {Hook} from './scenes/Hook';
import {FONT} from './theme';

export const Poster: React.FC = () => (
  <AbsoluteFill>
    <Sequence from={-110}>
      <Hook />
    </Sequence>
    <div
      style={{
        position: 'absolute',
        right: 80,
        bottom: 70,
        display: 'flex',
        alignItems: 'center',
        gap: 22,
        padding: '18px 34px 18px 20px',
        borderRadius: 999,
        background: 'rgba(255,255,255,0.12)',
        border: '2px solid rgba(255,255,255,0.25)',
        fontFamily: FONT,
        fontSize: 36,
        fontWeight: 600,
        color: 'white',
      }}
    >
      <svg width={64} height={64} viewBox="0 0 64 64">
        <circle cx={32} cy={32} r={32} fill="#f2a44e" />
        <path d="M26 20 L46 32 L26 44 Z" fill="#0b0b0f" />
      </svg>
      Watch the 55-second tour
    </div>
  </AbsoluteFill>
);
