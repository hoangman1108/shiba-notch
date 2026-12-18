import {AbsoluteFill, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {PixelSprite, type SpriteData} from '../PixelSprite';
import {SPRITES} from '../sprites';
import {BEAT, COLORS, FONT} from '../theme';
import {Headline, PixelDust, Words} from '../ui';

const CAST: {sprite: SpriteData; label: string; color: string}[] = [
  {sprite: SPRITES.rabbitRun, label: 'Working', color: '#7fb0ff'},
  {sprite: SPRITES.catPlead, label: 'Waiting for approval', color: '#f5a04a'},
  {sprite: SPRITES.shibaAsk, label: 'Needs input', color: '#f3dc4a'},
  {sprite: SPRITES.otterSleep, label: 'Idle', color: COLORS.muted},
];

export const Cast: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  return (
    <AbsoluteFill style={{background: COLORS.ink, alignItems: 'center', justifyContent: 'center'}}>
      <PixelDust count={24} seed="cast" />
      <Headline size={76} style={{textAlign: 'center'}}>
        <Words text="Read the notch from across the desk." delay={2} />
      </Headline>
      <div style={{display: 'flex', gap: 40, marginTop: 90}}>
        {CAST.map((member, i) => {
          const pop = spring({frame: frame - 10 - i * 6, fps, config: {damping: 9}});
          const idle = member.label === 'Idle';
          const beatPhase = ((frame + i * 4) % BEAT) / BEAT;
          const hop = frame > 40 && !idle ? Math.sin(beatPhase * Math.PI) * 22 : 0;
          return (
            <div
              key={member.label}
              style={{
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                width: 360,
                transform: `translateY(${(1 - pop) * 80}px) scale(${pop})`,
                opacity: Math.min(pop * 1.5, 1),
              }}
            >
              <div style={{transform: `translateY(${-hop}px)`}}>
                <PixelSprite sprite={member.sprite} size={200} />
              </div>
              <div
                style={{
                  width: 150 - hop * 2,
                  height: 14,
                  borderRadius: '50%',
                  background: 'rgba(255,255,255,0.08)',
                  marginTop: 6,
                }}
              />
              <div style={{fontFamily: FONT, fontSize: 36, fontWeight: 600, color: member.color, marginTop: 22, whiteSpace: 'nowrap'}}>
                {member.label}
              </div>
            </div>
          );
        })}
      </div>
    </AbsoluteFill>
  );
};
