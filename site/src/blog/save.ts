/** How many dots of this PNG fit an inch. Without it, a layout program places the picture far too large. */
const withDpi = async (png: Blob, dpi: number) => {
  const from = new Uint8Array(await png.arrayBuffer()),
    chunk = new Uint8Array(21),
    view = new DataView(chunk.buffer)
  view.setUint32(0, 9)
  chunk.set([0x70, 0x48, 0x59, 0x73], 4) // pHYs
  const perMeter = Math.round(dpi / 0.0254)
  view.setUint32(8, perMeter)
  view.setUint32(12, perMeter)
  chunk[16] = 1
  let crc = ~0
  for (const b of chunk.subarray(4, 17)) {
    crc ^= b
    for (let i = 0; i < 8; i++) crc = (crc >>> 1) ^ (crc & 1 ? 0xedb88320 : 0)
  }
  view.setUint32(17, ~crc >>> 0)
  // Right after the header, which is always 33 bytes long.
  return new Blob([from.subarray(0, 33), chunk, from.subarray(33)], { type: 'image/png' })
}

/** Saves a picture to the person's downloads. */
export const save = async (canvas: HTMLCanvasElement, name: string, dpi = 0) => {
  const png = await new Promise<Blob | null>((go) => canvas.toBlob(go, 'image/png'))
  if (!png) throw new Error('This browser couldn’t make the picture.')
  const a = document.createElement('a')
  a.href = URL.createObjectURL(dpi ? await withDpi(png, dpi) : png)
  a.download = name
  a.click()
  setTimeout(() => URL.revokeObjectURL(a.href), 10_000)
}
