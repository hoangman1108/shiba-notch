import {useCurrentFrame, useVideoConfig} from 'remotion';

export type SpriteData = {
  name: string;
  width: number;
  height: number;
  fps: number;
  palette: Record<string, string | null>;
  frames: string[][];
};

export function spriteFrameIndex(
  frame: number,
  spriteFps: number,
  videoFps: number,
  frameCount: number,
): number {
  return Math.floor((frame * spriteFps) / videoFps) % frameCount;
}

type Props = {sprite: SpriteData; size: number; style?: React.CSSProperties};

export const PixelSprite: React.FC<Props> = ({sprite, size, style}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const index = spriteFrameIndex(frame, sprite.fps, fps, sprite.frames.length);
  const rows = sprite.frames[index] ?? [];
  const height = (size * sprite.height) / sprite.width;

  const cells: React.ReactNode[] = [];
  rows.forEach((row, y) => {
    [...row].forEach((char, x) => {
      const color = sprite.palette[char];
      if (color) {
        cells.push(<rect key={`${x}-${y}`} x={x} y={y} width={1.02} height={1.02} fill={color} />);
      }
    });
  });

  return (
    <svg
      width={size}
      height={height}
      viewBox={`0 0 ${sprite.width} ${sprite.height}`}
      shapeRendering="crispEdges"
      style={style}
    >
      {cells}
    </svg>
  );
};
