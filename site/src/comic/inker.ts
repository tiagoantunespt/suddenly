// Turns photographs into comic art on the graphics chip: the app’s Looks/Inker.swift, in WebGL 2.
import { placement, type Look, type Picture } from './page'
import type { Box } from './shapes'

const quad = `#version 300 es
void main() { vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(p * 2.0 - 1.0, 0.0, 1.0); }`
const head = `#version 300 es
precision highp float; precision highp int; out vec4 color;`
/** Puts the picture where it belongs on the page. */
const seat = `${head} uniform sampler2D src; uniform vec4 placed; uniform vec2 size;
void main() { vec2 p = vec2(gl_FragCoord.x, size.y - gl_FragCoord.y); color = vec4(texture(src, clamp((p - placed.xy) / placed.zw, 0.0005, 0.9995)).rgb, 1.0); }`
/** Smooths areas while keeping edges: each pixel takes the mean of its calmest neighborhood. */
const flatten = `${head} uniform sampler2D src; uniform vec2 size; uniform float radius;
void main() {
  float stride = max(radius / 6.0, 0.75); vec3 sum = vec3(0.0); float total = 0.0;
  for (int q = 0; q < 8; q++) {
    float a = float(q) * 0.7853981634; vec2 ax = vec2(cos(a), sin(a)), ay = vec2(-ax.y, ax.x); vec3 m = vec3(0.0), v = vec3(0.0); float n = 0.0;
    for (int i = 0; i <= 6; i++) for (int j = -2; j <= 2; j++) {
      vec2 o = ax * float(i) * stride + ay * float(j) * stride * (0.22 + 0.16 * float(i)); vec3 c = texture(src, (gl_FragCoord.xy + o) / size).rgb;
      float w = exp(-float(i * i) / 26.0); m += c * w; v += c * c * w; n += w;
    }
    m /= n; v = abs(v / n - m * m); float k = 1.0 / (1.0 + pow(420.0 * (v.r + v.g + v.b), 3.0)); sum += m * k; total += k;
  }
  color = vec4(sum / max(total, 1e-6), 1.0);
}`
const blur = `${head} uniform sampler2D src; uniform vec2 size; uniform vec2 way; uniform float sigma;
void main() {
  vec3 sum = vec3(0.0); float total = 0.0; int n = int(ceil(sigma * 3.0));
  for (int i = -n; i <= n; i++) { float w = exp(-float(i * i) / (2.0 * sigma * sigma)); sum += texture(src, (gl_FragCoord.xy + way * float(i)) / size).rgb * w; total += w; }
  color = vec4(sum / total, 1.0);
}`
const press = `${head} uniform sampler2D flat_, fine, wide; uniform vec2 size, phase; uniform vec4 set; uniform vec3 levels;
float screen(vec2 p, float pitch, float angle, float cover) {
  float c = cos(angle), s = sin(angle); vec2 cell = fract(vec2(c * p.x - s * p.y, s * p.x + c * p.y) / pitch) - 0.5;
  float r = sqrt(clamp(cover, 0.0, 1.0)) * 0.72, soft = 0.75 / pitch; return cover <= 0.01 ? 0.0 : 1.0 - smoothstep(r - soft, r + soft, length(cell));
}
float gray(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
vec3 leveled(vec3 c) { return pow(clamp((c - levels.x) / max(levels.y - levels.x, 0.05), 0.0, 1.0), vec3(levels.z)); }
void main() {
  int look = int(set.x + 0.5); float strength = set.y, pitch = set.z; vec2 uv = gl_FragCoord.xy / size, p = gl_FragCoord.xy + phase;
  vec3 c = leveled(texture(flat_, uv).rgb); float l = gray(c), f = gray(leveled(texture(fine, uv).rgb)), w = gray(leveled(texture(wide, uv).rgb));
  // Ink lines: where the fine picture is darker than its surroundings. Deep shadow fills in solid.
  float gain = look == 5 ? 15.0 : look == 4 ? 20.0 : 17.0, edge = f * (1.0 + gain) - w * gain, level = look == 4 ? 0.36 : look == 5 ? 0.24 : look == 3 ? 0.13 : 0.17;
  float line = edge >= level ? 1.0 : clamp(1.0 + tanh(5.5 * (edge - level)), 0.0, 1.0); line = mix(1.0, smoothstep(0.18, 0.62, line), clamp(strength, 0.0, 1.0));
  vec3 black = vec3(0.075, 0.065, 0.10), art;
  if (look == 1 || look == 2) {
    // Stepped tones in stronger color.
    float x = l * 5.0, stepped = (floor(x) + smoothstep(0.32, 0.68, fract(x))) / 5.0, toned = mix(l, max(stepped, 0.06), clamp(strength, 0.0, 1.0) * 0.85);
    vec3 hue = c * (toned / max(l, 0.04)); hue = clamp(mix(vec3(gray(hue)), hue, 1.0 + 0.42 * strength), 0.0, 1.0); hue = clamp(hue * 1.06 + 0.02, 0.0, 1.0);
    if (look == 1) art = mix(hue, hue * vec3(0.56, 0.54, 0.70), screen(p, pitch, 0.7853982, clamp((0.56 - l) * 1.25, 0.0, 0.5) * clamp(strength, 0.0, 1.4)));
    else {
      vec3 ink = vec3(1.0) - hue; float k = min(ink.r, min(ink.g, ink.b)) * 0.55; ink = clamp((ink - k) / max(1.0 - k, 0.1), 0.0, 1.0); art = vec3(0.957, 0.922, 0.855);
      art *= mix(vec3(1.0), vec3(1.0, 0.90, 0.16), screen(p, pitch, 0.0, ink.b * 0.92));
      art *= mix(vec3(1.0), vec3(0.93, 0.24, 0.50), screen(p + vec2(pitch * 0.18, 0.0), pitch, 1.3089969, ink.g * 0.90));
      art *= mix(vec3(1.0), vec3(0.10, 0.62, 0.88), screen(p + vec2(0.0, pitch * 0.15), pitch, 0.2617994, ink.r * 0.90));
      art *= mix(vec3(1.0), vec3(0.20, 0.18, 0.24), screen(p, pitch, 0.7853982, k));
    }
  } else if (look == 3) {
    vec3 tones[4] = vec3[4](vec3(0.11, 0.11, 0.36), vec3(0.92, 0.17, 0.36), vec3(1.0, 0.80, 0.13), vec3(1.0, 0.975, 0.93));
    float x = clamp(l * 1.12 - 0.03, 0.0, 0.999) * 3.0; int i = int(x); float t = smoothstep(0.12, 0.88, x - float(i));
    art = mix(tones[i + 1], tones[i], screen(p, pitch, 0.7853982, 1.0 - t)); black = tones[0] * 0.55;
  } else if (look == 4) {
    float lit = smoothstep(0.50, 0.54, l), mid = screen(p, pitch, 0.7853982, clamp((0.60 - l) * 1.7, 0.0, 0.85)); art = mix(vec3(0.985), vec3(0.40, 0.41, 0.46), mid * (1.0 - lit * 0.7)); black *= 0.8;
  } else {
    float tone = l < 0.24 ? 0.72 : l < 0.42 ? 0.38 : l < 0.62 ? 0.14 : 0.0; art = mix(vec3(1.0), vec3(0.16, 0.15, 0.19), screen(p, pitch, 0.7853982, tone * clamp(strength, 0.0, 1.3)));
  }
  color = vec4(mix(black, art, line), 1.0);
}`

