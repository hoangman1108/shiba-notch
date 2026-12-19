import {AbsoluteFill, Easing, interpolate, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {MenuBar, MENU_HEIGHT, NotchDrop, NotchHeader, NOTCH_WIDTH, PANEL_TABS, Tabs} from '../notch-ui';
import {InboxView, PrsView, SessionsView} from '../panel-views';
import {WALLPAPER} from '../theme';
import {Headline, Words} from '../ui';

const PANEL = {width: 1100};
const HOLD = 60;
const SWAP = 10;

const FinishedSessions: React.FC<{at: number}> = ({at}) => <SessionsView at={at} webappFinished />;

const VIEWS = [
  {tab: 1, height: 800, View: FinishedSessions, line: 'Every live session, its branch, its PR.'},
  {tab: 0, height: 790, View: InboxView, line: 'Approvals first, then finished turns and failing CI.'},
  {tab: 2, height: 600, View: PrsView, line: 'Your pull requests and the ones you owe a review.'},
];

export const Panels: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const open = spring({frame, fps, config: {damping: 15}});
  const step = Math.min(Math.floor(frame / HOLD), VIEWS.length - 1);
  const next = VIEWS[Math.min(step + 1, VIEWS.length - 1)]!;
  const current = VIEWS[step]!;
  const swap = interpolate(frame - step * HOLD, [HOLD - SWAP, HOLD], [0, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
    easing: Easing.inOut(Easing.cubic),
  });
  const panelHeight = step === VIEWS.length - 1 ? current.height : current.height + (next.height - current.height) * swap;
  const tabPosition = step === VIEWS.length - 1 ? current.tab : current.tab + (next.tab - current.tab) * swap;

  return (
    <AbsoluteFill style={{background: WALLPAPER}}>
      <MenuBar />
      <NotchDrop
        width={interpolate(open, [0, 1], [NOTCH_WIDTH, PANEL.width])}
        height={interpolate(open, [0, 1], [MENU_HEIGHT, panelHeight])}
      >
        <div style={{position: 'absolute', top: 0, left: 0, width: PANEL.width, opacity: open}}>
          <NotchHeader text="2 need you" />
          <Tabs tabs={PANEL_TABS} position={tabPosition} />
          {VIEWS.map(({View, tab}, i) => {
            const start = i * HOLD;
            const end = start + HOLD;
            if (frame < start - 2 || (i < VIEWS.length - 1 && frame > end)) return null;
            const out = i < VIEWS.length - 1 ? interpolate(frame, [end - SWAP, end], [0, 1], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'}) : 0;
            return (
              <div
                key={tab}
                style={{position: 'absolute', top: 140, left: 0, width: PANEL.width, opacity: 1 - out, transform: `translateX(${-out * 60}px)`}}
              >
                <View at={start + 2} />
              </div>
            );
          })}
        </div>
      </NotchDrop>
      <AbsoluteFill style={{top: panelHeight + 60, alignItems: 'center'}}>
        <Headline key={step} size={58} style={{textAlign: 'center', textShadow: '0 2px 30px rgba(0,0,0,0.25)'}}>
          <Words text={current.line} delay={step * HOLD + 4} stagger={2} />
        </Headline>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};
