/** 从同一份 SVG 构建带 PNG 图层的 Windows ICO。@author liy */
import { Resvg } from '@resvg/resvg-js';
import { readFileSync, writeFileSync } from 'node:fs';

// 按任务栏、资源管理器及不同 DPI 的标题栏尺寸分别栅格化，避免系统放大小图。
export function buildIcon(source, destination) {
  const svg = readFileSync(source, 'utf8');
  // 低分辨率下主干加粗到一个物理像素，避免分支在标题栏中断开。
  const compact = svg.replace('stroke-width="13"', 'stroke-width="16"');
  const sizes = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256];
  const directory = Buffer.alloc(6 + 16 * sizes.length);
  directory.writeUInt16LE(1, 2);
  directory.writeUInt16LE(sizes.length, 4);
  let offset = directory.length;
  const frames = sizes.map((size, index) => {
    const frame = new Resvg(size <= 24 ? compact : svg, { fitTo: { mode: 'width', value: size } }).render();
    if (frame.width !== size || frame.height !== size) { throw Error('DiffPine 图标尺寸错误'); }
    const bytes = frame.asPng();
    const pos = 6 + 16 * index;
    // ICO 使用 0 表示 256 像素，偏移量相对于文件开头。
    directory[pos] = directory[pos + 1] = size % 256;
    directory.writeUInt16LE(1, pos + 4);
    directory.writeUInt16LE(32, pos + 6);
    directory.writeUInt32LE(bytes.length, pos + 8);
    directory.writeUInt32LE(offset, pos + 12);
    offset += bytes.length;
    return bytes;
  });
  writeFileSync(destination, Buffer.concat([directory, ...frames]));
}
