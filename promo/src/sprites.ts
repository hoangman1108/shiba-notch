import catPlead from './data/cat-plead.json';
import dachshundRun from './data/dachshund-run.json';
import matchaCup from './data/matcha-cup.json';
import martiniOlive from './data/martini-olive.json';
import otterSleep from './data/otter-sleep.json';
import rabbitRun from './data/rabbit-run.json';
import shibaAsk from './data/shiba-ask.json';
import shibaMark from './data/shiba-mark.json';
import type {SpriteData} from './PixelSprite';

export const SPRITES = {
  catPlead: catPlead as SpriteData,
  dachshundRun: dachshundRun as SpriteData,
  martiniOlive: martiniOlive as SpriteData,
  matchaCup: matchaCup as SpriteData,
  otterSleep: otterSleep as SpriteData,
  rabbitRun: rabbitRun as SpriteData,
  shibaAsk: shibaAsk as SpriteData,
};

export const SHIBA_MARK: string[] = shibaMark;
