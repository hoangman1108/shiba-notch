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
  hook: 150,
  notch: 165,
  approval: 150,
  finished: 120,
  panels: 180,
  chat: 180,
  cleaner: 150,
  cast: 105,
  settings: 150,
  outro: 135,
};

export type SceneKey = keyof typeof SCENES;
