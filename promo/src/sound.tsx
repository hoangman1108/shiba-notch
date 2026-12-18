import {Audio, Sequence, staticFile} from 'remotion';
import type {Cut} from './cuts';
import type {SceneKey} from './theme';

type Cue = {at: number; name: string; volume: number};

const cue = (at: number, name: string, volume: number): Cue => ({at, name, volume});

const SCENE_CUES: Record<SceneKey, Cue[]> = {
  hook: [],
  notch: [cue(30, 'pop', 0.6), cue(52, 'pop', 0.6), cue(100, 'whoosh', 0.35)],
  approval: [cue(4, 'drop', 0.6), cue(82, 'click', 0.9), cue(84, 'chime', 0.5)],
  finished: [cue(4, 'drop', 0.6), cue(24, 'clink', 0.55)],
  panels: [cue(46, 'tick', 0.5), cue(106, 'tick', 0.5)],
  chat: [cue(60, 'tick', 0.5), cue(100, 'whoosh', 0.35), cue(145, 'click', 0.9), cue(147, 'chime', 0.45)],
  cleaner: [
    cue(56, 'tick', 0.45),
    cue(84, 'click', 0.85),
    cue(86, 'drop', 0.4),
    cue(118, 'click', 0.85),
    cue(124, 'whoosh', 0.4),
    cue(140, 'chime', 0.5),
  ],
  cast: [0, 1, 2, 3].map((i) => cue(10 + i * 6, `blip${i}`, 0.35)),
  settings: [
    cue(0, 'tick', 0.35),
    cue(15, 'tick', 0.35),
    cue(30, 'tick', 0.35),
    cue(45, 'pop', 0.7),
    cue(47, 'clink', 0.6),
    cue(112, 'click', 0.8),
    cue(114, 'pop', 0.45),
  ],
  outro: [cue(0, 'stab', 0.55), cue(4, 'shimmer', 0.3)],
};

export function cutCues(cut: Cut): Cue[] {
  const cues = [cue(0, 'shimmer', 0.5)];
  cut.scenes.forEach((scene, i) => {
    if (i > 0) cues.push(cue(scene.from - 6, 'whoosh', 0.45));
    for (const sceneCue of SCENE_CUES[scene.key]) {
      const local = sceneCue.at - scene.start;
      if (local >= 0 && local < scene.duration) cues.push({...sceneCue, at: scene.from + local});
    }
  });
  return cues;
}

const MUSIC_VOLUME = 0.7;
const DUCK_DEPTH = 0.35;
const DUCK = {attack: 3, hold: 10, release: 14};

export function musicVolume(cues: Cue[]): (frame: number) => number {
  const ducked = cues.filter((c) => c.name !== 'whoosh').map((c) => c.at);
  return (frame) => {
    let duck = 0;
    for (const at of ducked) {
      const d = frame - at;
      if (d < -DUCK.attack || d > DUCK.hold + DUCK.release) continue;
      const amount =
        d < 0 ? 1 + d / DUCK.attack : d <= DUCK.hold ? 1 : 1 - (d - DUCK.hold) / DUCK.release;
      duck = Math.max(duck, amount);
    }
    return MUSIC_VOLUME * (1 - DUCK_DEPTH * duck);
  };
}

export const Soundtrack: React.FC<{cut: Cut}> = ({cut}) => {
  const cues = cutCues(cut);
  return (
    <>
      <Audio src={staticFile(`audio/${cut.music}.wav`)} volume={musicVolume(cues)} />
      {cues.map((c, i) => (
        <Sequence key={`${c.name}-${i}`} from={c.at} layout="none">
          <Audio src={staticFile(`audio/${c.name}.wav`)} volume={c.volume} />
        </Sequence>
      ))}
    </>
  );
};
