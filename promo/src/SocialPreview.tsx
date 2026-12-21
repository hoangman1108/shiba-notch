import {AbsoluteFill, Img} from 'remotion';
import approvalBanner from '../../docs/images/banner-approval.png';
import {UI} from './notch-ui';
import {PixelSprite, type SpriteData} from './PixelSprite';
import {SPRITES} from './sprites';
import {COLORS, FONT, WALLPAPER} from './theme';
import {Headline} from './ui';

export const SOCIAL = {width: 1280, height: 640};

const BEZEL = 20;
const MENU_HEIGHT = 56;
const MARGIN = 88;
const HORN_CELL = 18;
const NOTCH = {width: 1000, height: 172};
const BANNER_ROW = {x: 280, y: 88, width: 960, height: 66};
const PUFFED_CHEEK_FRAME = 2;
const NOTE = {rows: 5, column: 18};

// The music note keeps its direction: mirrored, its heads sit on the wrong side of the stems.
const HORN_FACING_LEFT: SpriteData = {
  ...SPRITES.shibaHorn,
  frames: SPRITES.shibaHorn.frames.slice(PUFFED_CHEEK_FRAME, PUFFED_CHEEK_FRAME + 1).map((rows) =>
    rows.map((row, y) =>
      y < NOTE.rows ? row.slice(NOTE.column).padEnd(row.length, '.') : [...row].reverse().join(''),
    ),
  ),
};

const MenuBar: React.FC = () => (
  <div
    style={{
      height: MENU_HEIGHT,
      padding: '0 36px',
      display: 'flex',
      alignItems: 'center',
      justifyContent: 'space-between',
      background: 'rgba(80, 40, 30, 0.22)',
      fontFamily: FONT,
      fontSize: 24,
      fontWeight: 600,
      color: 'white',
    }}
  >
    <span style={{fontSize: 30}}>{'\uF8FF'}</span>
    <span>9:41</span>
  </div>
);

const NotchBanner: React.FC = () => (
  <div
    style={{
      position: 'absolute',
      top: 0,
      left: (SOCIAL.width - NOTCH.width) / 2,
      ...NOTCH,
      background: UI.bg,
      borderRadius: '0 0 36px 36px',
      overflow: 'hidden',
      boxShadow: '0 24px 60px rgba(40,10,60,0.4)',
    }}
  >
    <div
      style={{
        position: 'absolute',
        left: (NOTCH.width - BANNER_ROW.width) / 2,
        bottom: 22,
        width: BANNER_ROW.width,
        height: BANNER_ROW.height,
        overflow: 'hidden',
      }}
    >
      <Img src={approvalBanner} style={{position: 'absolute', left: -BANNER_ROW.x, top: -BANNER_ROW.y}} />
    </div>
  </div>
);

export const SocialPreview: React.FC = () => (
  <AbsoluteFill style={{background: UI.bg}}>
    <div
      style={{
        position: 'absolute',
        inset: `${BEZEL}px ${BEZEL}px 0`,
        background: WALLPAPER,
        borderRadius: '28px 28px 0 0',
        overflow: 'hidden',
      }}
    >
      <MenuBar />
    </div>
    <NotchBanner />
    <div style={{position: 'absolute', left: MARGIN, top: 274}}>
      <Headline size={128} color={COLORS.ink}>
        ShibaNotch
      </Headline>
      <Headline size={46} color={COLORS.ink} style={{marginTop: 16, lineHeight: 1.2, fontWeight: 600}}>
        Claude Code and Codex,
        <br />
        living in your notch.
      </Headline>
    </div>
    <PixelSprite
      sprite={HORN_FACING_LEFT}
      size={HORN_FACING_LEFT.width * HORN_CELL}
      style={{position: 'absolute', left: 794, bottom: -HORN_CELL}}
    />
  </AbsoluteFill>
);
