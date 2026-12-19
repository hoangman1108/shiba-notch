import {AbsoluteFill, Sequence} from 'remotion';
import {Approval} from './scenes/Approval';
import {BeforeAfter} from './scenes/BeforeAfter';
import {Cast} from './scenes/Cast';
import {Chat} from './scenes/Chat';
import {Cleaner} from './scenes/Cleaner';
import {Finished} from './scenes/Finished';
import {Hook} from './scenes/Hook';
import {Notch} from './scenes/Notch';
import {Outro} from './scenes/Outro';
import {Panels} from './scenes/Panels';
import {Settings} from './scenes/Settings';
import {Shelf} from './scenes/Shelf';
import {Simulator} from './scenes/Simulator';
import {Soundtrack} from './sound';
import {COLORS, OVERLAP, SCENES, type SceneKey} from './theme';
import {SceneShell} from './ui';

const ORDER: [SceneKey, React.FC, [number, number]][] = [
  ['hook', Hook, [50, 50]],
  ['notch', Notch, [50, 0]],
  ['approval', Approval, [71, 22]],
  ['finished', Finished, [50, 20]],
  ['beforeAfter', BeforeAfter, [50, 0]],
  ['panels', Panels, [50, 60]],
  ['simulator', Simulator, [50, 0]],
  ['chat', Chat, [75, 50]],
  ['shelf', Shelf, [50, 0]],
  ['cleaner', Cleaner, [50, 0]],
  ['cast', Cast, [50, 50]],
  ['settings', Settings, [30, 45]],
  ['outro', Outro, [25, 50]],
];

export const Promo: React.FC = () => (
  <AbsoluteFill style={{background: COLORS.ink}}>
    {ORDER.map(([key, Scene, origin], i) => {
      const {from, duration} = SCENES[key];
      const last = i === ORDER.length - 1;
      return (
        <Sequence
          key={key}
          name={key}
          from={from}
          durationInFrames={duration + (last ? 0 : OVERLAP)}
          premountFor={30}
        >
          <SceneShell duration={last ? duration + OVERLAP : duration} enter={i > 0} origin={origin}>
            <Scene />
          </SceneShell>
        </Sequence>
      );
    })}
    <Soundtrack />
  </AbsoluteFill>
);
