import {Composition} from 'remotion';
import {FULL, SHORT} from './cuts';
import {Poster} from './Poster';
import {Promo} from './Promo';
import {VIDEO} from './theme';

const size = {fps: VIDEO.fps, width: VIDEO.width, height: VIDEO.height};

export const Root: React.FC = () => (
  <>
    <Composition id="Promo" component={Promo} defaultProps={{cut: FULL}} durationInFrames={FULL.frames} {...size} />
    <Composition id="PromoShort" component={Promo} defaultProps={{cut: SHORT}} durationInFrames={SHORT.frames} {...size} />
    <Composition id="Poster" component={Poster} durationInFrames={1} {...size} />
  </>
);
