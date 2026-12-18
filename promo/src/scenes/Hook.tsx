import {AbsoluteFill, interpolate, useCurrentFrame} from 'remotion';
import {COLORS} from '../theme';
import {Headline, PixelDust, Words} from '../ui';
import {VoxelShiba} from '../VoxelShiba';

export const Hook: React.FC = () => {
  const frame = useCurrentFrame();
  const glow = interpolate(frame, [0, 90], [0, 1], {extrapolateRight: 'clamp'});
  return (
    <AbsoluteFill
      style={{background: `radial-gradient(circle at 28% 50%, rgba(242,164,78,${0.22 * glow}) 0%, ${COLORS.ink} 55%)`}}
    >
      <PixelDust count={36} seed="hook" />
      <AbsoluteFill style={{left: 0, width: 960}}>
        <VoxelShiba width={960} height={1080} assemble spin={1} />
      </AbsoluteFill>
      <AbsoluteFill style={{left: 880, width: 1000, justifyContent: 'center'}}>
        <Headline size={76} style={{whiteSpace: 'nowrap'}}>
          <Words text="Your Claude Code sessions," delay={50} />
        </Headline>
        <Headline size={76} color={COLORS.shiba}>
          <Words text="living in the notch." delay={66} />
        </Headline>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
