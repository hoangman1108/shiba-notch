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
  hook: {from: 0, duration: 150},
  notch: {from: 150, duration: 165},
  approval: {from: 315, duration: 150},
  finished: {from: 465, duration: 120},
  panels: {from: 585, duration: 180},
  simulator: {from: 765, duration: 165},
  chat: {from: 930, duration: 180},
  cleaner: {from: 1110, duration: 150},
  cast: {from: 1260, duration: 105},
  settings: {from: 1365, duration: 150},
  outro: {from: 1515, duration: 135},
};

export type SceneKey = keyof typeof SCENES;

export const TOTAL_FRAMES = SCENES.outro.from + SCENES.outro.duration;
