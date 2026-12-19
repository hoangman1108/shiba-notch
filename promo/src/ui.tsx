import {
  AbsoluteFill,
  Easing,
  interpolate,
  random,
  spring,
  useCurrentFrame,
  useVideoConfig,
} from 'remotion';
import {COLORS, FONT, OVERLAP} from './theme';

const clamp = {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'} as const;

export const SceneShell: React.FC<{
  duration: number;
  enter: boolean;
  origin: [number, number];
  children: React.ReactNode;
}> = ({duration, enter, origin, children}) => {
  const frame = useCurrentFrame();
  const reveal = enter
    ? interpolate(frame, [0, OVERLAP], [0, 1], {...clamp, easing: Easing.out(Easing.cubic)})
    : 1;
  const exit = interpolate(frame, [duration - 2, duration + OVERLAP], [0, 1], clamp);
  const scale = (1 + (1 - reveal) * 0.08) * (1 - exit * 0.06);
  return (
    <AbsoluteFill
      style={{
        clipPath: reveal < 1 ? `circle(${reveal * 130}% at ${origin[0]}% ${origin[1]}%)` : undefined,
        transform: `scale(${scale})`,
        filter: exit > 0 ? `brightness(${1 - exit * 0.5})` : undefined,
      }}
    >
      {children}
    </AbsoluteFill>
  );
};

export const Rise: React.FC<{delay?: number; children: React.ReactNode; style?: React.CSSProperties}> = ({
  delay = 0,
  children,
  style,
}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const t = spring({frame: frame - delay, fps, config: {damping: 200}, durationInFrames: 22});
  return (
    <div style={{...style, opacity: t, transform: `translateY(${(1 - t) * 28}px)`}}>{children}</div>
  );
};

export const Headline: React.FC<{
  children: React.ReactNode;
  size?: number;
  color?: string;
  style?: React.CSSProperties;
}> = ({children, size = 76, color = COLORS.text, style}) => (
  <div
    style={{
      fontFamily: FONT,
      fontWeight: 700,
      fontSize: size,
      letterSpacing: -size * 0.025,
      lineHeight: 1.08,
      color,
      ...style,
    }}
  >
    {children}
  </div>
);

export const Words: React.FC<{text: string; delay?: number; stagger?: number}> = ({
  text,
  delay = 0,
  stagger = 3,
}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return (
    <>
      {text.split(' ').map((word, i) => {
        const t = spring({frame: frame - delay - i * stagger, fps, config: {damping: 14, mass: 0.7}});
        return (
          <span
            key={`${word}-${i}`}
            style={{
              display: 'inline-block',
              marginRight: '0.25em',
              opacity: Math.min(t * 1.4, 1),
              transform: `translateY(${(1 - t) * 0.5}em) rotate(${(1 - t) * 6}deg)`,
              filter: `blur(${Math.max(0, 1 - t) * 10}px)`,
            }}
          >
            {word}
          </span>
        );
      })}
    </>
  );
};

export type CaptionEntry = {from: number; title: string; detail: string; box?: CaptionBox};
export type CaptionBox = {top: number; left: number; width: number};

/** Shows the latest entry whose `from` has passed. An entry's own `box` wins over the shared one. */
export const Captions: React.FC<{entries: CaptionEntry[]; box: CaptionBox; size?: number}> = ({
  entries,
  box,
  size = 64,
}) => {
  const frame = useCurrentFrame();
  const entry = entries.filter(({from}) => frame >= from).at(-1);
  if (!entry) return null;
  const {title, detail, from} = entry;
  return (
    <AbsoluteFill style={entry.box ?? box}>
      <Headline size={size} style={{textShadow: '0 2px 30px rgba(0,0,0,0.25)'}}>
        <Words key={title} text={title} delay={from + 4} stagger={2} />
      </Headline>
      <Headline size={34} color="rgba(255,255,255,0.9)" style={{fontWeight: 500, marginTop: 18}}>
        <Words key={detail} text={detail} delay={from + 14} stagger={2} />
      </Headline>
    </AbsoluteFill>
  );
};

export const PixelDust: React.FC<{count?: number; color?: string; seed?: string}> = ({
  count = 40,
  color = COLORS.shiba,
  seed = 'dust',
}) => {
  const frame = useCurrentFrame();
  const {width, height} = useVideoConfig();
  return (
    <AbsoluteFill style={{pointerEvents: 'none'}}>
      {Array.from({length: count}, (_, i) => {
        const size = 4 + Math.floor(random(`${seed}s${i}`) * 3) * 4;
        const speed = 0.4 + random(`${seed}v${i}`) * 1.2;
        const x = random(`${seed}x${i}`) * width + Math.sin(frame / 40 + i) * 20;
        const y = (random(`${seed}y${i}`) * height - frame * speed + height * 2) % (height + 40);
        const twinkle = 0.25 + 0.5 * (0.5 + 0.5 * Math.sin(frame / 9 + i * 1.7));
        return (
          <div
            key={i}
            style={{position: 'absolute', left: x, top: y, width: size, height: size, background: color, opacity: twinkle * 0.5}}
          />
        );
      })}
    </AbsoluteFill>
  );
};

export const Confetti: React.FC<{x: number; y: number; at: number; count?: number}> = ({
  x,
  y,
  at,
  count = 28,
}) => {
  const frame = useCurrentFrame();
  const t = frame - at;
  if (t < 0 || t > 45) return null;
  const colors = ['#7fd18b', COLORS.shiba, '#f48fa2', '#8fd0ff', '#f8d878'];
  return (
    <>
      {Array.from({length: count}, (_, i) => {
        const angle = random(`ca${i}`) * Math.PI * 2;
        const speed = 6 + random(`cs${i}`) * 12;
        const px = x + Math.cos(angle) * speed * t;
        const py = y + Math.sin(angle) * speed * t + 0.45 * t * t;
        const size = 8 + Math.floor(random(`cz${i}`) * 3) * 4;
        return (
          <div
            key={i}
            style={{
              position: 'absolute',
              left: px,
              top: py,
              width: size,
              height: size,
              background: colors[i % colors.length],
              opacity: 1 - t / 45,
              transform: `rotate(${t * 12 * (i % 2 ? 1 : -1)}deg)`,
            }}
          />
        );
      })}
    </>
  );
};

export const Ripple: React.FC<{x: number; y: number; at: number}> = ({x, y, at}) => {
  const frame = useCurrentFrame();
  const t = interpolate(frame - at, [0, 18], [0, 1], clamp);
  if (frame < at || t >= 1) return null;
  const r = 20 + t * 110;
  return (
    <div
      style={{
        position: 'absolute',
        left: x - r,
        top: y - r,
        width: r * 2,
        height: r * 2,
        borderRadius: '50%',
        border: `${6 * (1 - t)}px solid rgba(255,255,255,${1 - t})`,
      }}
    />
  );
};

export const Sparkles: React.FC<{x: number; y: number; spread: number; from: number}> = ({
  x,
  y,
  spread,
  from,
}) => {
  const frame = useCurrentFrame();
  return (
    <>
      {Array.from({length: 7}, (_, i) => {
        const local = frame - from - i * 5;
        if (local < 0) return null;
        const phase = (local % 36) / 36;
        const scale = Math.sin(phase * Math.PI);
        const sx = x + (random(`spx${i}`) - 0.5) * spread;
        const sy = y + (random(`spy${i}`) - 0.5) * spread * 0.8;
        return (
          <svg
            key={i}
            width={36}
            height={36}
            viewBox="0 0 9 9"
            shapeRendering="crispEdges"
            style={{position: 'absolute', left: sx, top: sy, transform: `scale(${scale})`}}
          >
            <rect x={4} y={0} width={1} height={9} fill="#fff6d6" />
            <rect x={0} y={4} width={9} height={1} fill="#fff6d6" />
            <rect x={3} y={3} width={3} height={3} fill="#fff6d6" />
          </svg>
        );
      })}
    </>
  );
};

export const Cursor: React.FC<{x: number; y: number; pressed: boolean}> = ({x, y, pressed}) => (
  <svg
    width={44}
    height={60}
    viewBox="0 0 22 30"
    style={{
      position: 'absolute',
      left: x,
      top: y,
      transform: `scale(${pressed ? 0.88 : 1})`,
      transformOrigin: '2px 2px',
      filter: 'drop-shadow(0 4px 6px rgba(0,0,0,0.35))',
    }}
  >
    <path d="M2 2 L2 24 L8 18.5 L12 27.5 L15.5 26 L11.6 17.2 L19.5 17 Z" fill="#000" stroke="#fff" strokeWidth={1.6} strokeLinejoin="round" />
  </svg>
);
