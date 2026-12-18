import {AbsoluteFill, Sequence} from 'remotion';
import type {Cut} from './cuts';
import {Approval} from './scenes/Approval';
import {Cast} from './scenes/Cast';
import {Chat} from './scenes/Chat';
import {Cleaner} from './scenes/Cleaner';
import {Finished} from './scenes/Finished';
import {Hook} from './scenes/Hook';
import {Notch} from './scenes/Notch';
import {Outro} from './scenes/Outro';
import {Panels} from './scenes/Panels';
import {Settings} from './scenes/Settings';
import {Soundtrack} from './sound';
import {COLORS, OVERLAP, type SceneKey} from './theme';
import {SceneShell} from './ui';

const SCENE_VIEWS: Record<SceneKey, React.FC> = {
  hook: Hook,
  notch: Notch,
  approval: Approval,
  finished: Finished,
  panels: Panels,
  chat: Chat,
  cleaner: Cleaner,
  cast: Cast,
  settings: Settings,
  outro: Outro,
};

export const Promo: React.FC<{cut: Cut}> = ({cut}) => (
  <AbsoluteFill style={{background: COLORS.ink}}>
    {cut.scenes.map(({key, origin, start, duration, from}, i) => {
      const Scene = SCENE_VIEWS[key];
      const last = i === cut.scenes.length - 1;
      return (
        <Sequence
          key={key}
          name={key}
          from={from}
          durationInFrames={duration + (last ? 0 : OVERLAP)}
          premountFor={30}
        >
          <SceneShell duration={last ? duration + OVERLAP : duration} enter={i > 0} origin={origin}>
            <Sequence from={-start}>
              <Scene />
            </Sequence>
          </SceneShell>
        </Sequence>
      );
    })}
    <Soundtrack cut={cut} />
  </AbsoluteFill>
);
