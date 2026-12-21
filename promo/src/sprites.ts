import beerMug from './data/beer-mug.json';
import catPlead from './data/cat-plead.json';
import chiliPepper from './data/chili-pepper.json';
import dachshundRun from './data/dachshund-run.json';
import matchaCup from './data/matcha-cup.json';
import lilyBloom from './data/lily-bloom.json';
import martiniOlive from './data/martini-olive.json';
import otterSleep from './data/otter-sleep.json';
import rabbitRun from './data/rabbit-run.json';
import shibaAsk from './data/shiba-ask.json';
import shibaHorn from './data/shiba-horn.json';
import shibaMark from './data/shiba-mark.json';
import type {SpriteData} from './PixelSprite';

export const SPRITES = {
  beerMug: beerMug as SpriteData,
  catPlead: catPlead as SpriteData,
  chiliPepper: chiliPepper as SpriteData,
  dachshundRun: dachshundRun as SpriteData,
  lilyBloom: lilyBloom as SpriteData,
  martiniOlive: martiniOlive as SpriteData,
  matchaCup: matchaCup as SpriteData,
  otterSleep: otterSleep as SpriteData,
  rabbitRun: rabbitRun as SpriteData,
  shibaAsk: shibaAsk as SpriteData,
  shibaHorn: shibaHorn as SpriteData,
};

export const SHIBA_MARK: string[] = shibaMark;
