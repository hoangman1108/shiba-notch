import {Composition} from 'remotion';
import {Poster} from './Poster';
import {Promo} from './Promo';
import {SOCIAL, SocialPreview} from './SocialPreview';
import {TOTAL_FRAMES, VIDEO} from './theme';

export const Root: React.FC = () => (
  <>
  <Composition
    id="Promo"
    component={Promo}
    durationInFrames={TOTAL_FRAMES}
    fps={VIDEO.fps}
    width={VIDEO.width}
    height={VIDEO.height}
  />
  <Composition id="Poster" component={Poster} durationInFrames={1} fps={VIDEO.fps} width={VIDEO.width} height={VIDEO.height} />
  <Composition id="SocialPreview" component={SocialPreview} durationInFrames={1} fps={VIDEO.fps} width={SOCIAL.width} height={SOCIAL.height} />
  </>
);
