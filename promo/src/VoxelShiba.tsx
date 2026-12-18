import {ThreeCanvas} from '@remotion/three';
import {useMemo} from 'react';
import {BoxGeometry, MeshStandardMaterial} from 'three';
import {interpolate, random, spring, useCurrentFrame, useVideoConfig} from 'remotion';
import {SHIBA_MARK} from './sprites';
import {BEAT} from './theme';

type Voxel = {x: number; y: number; start: [number, number, number]; delay: number};

function buildVoxels(): Voxel[] {
  const rows = SHIBA_MARK.length;
  const cols = SHIBA_MARK[0]?.length ?? 0;
  const voxels: Voxel[] = [];
  SHIBA_MARK.forEach((row, r) => {
    [...row].forEach((char, c) => {
      if (char !== '#') return;
      const i = voxels.length;
      voxels.push({
        x: c - cols / 2,
        y: rows / 2 - r,
        start: [
          (random(`x${i}`) - 0.5) * 120,
          (random(`y${i}`) - 0.5) * 80,
          (random(`z${i}`) - 0.2) * 90,
        ],
        delay: Math.round((rows - r) * 0.9 + random(`d${i}`) * 10),
      });
    });
  });
  return voxels;
}

type Props = {width: number; height: number; assemble: boolean; spin: number};

export const VoxelShiba: React.FC<Props> = ({width, height, assemble, spin}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const voxels = useMemo(buildVoxels, []);
  const geometry = useMemo(() => new BoxGeometry(0.92, 0.92, 2.4), []);
  const material = useMemo(
    () => new MeshStandardMaterial({color: '#f2a44e', roughness: 0.45, metalness: 0.1}),
    [],
  );

  const turn = Math.sin(frame / 38) * 0.45 * spin + interpolate(frame, [0, 150], [-0.6, 0], {extrapolateRight: 'clamp'}) * spin;

  const dolly = interpolate(frame, [0, 140], [-30, 0], {
    extrapolateRight: 'clamp',
    easing: (t) => 1 - (1 - t) ** 3,
  });
  const pulse = frame > 75 ? 1 + 0.035 * Math.exp(-(frame % BEAT) / 3) : 1;

  return (
    <ThreeCanvas width={width} height={height} camera={{fov: 35, position: [0, 0, 88]}}>
      <ambientLight intensity={0.55} />
      <directionalLight position={[30, 40, 60]} intensity={2.2} />
      <directionalLight position={[-40, -10, 20]} intensity={0.6} color="#a879c9" />
      <group rotation={[0.08, turn, 0]} position={[0, 0, dolly]} scale={pulse}>
        {voxels.map((v, i) => {
          const t = assemble
            ? spring({frame: frame - v.delay, fps, config: {damping: 14, mass: 0.6}})
            : 1;
          return (
            <mesh
              key={i}
              geometry={geometry}
              material={material}
              position={[
                interpolate(t, [0, 1], [v.start[0], v.x]),
                interpolate(t, [0, 1], [v.start[1], v.y]),
                interpolate(t, [0, 1], [v.start[2], 0]),
              ]}
              rotation={[(1 - t) * 3, (1 - t) * 2, 0]}
              scale={Math.max(t, 0.001)}
            />
          );
        })}
      </group>
    </ThreeCanvas>
  );
};