type Level = [number, number, number]
type Target = { texture: WebGLTexture; frame: WebGLFramebuffer }

/** How dark and light a picture is, so a dim snapshot and a bright one ink the same way. */
const levelsOf = (image: CanvasImageSource): Level => {
  const n = 48,
    c = document.createElement('canvas')
  c.width = c.height = n
  const x = c.getContext('2d', { willReadFrequently: true })!
  x.imageSmoothingQuality = 'high'
  x.drawImage(image, 0, 0, n, n)
  const d = x.getImageData(0, 0, n, n).data,
    g = Array.from(
      { length: n * n },
      (_, i) => (0.299 * d[i * 4] + 0.587 * d[i * 4 + 1] + 0.114 * d[i * 4 + 2]) / 255,
    ).sort((a, b) => a - b)
  const low = Math.min(g[Math.floor(g.length * 0.02)], 0.25),
    high = Math.max(g[Math.floor(g.length * 0.98)], 0.55),
    mid = Math.max(0.03, Math.min(0.97, (g[g.length >> 1] - low) / (high - low)))
  return [low, high, Math.max(0.55, Math.min(1.5, Math.log(0.54) / Math.log(mid)))]
}

export class Inker {
  #gl: WebGL2RenderingContext
  #programs = new Map<string, { p: WebGLProgram; at: (n: string) => WebGLUniformLocation | null }>()
  #targets: Target[] = []
  #size = [0, 0]
  #deep: boolean
  #sources = new WeakMap<object, { texture: WebGLTexture; levels: Level }>()
  readonly canvas = document.createElement('canvas')

