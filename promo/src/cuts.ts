import type {SceneKey} from './theme';
import {SCENES} from './theme';

export type CutScene = {key: SceneKey; origin: [number, number]; start: number; duration: number; from: number};

type Shot = Omit<CutScene, 'from'>;

export type Cut = {scenes: CutScene[]; frames: number; music: string};

function cut(shots: Shot[], music: string): Cut {
  let from = 0;
  const scenes = shots.map((shot) => {
    const scene = {...shot, from};
    from += shot.duration;
    return scene;
  });
  return {scenes, frames: from, music};
}

const ORIGINS: Record<SceneKey, [number, number]> = {
  hook: [50, 50],
  notch: [50, 0],
  approval: [71, 22],
  finished: [50, 20],
  panels: [50, 60],
  chat: [75, 50],
  cleaner: [50, 0],
  cast: [50, 50],
  settings: [30, 45],
  outro: [25, 50],
};

const whole = (key: SceneKey): Shot => ({key, origin: ORIGINS[key], start: 0, duration: SCENES[key]});
const part = (key: SceneKey, start: number, duration: number): Shot => ({key, origin: ORIGINS[key], start, duration});

export const FULL = cut(
  (Object.keys(SCENES) as SceneKey[]).map(whole),
  'music',
);

export const SHORT = cut(
  [
    part('hook', 30, 100),
    part('approval', 0, 120),
    part('panels', 0, 50),
    part('chat', 85, 90),
    part('cleaner', 35, 115),
    part('settings', 15, 55),
    whole('outro'),
  ],
  'music-short',
);
