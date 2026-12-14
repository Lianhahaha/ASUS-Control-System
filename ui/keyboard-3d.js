// <keyboard-3d>: the lighting preview as a model you can turn.
//
// Geometry comes from keyboard-layout.js and both textures from the straight-down
// drawings in assets/, so this file only extrudes, lights and animates. Elm sets
// the attributes below and never touches the canvas. Without WebGL 2 the element
// shows its children instead: the same drawings, flat.
//
//   effect     static | breathe | pulse | cycle | wave
//   colour1/2  "r,g,b"     level  0..1     period  seconds     reverse  "true"
(function () {
  "use strict";

  const VERTEX = `#version 300 es
    in vec3 position; in vec3 normal; in float key;
    uniform mat4 view, project; uniform vec2 size; uniform vec3 fit;
    uniform float pressed[${window.KEYBOARD_LAYOUT.keys.length}];
    out vec3 vNormal, vEye; out vec2 uv; flat out float isKey;
    void main() {
      vec3 p = position;
      if (key >= 0.0) p.z -= pressed[int(key)] * 9.0;
      vec4 eye = view * vec4(p, 1.0);
      vEye = eye.xyz; vNormal = mat3(view) * normal;
      uv = vec2(p.x / size.x + 0.5, 0.5 - p.y / size.y);
      isKey = key;
      gl_Position = project * eye;
      gl_Position.xy = (gl_Position.xy / gl_Position.w * fit.x + fit.yz) * gl_Position.w;
    }`;

  const FRAGMENT = `#version 300 es
    precision highp float;
    in vec3 vNormal, vEye; in vec2 uv; flat in float isKey;
    uniform sampler2D caps, light;
    uniform vec3 colour1, colour2; uniform float time, level, period, direction; uniform int effect;
    out vec4 result;
    vec3 hue(float h) {
      return clamp(abs(fract(h + vec3(0.0, 2.0, 1.0) / 3.0) * 6.0 - 3.0) - 1.0, 0.0, 1.0);
    }
    vec3 led() {
      float turn = time / period;
      if (effect == 1) {
        float c = cos(turn * 6.28318);
        return (c > 0.0 ? colour1 : colour2) * smoothstep(0.0, 1.0, abs(c));
      }
      if (effect == 2) return colour1 * (0.5 + 0.5 * cos(time * 2.618));
      if (effect == 3) return hue(turn);
      if (effect == 4) return hue(uv.x * 0.6 - turn * direction);
      return colour1;
    }
    void main() {
      vec3 n = normalize(vNormal), toEye = normalize(-vEye);
      vec3 lamp = normalize(vec3(-0.35, 0.75, 0.75));
      vec3 base = texture(caps, uv).rgb;
      // Brushed metal on the deck; the caps are matt plastic.
      if (isKey < 0.0) base *= 0.96 + 0.08 * fract(sin(floor(uv.x * 1400.0) * 12.9898) * 43758.5453);
      float shine = pow(max(dot(n, normalize(lamp + toEye)), 0.0), 26.0);
      vec3 colour = base * (0.4 + 0.66 * max(dot(n, lamp), 0.0)) + shine * (isKey < 0.0 ? 0.05 : 0.09);
      // A lit LED looks whiter than its colour value.
      vec3 glow = led(); glow = mix(glow, vec3(max(glow.r, max(glow.g, glow.b))), 0.14);
      float through = texture(light, uv).a * level;
      colour = mix(colour, glow, through * 0.92) + glow * through * 0.1;
      result = vec4(colour, 1.0);
    }`;

  const EFFECTS = ["static", "breathe", "pulse", "cycle", "wave"];
  // `zoom` multiplies the fitted size; `x` and `y` slide the zoomed picture, in
  // clip units (the canvas spans -1 to 1).
  const REST = { turn: -0.07, tilt: 0.6, zoom: 1, x: 0, y: 0 };
  const ZOOM = { min: 0.6, max: 4 };
  const CAP_HEIGHT = 18;
  const DECK_DEPTH = 46;

  // ---------------------------------------------------------------- geometry

  // Points and outward normals around a clockwise polygon (y down) whose
  // corners are rounded by `radius`, pulled in by `inset`.
  function ring(outline, radius, inset) {
    const count = outline.length;
    const points = [];
    for (let i = 0; i < count; i++) {
      const p = outline[i];
      const before = outline[(i + count - 1) % count];
      const after = outline[(i + 1) % count];
      const normal = function (a, b) {
        const length = Math.hypot(b[0] - a[0], b[1] - a[1]);
        return [(b[1] - a[1]) / length, (a[0] - b[0]) / length];
      };
      const a = normal(before, p);
      const b = normal(p, after);
      const outer = a[0] * b[1] - a[1] * b[0] >= 0 ? 1 : -1; // -1: inward corner
      const k = (radius * outer) / (1 + a[0] * b[0] + a[1] * b[1]);
      const centre = [p[0] - (a[0] + b[0]) * k, p[1] - (a[1] + b[1]) * k];
      for (let step = 0; step <= 4; step++) {
        const t = step / 4;
        let n = [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
        const length = Math.hypot(n[0], n[1]);
        n = [n[0] / length, n[1] / length];
        const reach = radius * outer - inset;
        points.push([centre[0] + n[0] * reach, centre[1] + n[1] * reach, n[0], n[1]]);
      }
    }
    return points;
  }

  // Stack rings into a closed-top solid. A profile step is
  // [inset, height, upward share of the normal].
  function extrude(out, outline, radius, profile, key, size) {
    const rings = profile.map(function (step) {
      const flat = Math.sqrt(1 - step[2] * step[2]);
      return ring(outline, radius, step[0]).map(function (p) {
        return [p[0] - size[0] / 2, size[1] / 2 - p[1], step[1], p[2] * flat, -p[3] * flat, step[2], key];
      });
    });
    for (let r = 0; r + 1 < rings.length; r++) {
      for (let i = 0; i < rings[r].length; i++) {
        const j = (i + 1) % rings[r].length;
        const a = rings[r][i], b = rings[r][j], c = rings[r + 1][i], d = rings[r + 1][j];
        out.push(...a, ...b, ...c, ...c, ...b, ...d);
      }
    }
    const top = rings[rings.length - 1];
    const centre = [0, 1].map(function (axis) {
      return top.reduce(function (sum, p) { return sum + p[axis]; }, 0) / top.length;
    });
    const hub = [centre[0], centre[1], top[0][2], 0, 0, 1, key];
    top.forEach(function (p, i) {
      const q = top[(i + 1) % top.length];
      out.push(...hub, ...p.slice(0, 3), 0, 0, 1, key, ...q.slice(0, 3), 0, 0, 1, key);
    });
  }

  function buildModel(layout) {
    const out = [];
    const size = [layout.width, layout.height];
    const [w, h] = size;
    extrude(out, [[0, 0], [w, 0], [w, h], [0, h]], 18,
      [[14, -DECK_DEPTH, 0], [0, -DECK_DEPTH + 14, 0], [0, -5, 0.2], [2, -1, 0.75], [6, 0, 1]], -1, size);
    layout.keys.forEach(function (key, index) {
      extrude(out, key.outline, 8,
        [[0, 0, 0], [1, CAP_HEIGHT - 5, 0.2], [2.2, CAP_HEIGHT - 1.5, 0.7], [5, CAP_HEIGHT, 1]], index, size);
    });
    return new Float32Array(out);
  }

  // ------------------------------------------------------------------ camera

  const DISTANCE = 3600;

  // Column-major view matrix: spin the deck about its own up axis, then lean it
  // away from a camera that starts straight above.
  function viewMatrix(turn, tilt) {
    const c = Math.cos(turn), s = Math.sin(turn), ct = Math.cos(tilt), st = Math.sin(tilt);
    return new Float32Array([
      c, s * ct, -s * st, 0,
      -s, c * ct, -c * st, 0,
      0, st, ct, 0,
      0, 0, -DISTANCE, 1
    ]);
  }

  function projectionMatrix(aspect) {
    const f = 3, near = 1000, far = 7000;
    return new Float32Array([f / aspect, 0, 0, 0, 0, f, 0, 0, 0, 0, (far + near) / (near - far), -1,
      0, 0, (2 * far * near) / (near - far), 0]);
  }

  // Scale and centre whatever the camera sees so the model always fills the
  // canvas and never leaves it, at any angle.
  function fitToCanvas(view, project, size) {
    const low = [Infinity, Infinity], high = [-Infinity, -Infinity];
    for (const x of [-size[0] / 2, size[0] / 2]) for (const y of [-size[1] / 2, size[1] / 2])
      for (const z of [-DECK_DEPTH, CAP_HEIGHT]) {
        const eye = [0, 1, 2].map(function (r) { return view[r] * x + view[4 + r] * y + view[8 + r] * z + view[12 + r]; });
        [(eye[0] * project[0]) / -eye[2], (eye[1] * project[5]) / -eye[2]].forEach(function (v, axis) {
          low[axis] = Math.min(low[axis], v);
          high[axis] = Math.max(high[axis], v);
        });
      }
    const scale = 1.94 / Math.max(high[0] - low[0], high[1] - low[1]);
    return [scale, (-(low[0] + high[0]) / 2) * scale, (-(low[1] + high[1]) / 2) * scale];
  }

  // ---------------------------------------------------------------- element

  const STYLE = `
    :host { display: block; position: relative; }
    canvas { display: none; width: 100%; height: 100%; border-radius: 10px; cursor: grab; touch-action: none; }
    canvas:active { cursor: grabbing; }
    canvas:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
    button { position: absolute; right: var(--s3); bottom: var(--s3); height: var(--control); padding: 0 var(--s4); border: 0;
      border-radius: var(--radius); background: var(--raised); color: var(--ink); font: inherit; font-weight: 550; }
    button:hover { background: var(--raised-hover); }
    button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px; }
    button[hidden] { display: none; }
    :host(.ready) canvas { display: block; }
    :host(.ready) slot { display: none; }`;

  const reducedMotion = window.matchMedia("(prefers-reduced-motion: reduce)");

  class Keyboard3D extends HTMLElement {
    static get observedAttributes() {
      return ["effect", "colour1", "colour2", "level", "period", "reverse"];
    }

    constructor() {
      super();
      const root = this.attachShadow({ mode: "open" });
      root.innerHTML = `<style>${STYLE}</style><slot></slot>
        <canvas tabindex="0" role="img" aria-label="Keyboard preview. Drag, or use the arrow keys, to turn it. Scroll, or use plus and minus, to zoom."></canvas>
        <button type="button" hidden>Reset view</button>`;
      this.canvas = root.querySelector("canvas");
      this.resetButton = root.querySelector("button");
      this.layout = window.KEYBOARD_LAYOUT;
      this.size = [this.layout.width, this.layout.height];
      this.pressed = new Float32Array(this.layout.keys.length);
      this.held = new Set();
      this.camera = { ...REST };
      this.goal = { ...REST };
      this.clock = 0;
      this.frame = 0;
      this.lit = 0;
      this.tick = this.tick.bind(this);
      this.wake = this.wake.bind(this);
      this.onKeyDown = this.onKeyDown.bind(this);
      this.onKeyUp = this.onKeyUp.bind(this);
      this.onBlur = this.onBlur.bind(this);
      this.listen();
    }

    connectedCallback() {
      window.addEventListener("keydown", this.onKeyDown);
      window.addEventListener("keyup", this.onKeyUp);
      window.addEventListener("blur", this.onBlur);
      window.addEventListener("focus", this.wake);
      document.addEventListener("visibilitychange", this.wake);
      this.resizes = new ResizeObserver(this.wake);
      this.resizes.observe(this);
      this.start().catch((error) => {
        console.warn("3D keyboard unavailable, showing the flat one:", error);
        this.classList.remove("ready");
      });
    }

    disconnectedCallback() {
      window.removeEventListener("keydown", this.onKeyDown);
      window.removeEventListener("keyup", this.onKeyUp);
      window.removeEventListener("blur", this.onBlur);
      window.removeEventListener("focus", this.wake);
      document.removeEventListener("visibilitychange", this.wake);
      this.resizes.disconnect();
      cancelAnimationFrame(this.frame);
      this.frame = 0;
      // Browsers cap live contexts, and this page is opened again and again.
      const lose = this.gl && this.gl.getExtension("WEBGL_lose_context");
      this.gl = null;
      if (lose) lose.loseContext();
    }

    attributeChangedCallback() {
      this.wake();
    }

    async start() {
      const gl = this.canvas.getContext("webgl2", { alpha: true, antialias: true });
      if (!gl) throw new Error("no WebGL 2");
      const images = await Promise.all(["caps", "light"].map(async function (name) {
        const image = new Image();
        image.src = "assets/keyboard-" + name + ".svg";
        await image.decode();
        return image;
      }));
      if (!this.isConnected) return;

      const program = gl.createProgram();
      [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]].forEach(function (part) {
        const shader = gl.createShader(part[0]);
        gl.shaderSource(shader, part[1]);
        gl.compileShader(shader);
        if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(shader));
        gl.attachShader(program, shader);
      });
      gl.linkProgram(program);
      if (!gl.getProgramParameter(program, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(program));
      gl.useProgram(program);

      const model = buildModel(this.layout);
      this.vertexCount = model.length / 7;
      gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
      gl.bufferData(gl.ARRAY_BUFFER, model, gl.STATIC_DRAW);
      [["position", 3, 0], ["normal", 3, 12], ["key", 1, 24]].forEach(function (field) {
        const slot = gl.getAttribLocation(program, field[0]);
        gl.enableVertexAttribArray(slot);
        gl.vertexAttribPointer(slot, field[1], gl.FLOAT, false, 28, field[2]);
      });

      const limit = gl.getParameter(gl.MAX_TEXTURE_SIZE);
      const width = Math.min(limit, this.size[0] * 2);
      const height = Math.round((width * this.size[1]) / this.size[0]);
      const anisotropy = gl.getExtension("EXT_texture_filter_anisotropic");
      images.forEach(function (image, unit) {
        const sheet = document.createElement("canvas");
        sheet.width = width;
        sheet.height = height;
        sheet.getContext("2d").drawImage(image, 0, 0, width, height);
        gl.activeTexture(gl.TEXTURE0 + unit);
        gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
        gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, sheet);
        gl.generateMipmap(gl.TEXTURE_2D);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
        if (anisotropy) gl.texParameterf(gl.TEXTURE_2D, anisotropy.TEXTURE_MAX_ANISOTROPY_EXT, 8);
      });

      this.at = {};
      ["view", "project", "size", "fit", "pressed", "caps", "light", "colour1", "colour2", "time", "level",
        "period", "direction", "effect"].forEach((name) => {
        this.at[name] = gl.getUniformLocation(program, name);
      });
      gl.uniform1i(this.at.caps, 0);
      gl.uniform1i(this.at.light, 1);
      gl.uniform2f(this.at.size, this.size[0], this.size[1]);
      gl.enable(gl.DEPTH_TEST);

      this.gl = gl;
      this.canvas.addEventListener("webglcontextlost", () => {
        this.gl = null;
        this.classList.remove("ready");
      });
      this.classList.add("ready");
      // Swing in from overhead once, which also shows that it turns.
      if (!reducedMotion.matches) Object.assign(this.camera, { turn: -0.5, tilt: 0.15 });
      this.wake();
    }

    wake() {
      if (this.gl && !this.frame) {
        this.last = 0;
        this.frame = requestAnimationFrame(this.tick);
      }
    }

    tick(now) {
      this.frame = 0;
      if (!this.gl) return;
      const step = this.last ? Math.min(0.05, (now - this.last) / 1000) : 1 / 60;
      this.last = now;

      const ease = reducedMotion.matches ? 1 : 1 - Math.exp(-step * 9);
      let moving = false;
      Object.keys(REST).forEach((axis) => {
        const gap = this.goal[axis] - this.camera[axis];
        if (Math.abs(gap) > 0.0005) {
          this.camera[axis] += gap * ease;
          moving = true;
        } else this.camera[axis] = this.goal[axis];
      });
      const level = Number(this.getAttribute("level"));
      if (Math.abs(level - this.lit) > 0.004) {
        this.lit += (level - this.lit) * ease;
        moving = true;
      } else this.lit = level;
      this.layout.keys.forEach((key, index) => {
        const goal = this.held.has(key.code) ? 1 : 0;
        if (Math.abs(goal - this.pressed[index]) > 0.01) {
          this.pressed[index] += (goal - this.pressed[index]) * (1 - Math.exp(-step * 30));
          moving = true;
        } else this.pressed[index] = goal;
      });

      const effect = this.getAttribute("effect");
      // Plays under reduced motion too: it shows what the keyboard itself is
      // doing, and a still picture of Rainbow Cycle is just a wrong colour.
      const playing = effect !== "static" && level > 0 && document.hasFocus() &&
        document.visibilityState === "visible";
      if (playing) this.clock += step;

      this.draw(effect);
      if (moving || playing) this.frame = requestAnimationFrame(this.tick);
    }

    draw(effect) {
      const gl = this.gl;
      const ratio = Math.min(2, window.devicePixelRatio || 1);
      const width = Math.round(this.canvas.clientWidth * ratio);
      const height = Math.round(this.canvas.clientHeight * ratio);
      if (!width || !height) return;
      if (this.canvas.width !== width || this.canvas.height !== height) {
        this.canvas.width = width;
        this.canvas.height = height;
      }
      gl.viewport(0, 0, width, height);
      gl.clearColor(0, 0, 0, 0);
      gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);

      const view = viewMatrix(this.camera.turn, this.camera.tilt);
      const project = projectionMatrix(width / height);
      const colour = (name) => this.getAttribute(name).split(",").map(function (v) { return v / 255; });
      gl.uniformMatrix4fv(this.at.view, false, view);
      gl.uniformMatrix4fv(this.at.project, false, project);
      const { zoom, x, y } = this.camera;
      const [scale, left, up] = fitToCanvas(view, project, this.size);
      gl.uniform3f(this.at.fit, scale * zoom, left * zoom + x, up * zoom + y);
      gl.uniform1fv(this.at.pressed, this.pressed);
      gl.uniform3fv(this.at.colour1, colour("colour1"));
      gl.uniform3fv(this.at.colour2, colour("colour2"));
      gl.uniform1f(this.at.time, this.clock);
      gl.uniform1f(this.at.level, this.lit);
      gl.uniform1f(this.at.period, Number(this.getAttribute("period")) || 7);
      gl.uniform1f(this.at.direction, this.getAttribute("reverse") === "true" ? -1 : 1);
      gl.uniform1i(this.at.effect, Math.max(0, EFFECTS.indexOf(effect)));
      gl.drawArrays(gl.TRIANGLES, 0, this.vertexCount);
    }

    // ------------------------------------------------------------- controls

    turnBy(turn, tilt) {
      this.goal.turn += turn;
      this.goal.tilt = Math.max(0, Math.min(1.35, this.goal.tilt + tilt));
      this.resetButton.hidden = false;
      this.wake();
    }

    // Zoom by `factor`, keeping whatever is at (x, y) in clip units in place.
    zoomBy(factor, x, y) {
      const goal = this.goal;
      const zoom = Math.max(ZOOM.min, Math.min(ZOOM.max, goal.zoom * factor));
      const change = zoom / goal.zoom;
      // Never slide further than it takes to bring an edge into view.
      const reach = Math.max(0, zoom - 1);
      const slide = function (at, from) {
        return Math.max(-reach, Math.min(reach, at - (at - from) * change));
      };
      goal.x = slide(x, goal.x);
      goal.y = slide(y, goal.y);
      goal.zoom = zoom;
      this.resetButton.hidden = false;
      this.wake();
    }

    listen() {
      let from = null;
      this.canvas.addEventListener("pointerdown", (event) => {
        if (event.button !== 0) return;
        this.canvas.setPointerCapture(event.pointerId);
        from = [event.clientX, event.clientY];
      });
      this.canvas.addEventListener("pointermove", (event) => {
        if (!from) return;
        this.turnBy((event.clientX - from[0]) * 0.007, (from[1] - event.clientY) * 0.007);
        from = [event.clientX, event.clientY];
      });
      ["pointerup", "pointercancel"].forEach((name) => {
        this.canvas.addEventListener(name, function () { from = null; });
      });
      this.canvas.addEventListener("wheel", (event) => {
        event.preventDefault();
        // A notch arrives as pixels, lines or pages depending on the device.
        const pixels = event.deltaY * [1, 18, 120][event.deltaMode];
        const box = this.canvas.getBoundingClientRect();
        this.zoomBy(Math.exp(-Math.max(-160, Math.min(160, pixels)) * 0.002),
          ((event.clientX - box.left) / box.width) * 2 - 1,
          1 - ((event.clientY - box.top) / box.height) * 2);
      }, { passive: false });
      this.canvas.addEventListener("keydown", (event) => {
        const zoom = { "+": 1.2, "=": 1.2, "-": 1 / 1.2 }[event.key];
        if (zoom && !event.ctrlKey) {
          event.preventDefault();
          this.zoomBy(zoom, 0, 0);
          return;
        }
        const move = { ArrowLeft: [-0.14, 0], ArrowRight: [0.14, 0], ArrowUp: [0, 0.12], ArrowDown: [0, -0.12] }[event.key];
        if (!move || event.ctrlKey) return;
        event.preventDefault();
        this.turnBy(move[0], move[1]);
      });
      this.resetButton.addEventListener("click", () => {
        // Unwind whole turns so it takes the short way back.
        this.camera.turn = Math.atan2(Math.sin(this.camera.turn), Math.cos(this.camera.turn));
        this.goal = { ...REST };
        this.resetButton.hidden = true;
        this.canvas.focus({ preventScroll: true });
        this.wake();
      });
    }

    // Keys typed on the real keyboard go down on the model too.
    onKeyDown(event) {
      this.held.add(event.code);
      this.wake();
    }

    onKeyUp(event) {
      this.held.delete(event.code);
      this.wake();
    }

    onBlur() {
      this.held.clear();
      this.wake();
    }
  }

  customElements.define("keyboard-3d", Keyboard3D);
})();
