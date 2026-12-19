import {Audio, Sequence, staticFile} from 'remotion';
import {BANNER_AT, PRESS_AT} from './scenes/Approval';
import {DRAG, SIDE_AT} from './scenes/BeforeAfter';
import {OPEN_AT} from './scenes/Finished';
import {DRAGS, PICK_AT, SEND_AT, SWITCH_AT} from './scenes/Shelf';
import {SCENES, type SceneKey} from './theme';

type Cue = {at: number; name: string; volume: number};

const s = (key: SceneKey, offset: number) => SCENES[key].from + offset;

const TRANSITIONS: SceneKey[] = ['notch', 'approval', 'finished', 'beforeAfter', 'panels', 'simulator', 'chat', 'shelf', 'cleaner', 'cast', 'settings', 'outro'];

export const CUES: Cue[] = [
  {at: 0, name: 'shimmer', volume: 0.5},
  ...TRANSITIONS.map((key) => ({at: s(key, -6), name: 'whoosh', volume: 0.45})),
  {at: s('notch', 30), name: 'pop', volume: 0.6},
  {at: s('notch', 52), name: 'pop', volume: 0.6},
  {at: s('notch', 100), name: 'whoosh', volume: 0.35},
  {at: s('approval', BANNER_AT), name: 'drop', volume: 0.6},
  {at: s('approval', PRESS_AT), name: 'click', volume: 0.9},
  {at: s('approval', PRESS_AT + 2), name: 'chime', volume: 0.5},
  {at: s('finished', 4), name: 'drop', volume: 0.6},
  {at: s('finished', 24), name: 'clink', volume: 0.55},
  {at: s('finished', OPEN_AT), name: 'click', volume: 0.85},
  {at: s('finished', OPEN_AT + 4), name: 'pop', volume: 0.5},
  {at: s('beforeAfter', DRAG.grab), name: 'tick', volume: 0.5},
  ...[60, 86].map((offset) => ({at: s('beforeAfter', offset - 10), name: 'whoosh', volume: 0.35})),
  {at: s('beforeAfter', SIDE_AT), name: 'click', volume: 0.8},
  {at: s('beforeAfter', SIDE_AT + 3), name: 'chime', volume: 0.45},
  ...[46, 106].map((offset) => ({at: s('panels', offset), name: 'tick', volume: 0.5})),
  {at: s('simulator', 78), name: 'click', volume: 0.85},
  {at: s('simulator', 82), name: 'whoosh', volume: 0.35},
  {at: s('simulator', 118), name: 'click', volume: 0.85},
  {at: s('simulator', 120), name: 'pop', volume: 0.5},
  {at: s('chat', 60), name: 'tick', volume: 0.5},
  {at: s('chat', 100), name: 'whoosh', volume: 0.35},
  {at: s('chat', 145), name: 'click', volume: 0.9},
  {at: s('chat', 147), name: 'chime', volume: 0.45},
  ...DRAGS.flatMap((drag) => [
    {at: s('shelf', drag.grab), name: 'tick', volume: 0.5},
    {at: s('shelf', drag.hit), name: 'pop', volume: 0.6},
    {at: s('shelf', drag.drop + 2), name: 'drop', volume: 0.65},
    ...drag.files.map((_, i) => ({at: s('shelf', drag.drop + 4 + i * 5), name: `blip${i + 1}`, volume: 0.35})),
  ]),
  {at: s('shelf', SWITCH_AT), name: 'click', volume: 0.7},
  {at: s('shelf', SEND_AT), name: 'click', volume: 0.85},
  {at: s('shelf', SEND_AT + 2), name: 'pop', volume: 0.45},
  {at: s('shelf', PICK_AT), name: 'click', volume: 0.85},
  {at: s('shelf', PICK_AT + 4), name: 'whoosh', volume: 0.35},
  {at: s('shelf', PICK_AT + 14), name: 'chime', volume: 0.45},
  {at: s('cleaner', 56), name: 'tick', volume: 0.45},
  {at: s('cleaner', 84), name: 'click', volume: 0.85},
  {at: s('cleaner', 86), name: 'drop', volume: 0.4},
  {at: s('cleaner', 118), name: 'click', volume: 0.85},
  {at: s('cleaner', 124), name: 'whoosh', volume: 0.4},
  {at: s('cleaner', 140), name: 'chime', volume: 0.5},
  ...[0, 1, 2, 3].map((i) => ({at: s('cast', 10 + i * 6), name: `blip${i}`, volume: 0.35})),
  ...[0, 1, 2].map((i) => ({at: s('settings', i * 15), name: 'tick', volume: 0.35})),
  {at: s('settings', 45), name: 'pop', volume: 0.7},
  {at: s('settings', 47), name: 'clink', volume: 0.6},
  {at: s('settings', 112), name: 'click', volume: 0.8},
  {at: s('settings', 114), name: 'pop', volume: 0.45},
  {at: s('outro', 0), name: 'stab', volume: 0.55},
  {at: s('outro', 4), name: 'shimmer', volume: 0.3},
];

const MUSIC_VOLUME = 0.7;
const DUCK_DEPTH = 0.35;
const DUCK = {attack: 3, hold: 10, release: 14};
const DUCKED_CUES = CUES.filter((cue) => cue.name !== 'whoosh').map((cue) => cue.at);

export function musicVolume(frame: number): number {
  let duck = 0;
  for (const at of DUCKED_CUES) {
    const d = frame - at;
    if (d < -DUCK.attack || d > DUCK.hold + DUCK.release) continue;
    const amount =
      d < 0 ? 1 + d / DUCK.attack : d <= DUCK.hold ? 1 : 1 - (d - DUCK.hold) / DUCK.release;
    duck = Math.max(duck, amount);
  }
  return MUSIC_VOLUME * (1 - DUCK_DEPTH * duck);
}

export const Soundtrack: React.FC = () => (
  <>
    <Audio src={staticFile('audio/music.wav')} volume={musicVolume} />
    {CUES.map((cue, i) => (
      <Sequence key={`${cue.name}-${i}`} from={cue.at} layout="none">
        <Audio src={staticFile(`audio/${cue.name}.wav`)} volume={cue.volume} />
      </Sequence>
    ))}
  </>
);
