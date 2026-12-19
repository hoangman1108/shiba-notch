export const VIDEO = {width: 1920, height: 1080, fps: 30};

export const FONT =
  '-apple-system, BlinkMacSystemFont, "SF Pro Display", "Helvetica Neue", Arial, sans-serif';
export const MONO = '"SF Mono", Menlo, monospace';

export const COLORS = {
  ink: '#0b0b0f',
  text: '#f5f2ee',
  muted: '#a39e98',
  shiba: '#f2a44e',
  claude: '#D97757',
  allow: '#3d7f45',
};

export const WALLPAPER =
  'linear-gradient(135deg, #f0a35e 0%, #e0857a 40%, #a879c9 72%, #5a6fd6 100%)';

export const BEAT = 15;
export const OVERLAP = 12;

export const SCENES = {
  hook: {from: 0, duration: 135},
  notch: {from: 135, duration: 165},
  approval: {from: 300, duration: 165},
  finished: {from: 465, duration: 165},
  beforeAfter: {from: 630, duration: 150},
  panels: {from: 780, duration: 180},
  simulator: {from: 960, duration: 165},
  chat: {from: 1125, duration: 180},
  shelf: {from: 1305, duration: 315},
  cleaner: {from: 1620, duration: 150},
  cast: {from: 1770, duration: 105},
  settings: {from: 1875, duration: 150},
  outro: {from: 2025, duration: 135},
};

export type SceneKey = keyof typeof SCENES;

export const TOTAL_FRAMES = SCENES.outro.from + SCENES.outro.duration;