  /** Null where the browser has no WebGL 2. */
  static make() {
    try {
      return new Inker()
    } catch {
      return null
    }
  }

  private constructor() {
    const gl = this.canvas.getContext('webgl2', {
      alpha: false,
      antialias: false,
      depth: false,
      preserveDrawingBuffer: true,
      powerPreference: 'high-performance',
    })
    if (!gl) throw new Error('no WebGL 2')
    this.#gl = gl
    this.#deep = !!gl.getExtension('EXT_color_buffer_float') || !!gl.getExtension('EXT_color_buffer_half_float')
    gl.getExtension('OES_texture_float_linear')
    gl.bindVertexArray(gl.createVertexArray())
    for (const [name, code] of Object.entries({ seat, flatten, blur, press })) {
      const p = gl.createProgram()!
      for (const [kind, text] of [
        [gl.VERTEX_SHADER, quad],
        [gl.FRAGMENT_SHADER, code],
      ] as const) {
        const s = gl.createShader(kind)!
        gl.shaderSource(s, text)
        gl.compileShader(s)
        if (!gl.getShaderParameter(s, gl.COMPILE_STATUS) && !gl.isContextLost())
          throw new Error(`${name}: ${gl.getShaderInfoLog(s)}`)
        gl.attachShader(p, s)
      }
      gl.linkProgram(p)
      if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(`${name}: ${gl.getProgramInfoLog(p)}`)
      const known = new Map<string, WebGLUniformLocation | null>()
      this.#programs.set(name, {
        p,
        at: (n) => {
          if (!known.has(n)) known.set(n, gl.getUniformLocation(p, n))
          return known.get(n)!
        },
      })
    }
  }

  get lost() {
    return this.#gl.isContextLost()
  }

  #texture(w: number, h: number, deep: boolean) {
    const gl = this.#gl,
      t = gl.createTexture()!
    gl.bindTexture(gl.TEXTURE_2D, t)
    if (deep) gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA16F, w, h, 0, gl.RGBA, gl.HALF_FLOAT, null)
    else gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null)
    for (const [k, v] of [
      [gl.TEXTURE_MIN_FILTER, gl.LINEAR],
      [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
      [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE],
      [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE],
    ])
      gl.texParameteri(gl.TEXTURE_2D, k, v)
    return t
  }

  #room(w: number, h: number) {
    const gl = this.#gl
    if (this.#size[0] === w && this.#size[1] === h) return
    this.#targets.forEach((t) => {
      gl.deleteTexture(t.texture)
      gl.deleteFramebuffer(t.frame)
    })
    this.#size = [w, h]
    this.#targets = Array.from({ length: 4 }, () => {
      const texture = this.#texture(w, h, this.#deep),
        frame = gl.createFramebuffer()!
      gl.bindFramebuffer(gl.FRAMEBUFFER, frame)
      gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0)
      return { texture, frame }
    })
    if (this.#deep && gl.checkFramebufferStatus(gl.FRAMEBUFFER) !== gl.FRAMEBUFFER_COMPLETE) {
      this.#deep = false
      this.#size = [0, 0]
      this.#room(w, h)
    }
  }

  #source(image: HTMLImageElement | ImageBitmap) {
    const known = this.#sources.get(image)
    if (known) return known
    const gl = this.#gl,
      texture = gl.createTexture()!
    gl.bindTexture(gl.TEXTURE_2D, texture)
    gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, image)
    gl.generateMipmap(gl.TEXTURE_2D)
    for (const [k, v] of [
      [gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR],
      [gl.TEXTURE_MAG_FILTER, gl.LINEAR],
      [gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE],
      [gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE],
    ])
      gl.texParameteri(gl.TEXTURE_2D, k, v)
    const made = { texture, levels: levelsOf(image) }
    this.#sources.set(image, made)
    return made
  }

  #pass(
    name: string,
    to: Target | null,
    inputs: Record<string, WebGLTexture>,
    values: Record<string, number | number[]>,
  ) {
    const gl = this.#gl,
      { p, at } = this.#programs.get(name)!,
      [w, h] = this.#size
    gl.useProgram(p)
    gl.bindFramebuffer(gl.FRAMEBUFFER, to?.frame ?? null)
    gl.viewport(0, 0, w, h)
    Object.entries(inputs).forEach(([n, t], i) => {
      gl.activeTexture(gl.TEXTURE0 + i)
      gl.bindTexture(gl.TEXTURE_2D, t)
      gl.uniform1i(at(n), i)
    })
    gl.uniform2f(at('size'), w, h)
    for (const [n, v] of Object.entries(values)) {
      if (typeof v === 'number') gl.uniform1f(at(n), v)
      else if (v.length === 2) gl.uniform2fv(at(n), v)
      else if (v.length === 3) gl.uniform3fv(at(n), v)
      else gl.uniform4fv(at(n), v)
    }
    gl.drawArrays(gl.TRIANGLES, 0, 3)
  }

  /** Inks the part of a picture that shows in `region`. `s` is pixels per point; the result covers `region` exactly, rounded up to whole pixels. */
  ink(picture: Picture, region: Box, look: Look, s: number, strength = 1): HTMLCanvasElement {
    const w = Math.max(1, Math.ceil(region.w * s)),
      h = Math.max(1, Math.ceil(region.h * s)),
      out = document.createElement('canvas'),
      placed = placement(picture, region)
    out.width = w
    out.height = h
    const to = out.getContext('2d')!
    if (look === 'original') {
      to.imageSmoothingQuality = 'high'
      to.drawImage(
        picture.asset.image,
        (placed.x - region.x) * s,
        (placed.y - region.y) * s,
        placed.w * s,
        placed.h * s,
      )
      return out
    }
    const { texture, levels } = this.#source(picture.asset.image)
    if (this.canvas.width !== w || this.canvas.height !== h) {
      this.canvas.width = w
      this.canvas.height = h
    }
    this.#room(w, h)
    const [a, b, c, d] = this.#targets,
      code = { original: 0, ink: 1, newsprint: 2, pop: 3, noir: 4, manga: 5 }[look]
    const detail = { pop: 3.4, noir: 2.2, manga: 2 }[look as string] ?? 2.5,
      pitch = { pop: 5.2, newsprint: 2.9, manga: 2.5, noir: 2.8 }[look as string] ?? 3.1,
      sigma = Math.max(0.55, 0.62 * s)
    this.#pass(
      'seat',
      a,
      { src: texture },
      { placed: [(placed.x - region.x) * s, (placed.y - region.y) * s, placed.w * s, placed.h * s] },
    )
    this.#pass('flatten', b, { src: a.texture }, { radius: Math.max(1.5, detail * s * (0.45 + 0.55 * strength)) })
    this.#pass('blur', a, { src: b.texture }, { way: [1, 0], sigma: sigma * 0.8 })
    this.#pass('blur', c, { src: a.texture }, { way: [0, 1], sigma: sigma * 0.8 })
    this.#pass('blur', a, { src: b.texture }, { way: [1, 0], sigma: sigma * 1.9 })
    this.#pass('blur', d, { src: a.texture }, { way: [0, 1], sigma: sigma * 1.9 })
    // The dots are locked to the page, not to the picture, so they never crawl.
    this.#pass(
      'press',
      null,
      { flat_: b.texture, fine: c.texture, wide: d.texture },
      { set: [code, strength, Math.max(2.2, pitch * s), s], phase: [region.x * s, -(region.y + region.h) * s], levels },
    )
    to.drawImage(this.canvas, 0, 0)
    return out
  }
}
