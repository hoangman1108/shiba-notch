import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {PixelSprite} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {COLORS, MONO} from '../theme';
import {Headline, PixelDust, Rise, Words} from '../ui';
import {VoxelShiba} from '../VoxelShiba';

const URL = 'github.com/thuhoangle/shiba-notch';

export const Outro: React.FC = () => {
  const frame = useCurrentFrame();
  const runX = interpolate(frame, [0, 135], [-160, 1960]);
  const typed = Math.max(0, Math.min(URL.length, Math.floor((frame - 30) * 1.4)));
  const caret = frame % 16 < 8 && typed < URL.length + 1;
  const shine = interpolate(frame, [40, 80], [-30, 130], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});

  return (
    <AbsoluteFill style={{background: `radial-gradient(circle at 28% 50%, rgba(242,164,78,0.2) 0%, ${COLORS.ink} 55%)`}}>
      <PixelDust count={40} seed="outro" />
      <AbsoluteFill style={{left: 60, width: 820}}>
        <VoxelShiba width={820} height={1080} assemble spin={0.6} />
      </AbsoluteFill>
      <AbsoluteFill style={{left: 900, width: 960, justifyContent: 'center'}}>
        <Rise delay={6}>
        <Headline
          size={128}
          style={{
            backgroundImage: `linear-gradient(100deg, ${COLORS.text} ${shine - 15}%, #ffd59e ${shine}%, ${COLORS.text} ${shine + 15}%)`,
            WebkitBackgroundClip: 'text',
            color: 'transparent',
          }}
        >
          ShibaNotch
        </Headline>
        </Rise>
        <Headline size={44} color={COLORS.muted} style={{fontWeight: 500, marginTop: 20}}>
          <Words text="Approve, answer and check in on every agent without leaving your app." delay={18} stagger={1} />
        </Headline>
        <div style={{marginTop: 56, fontFamily: MONO, fontSize: 38, color: COLORS.shiba, height: 48}}>
          {URL.slice(0, typed)}
          <span style={{opacity: caret ? 1 : 0}}>▍</span>
        </div>
        <Rise delay={60}>
          <Headline size={30} color={COLORS.muted} style={{fontWeight: 500, marginTop: 18}}>
            Open source · MIT · macOS 26+
          </Headline>
        </Rise>
      </AbsoluteFill>
      <div style={{position: 'absolute', left: runX, bottom: 70}}>
        <PixelSprite sprite={SPRITES.dachshundRun} size={160} />
      </div>
    </AbsoluteFill>
  );
};
