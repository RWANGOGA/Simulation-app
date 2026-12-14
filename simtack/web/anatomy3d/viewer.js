// Real 3D BodyParts3D tap-to-region picking. This same file serves two
// purposes: (1) opened directly in a browser, it's a standalone validation
// harness — same test-first pattern this codebase already used for the 2D
// zoom kits (hand_tap.html, foot_tap.html, etc.); (2) embedded in an
// `<iframe>` by the Flutter app's Anatomy3DTapView, it's the real
// patient-facing 3D body.
//
// On a successful tap this posts a message to the PARENT window via
// `window.parent.postMessage` — `{type:'atomybridge-bodypart', part: <one
// of the 14 KB region strings>, partName, x, y}` — which
// web_interop_web.dart listens for via a `message` event.
//
// This matters specifically because of the iframe boundary: an earlier
// version of this file used `window.dispatchEvent(new CustomEvent(...))`,
// which only reaches listeners on the SAME window. An iframe has its own
// separate `window` object from the page embedding it, so that dispatch
// never reached the parent Flutter app at all — every tap resolved
// correctly inside this file (visible in the debug panel), but nothing
// outside the iframe ever found out. `postMessage` is the correct
// mechanism for crossing that boundary; a plain DOM event is not.
//
// `?embedded=1` (set automatically by Anatomy3DTapView) hides the debug
// panel (model dropdown, skin toggle, status/result text) — that's
// developer-facing UI for testing this file standalone, not something a
// patient should see once gender has already been chosen on the previous
// screen and postMessage is doing the real reporting.

import * as THREE from './vendor/three/three.module.js';
import { OrbitControls } from './vendor/three/addons/controls/OrbitControls.js';
import { MeshoptDecoder } from './vendor/three/addons/libs/meshopt_decoder.module.js';
import { resolveKbRegion } from './region-map.js';

// This is a general pain-triage app, not an anatomy course — reproductive
// organs and the pregnancy/placenta reference set (the latter hidden by
// default even in the upstream human-atlas viewer itself) have no
// corresponding KB region and aren't appropriate to surface by default, so
// they're skipped entirely rather than just hidden.
const EXCLUDED_SYSTEMS = new Set(['reproductive', 'pregnancy']);

// A few vessels/nerves that directly serve reproductive organs are tagged
// under their own system (e.g. "Deep dorsal vein of penis" is 'venous',
// not 'reproductive') rather than the organ's system, so the exclusion
// above alone still leaves them poking through the skin surface. Catch
// those by name instead, on top of the system-level exclusion.
const EXCLUDED_NAME_PATTERN = /\b(penis|scrotum|testis|testicle|epididymis|vas deferens|spermatic|prepuce|glans|seminal vesicle)\b/i;

const statusEl = document.getElementById('status');
const resultEl = document.getElementById('result');
const genderSelect = document.getElementById('gender');
const skinToggle = document.getElementById('skin-toggle');
const loadingOverlay = document.getElementById('loading-overlay');
const loadingProgressEl = document.getElementById('loading-progress');
const layerButtons = Array.from(document.querySelectorAll('[data-layer]'));

// Which anatomy layer the patient is looking at. Skin is the default because
// it is the body they recognise; muscles/veins/arteries are one tap away and
// the geometry is already in the atlas — it used to be hidden behind a debug
// panel that embedded mode removed entirely.
let activeLayer = 'skin';

function visibleForSystem(system) {
  switch (activeLayer) {
    case 'muscles': return system === 'muscular';
    case 'veins': return system === 'venous';
    case 'arteries': return system === 'arterial';
    // "All" is a cut-away view: every internal system is shown, while the
    // skin stays only as a faint outline. Leaving skin fully opaque here made
    // the button look broken — the patient saw a normal body with a few red
    // slivers poking through, not all of the anatomy.
    case 'all': return system !== 'integumentary' || skinToggle.checked;
    default: return system === 'integumentary' && skinToggle.checked;
  }
}

// Anatomy3DTapView passes ?embedded=1 for the real patient-facing view —
// this debug panel (model dropdown, skin toggle, raw status/result text)
// is developer-facing, for testing this file standalone; a patient has
// already picked their gender on the previous screen and doesn't need or
// want to see internal picking debug output.
if (new URLSearchParams(location.search).get('embedded') === '1') {
  document.getElementById('panel').hidden = true;
}

const SYSTEM_COLORS = {
  skeletal: '#e2d9ba', muscular: '#a85b50', cardiac: '#b96760',
  sensory: '#b0c8ce', arterial: '#c05245', venous: '#527c9f',
  nervous: '#d8b565', respiratory: '#b98991', digestive: '#b8916b',
  urinary: '#b47961', lymphatic: '#879f7c', endocrine: '#c5a09a',
  reproductive: '#bda098', integumentary: '#e8c39e', connective: '#aec3bb',
  mammary: '#d8bd82', pregnancy: '#b88380',
};

const scene = new THREE.Scene();
scene.background = new THREE.Color('#f2f3f3');

// Ensure we have valid dimensions (iframe may have 0 size initially)
function getValidDimensions() {
  const w = innerWidth || 300;
  const h = innerHeight || 400;
  return { width: w, height: h };
}

const dims = getValidDimensions();
const camera = new THREE.PerspectiveCamera(34, dims.width / dims.height, 0.01, 100);
const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
renderer.setSize(dims.width, dims.height);
renderer.outputColorSpace = THREE.SRGBColorSpace;
document.getElementById('canvas-host').appendChild(renderer.domElement);

const controls = new OrbitControls(camera, renderer.domElement);
controls.enableDamping = true;
controls.target.set(0, 0.9, 0);
camera.position.set(1.2, 1.1, 2.6);
controls.update();

scene.add(new THREE.HemisphereLight(0xffffff, 0xa7acb2, 1.1));
const key = new THREE.DirectionalLight(0xfffaf4, 2.2);
key.position.set(-2, 4, 3);
scene.add(key);
const rim = new THREE.DirectionalLight(0xe9f0ff, 1.4);
rim.position.set(2, 2, -3);
scene.add(rim);

let currentMeshes = [];
let currentParts = [];
let overallBounds = null;
let modestyPatch = null;
// A gender switch (or a background upgrade starting late) must never let an
// older load keep adding meshes after the newer one has cleared the scene.
// Every await inside loadAtlas re-checks this token.
let loadToken = 0;

// Declared here, ahead of the marker-mesh helpers further down, because
// clearScene() reads it and clearScene() runs synchronously inside the
// very first loadAtlas() call below (before any `await`) — if this were
// declared after that call, as it originally was, referencing a `const`
// still in its temporal dead zone threw
// "can't access lexical declaration 'markerMeshes' before initialization"
// on every single page load, which aborted the whole load and was the
// real cause of the 3D body failing to load (unrelated to network).
const markerMeshes = new Map(); // id -> THREE.Mesh

// The male model's genital anatomy is sculpted directly into the skin
// surface mesh itself (confirmed: excluding the reproductive-system organs
// and their vessels, above, left it fully visible — it isn't a separate
// mesh poking through, it's part of "Skin" itself). That can't be excluded
// the way separate organs can, so instead this covers that exact spot with
// a plain skin-toned patch.
//
// The real anatomy's own measured bounding box (organs + pubic hair,
// unioned directly from atlas.json) is x:[-0.0618,0.0600]
// y:[0.7679,0.9070] z:[-0.0451,0.1009] — note the z range: to hide the
// front-most point (z=0.1009) the patch's own front face must reach at
// least that far forward, or the real geometry simply pokes out past it
// and stays fully visible (this is exactly what happened when depth was
// cut to 0.07 centered near z=0.02 — its front face only reached z=0.055,
// short of 0.1009, so it sat fully hidden inside the body with no visible
// effect at all). Depth is therefore kept close to the real z-span. Width
// and height, which had generous padding before, are tightened down to a
// small margin over the measured footprint instead — that's the axis
// where an earlier attempt was genuinely oversized.
const MODESTY_PATCH_BOUNDS = {
  center: [-0.0009, 0.8375, 0.028],
  size: [0.10, 0.145, 0.15],
};

function addModestyPatch(skinColor) {
  const geometry = new THREE.SphereGeometry(0.5, 24, 16);
  const material = new THREE.MeshStandardMaterial({ color: skinColor, metalness: 0.05, roughness: 0.6 });
  const mesh = new THREE.Mesh(geometry, material);
  mesh.scale.set(...MODESTY_PATCH_BOUNDS.size);
  mesh.position.set(...MODESTY_PATCH_BOUNDS.center);
  // Deliberately not pushed into currentMeshes — it must stay untappable
  // (invisible to the raycaster) so a tap there passes through to the real
  // skin surface underneath and resolves via the normal region logic.
  scene.add(mesh);
  modestyPatch = mesh;
}

async function decodeChunk(chunk) {
  const requestedUrl = chunk.gzip || chunk.url;
  const res = await fetch(requestedUrl);
  // Report the URL actually requested, not always chunk.url — this
  // previously showed "Failed to fetch .../body-0.bin" even when the real
  // (gzip) request was what failed, which sent debugging in the wrong
  // direction once.
  if (!res.ok) throw new Error(`Failed to fetch ${requestedUrl} (${res.status})`);
  const payload = await res.arrayBuffer();
  const sig = new Uint8Array(payload, 0, 2);
  const isGzip = sig[0] === 0x1f && sig[1] === 0x8b;
  if (!isGzip) return payload;
  const stream = new Blob([payload]).stream().pipeThrough(new DecompressionStream('gzip'));
  return await new Response(stream).arrayBuffer();
}

function computeOverallBounds(parts) {
  const min = [Infinity, Infinity, Infinity];
  const max = [-Infinity, -Infinity, -Infinity];
  for (const p of parts) {
    for (let i = 0; i < 3; i++) {
      min[i] = Math.min(min[i], p.bounds[0][i]);
      max[i] = Math.max(max[i], p.bounds[1][i]);
    }
  }
  return [min, max];
}

function disposeMeshes(meshes) {
  for (const mesh of meshes) {
    mesh.geometry.dispose();
    // Layer meshes share one material per body system; those are released
    // together when the body changes (see resetLayers), not mesh by mesh.
    if (!mesh.userData.sharedMaterial) mesh.material.dispose();
    scene.remove(mesh);
  }
}

function disposeModesty() {
  if (!modestyPatch) return;
  modestyPatch.geometry.dispose();
  modestyPatch.material.dispose();
  scene.remove(modestyPatch);
  modestyPatch = null;
}

function clearScene() {
  disposeMeshes(currentMeshes);
  currentMeshes = [];
  currentParts = [];
  overallBounds = null;
  // Markers are positioned relative to this specific body's geometry —
  // switching model/gender invalidates them, so clear rather than leave
  // stale markers floating at the old body's coordinates.
  for (const mesh of markerMeshes.values()) scene.remove(mesh);
  markerMeshes.clear();
  disposeModesty();
}

async function loadAtlas(name, options = {}) {
  const lite = options.lite === true;
  const quiet = options.quiet === true;
  const token = ++loadToken;
  const female = name === 'female';
  const manifest = lite
    ? (female ? 'models/atlas-lite-female.json' : 'models/atlas-lite-male.json')
    : (female ? 'models/atlas-female.json' : 'models/atlas.json');

  if (!quiet) {
    statusEl.textContent = `Loading ${name} atlas…`;
    loadingOverlay.classList.remove('hidden');
    loadingProgressEl.textContent = '';
    clearScene();
  }
  // A quiet upgrade keeps the already-visible body until every new mesh is
  // built, then swaps in one frame. Clearing first would leave the patient
  // staring at an empty canvas for the several seconds a full atlas needs.
  const previousMeshes = quiet ? currentMeshes : [];
  const newMeshes = [];
  resultEl.textContent = '(no tap yet)';

  performance.mark(`atomybridge-${lite ? 'lite' : 'full'}-start`);
  const atlas = await (await fetch(manifest)).json();
  if (token !== loadToken) return;

  // Build a lookup once instead of scanning all parts per chunk (O(parts)
  // per chunk was fine at this scale, but grouping up front keeps chunk
  // processing strictly proportional to that chunk's own part count).
  const partsByChunk = new Map();
  atlas.parts.forEach((p, i) => {
    const list = partsByChunk.get(p.chunk) ?? [];
    list.push(i);
    partsByChunk.set(p.chunk, list);
  });

  let loaded = 0;
  const addChunkGeometry = (chunkIndex, buffer) => {
    if (token !== loadToken) return;
    for (const i of partsByChunk.get(chunkIndex) ?? []) {
      const p = atlas.parts[i];
      if (EXCLUDED_SYSTEMS.has(p.system) || EXCLUDED_NAME_PATTERN.test(p.name)) continue;
      const geometry = new THREE.BufferGeometry();
      geometry.setAttribute('position', new THREE.BufferAttribute(new Float32Array(buffer, p.positions, p.vertexCount * 3), 3));
      geometry.setAttribute('normal', new THREE.BufferAttribute(new Int16Array(buffer, p.normals, p.vertexCount * 3), 3, true));
      geometry.setIndex(new THREE.BufferAttribute(new Uint32Array(buffer, p.indices, p.indexCount), 1));
      const material = new THREE.MeshStandardMaterial({
        color: SYSTEM_COLORS[p.system] || '#c9b7a6',
        metalness: 0.05,
        roughness: 0.6,
        side: THREE.DoubleSide,
        // Skin can be faded in the "All" layer. Setting this once here, rather
        // than toggling material.transparent while rendering, avoids a shader
        // recompile every time the patient taps a layer button.
        transparent: p.system === 'integumentary',
      });
      const mesh = new THREE.Mesh(geometry, material);
      mesh.userData.partIndex = i;
      mesh.visible = visibleForSystem(p.system);
      mesh.userData.system = p.system;
      // Deliberately not added to the scene yet. A quiet upgrade used to add
      // each mesh as its chunk arrived, so a failed or interrupted download
      // left a half-body (often a single limb) floating over the old one. The
      // scene is only touched after every chunk has decoded successfully.
      newMeshes.push(mesh);
    }
    loaded++;
    if (!quiet) {
      statusEl.textContent = `Loading ${name} atlas… chunk ${loaded}/${atlas.chunks.length}`;
      loadingProgressEl.textContent = `${Math.round((loaded / atlas.chunks.length) * 100)}%`;
    }
  };

  // Three concurrent fetch/decode workers, matching the proven upstream
  // loader — sequential one-at-a-time loading (the first version of this
  // harness) measurably serializes network + DecompressionStream + geometry
  // build time per chunk instead of overlapping them.
  let cursor = 0;
  try {
    await Promise.all(Array.from({ length: 3 }, async () => {
      while (cursor < atlas.chunks.length) {
        const chunkIndex = cursor++;
        const buffer = await decodeChunk(atlas.chunks[chunkIndex]);
        addChunkGeometry(chunkIndex, buffer);
      }
    }));
  } catch (error) {
    // A partial atlas must never be mistaken for a complete one: dispose the
    // meshes that did decode and leave the previous body (and its part list)
    // untouched, so taps still resolve against what is actually on screen.
    disposeMeshes(newMeshes);
    throw error;
  }
  if (token !== loadToken) {
    disposeMeshes(newMeshes);
    return;
  }
  if (quiet) {
    disposeMeshes(previousMeshes);
    disposeModesty();
  }
  // Publish the manifest and geometry together, only after the whole atlas
  // decoded. Assigning these before the chunks arrived meant a failed upgrade
  // could leave tap resolution pointing at the new atlas while the old meshes
  // were still on screen.
  currentParts = atlas.parts;
  overallBounds = computeOverallBounds(atlas.parts);
  for (const mesh of newMeshes) scene.add(mesh);
  currentMeshes = newMeshes;
  if (name !== 'female') {
    addModestyPatch(SYSTEM_COLORS.integumentary);
    modestyPatch.visible = visibleForSystem('integumentary');
  }
  applyLayerVisibility();
  performance.mark(`atomybridge-${lite ? 'lite' : 'full'}-ready`);
  statusEl.textContent = `${name} atlas loaded — ${currentParts.length} parts, ${currentMeshes.length} meshes.`;
  if (!quiet) loadingOverlay.classList.add('hidden');
}

function applyLayerVisibility() {
  for (const mesh of currentMeshes) {
    mesh.visible = visibleForSystem(mesh.userData.system);
    if (mesh.userData.system !== 'integumentary') continue;
    const fade = activeLayer === 'all';
    mesh.material.opacity = fade ? 0.16 : 1;
    // Without depthWrite off, a nearly transparent skin still hides the
    // vessels behind it in the depth buffer.
    mesh.material.depthWrite = !fade;
  }
  // The modesty patch is opaque skin. In the cut-away "All" view it would sit
  // in front of the pelvic anatomy as a solid blob, so it only belongs to the
  // skin layer.
  if (modestyPatch) {
    modestyPatch.visible =
      visibleForSystem('integumentary') && activeLayer !== 'all';
  }
  for (const button of layerButtons) {
    button.classList.toggle('selected', button.dataset.layer === activeLayer);
  }
}

skinToggle.addEventListener('change', applyLayerVisibility);
for (const button of layerButtons) {
  button.addEventListener('click', () => {
    activeLayer = button.dataset.layer;
    applyLayerVisibility();
    ensureLayers(LAYERS_FOR[activeLayer]);
    updateLayerStatus();
  });
}

// ---------------------------------------------------------------------------
// Layer packs
//
// The skin is the lite atlas above. Muscles, veins, arteries and the deeper
// structures live in separate packs (see scripts/build_anatomy_layers.py), each
// at two detail levels:
//
//   lo  roughly a fifth of the triangles — well under 1 MB for each of
//       veins, arteries and muscles — shown the moment it arrives;
//   hi  full detail, swapped in quietly afterwards, part by part.
//
// Tapping a layer fetches only that layer. Everything else is prefetched in the
// background, in the order a patient is most likely to ask for it, and every
// file is also warmed into the offline cache by the Flutter app, so the same
// packs serve online and offline use.
// ---------------------------------------------------------------------------

const LAYERS_FOR = {
  skin: [],
  muscles: ['muscles'],
  veins: ['veins'],
  arteries: ['arteries'],
  all: ['veins', 'arteries', 'muscles', 'deep'],
};
const LAYER_LABEL = {
  muscles: 'muscles', veins: 'veins', arteries: 'arteries', deep: 'deeper structures',
};
// Cheap first so every layer button works quickly, then the detail.
const PREFETCH_ORDER = [
  ['veins', 'lo'], ['arteries', 'lo'], ['muscles', 'lo'],
  ['veins', 'hi'], ['arteries', 'hi'], ['muscles', 'hi'],
  ['deep', 'lo'], ['deep', 'hi'],
];

const layerStatusEl = document.getElementById('layer-status');
const sharedMaterials = new Map();
let layerToken = 0;
let layers = null; // { token, name, manifest, base, packs, meshByPart }

function sharedMaterial(system) {
  let material = sharedMaterials.get(system);
  if (!material) {
    material = new THREE.MeshStandardMaterial({
      color: SYSTEM_COLORS[system] || '#c9b7a6',
      metalness: 0.05,
      roughness: 0.6,
      side: THREE.DoubleSide,
    });
    sharedMaterials.set(system, material);
  }
  return material;
}

function resetLayers() {
  layerToken++;
  layers = null;
  for (const material of sharedMaterials.values()) material.dispose();
  sharedMaterials.clear();
  if (layerStatusEl) layerStatusEl.hidden = true;
}

// Rebuilds one mesh from its meshopt streams: positions are uint16 inside the
// part's own bounds, normals are int16 with their low bits dropped.
function buildLayerMesh(manifest, part, record, bytes, partIndex) {
  const stride = manifest.vertexStride;
  const vertices = new Uint8Array(record.vertexCount * stride);
  MeshoptDecoder.decodeGltfBuffer(
    vertices, record.vertexCount, stride,
    bytes.subarray(record.vertexOffset, record.vertexOffset + record.vertexBytes),
    'ATTRIBUTES', 'NONE');
  const indexBytes = new Uint8Array(record.indexCount * record.indexSize);
  MeshoptDecoder.decodeGltfBuffer(
    indexBytes, record.indexCount, record.indexSize,
    bytes.subarray(record.indexOffset, record.indexOffset + record.indexBytes),
    'TRIANGLES', 'NONE');

  const u16 = new Uint16Array(vertices.buffer);
  const i16 = new Int16Array(vertices.buffer);
  const top = (1 << manifest.positionBits) - 1;
  const shift = manifest.normalShift;
  const [lo, hi] = part.bounds;
  const scale = [0, 1, 2].map((k) => ((hi[k] - lo[k]) || 1) / top);
  const positions = new Float32Array(record.vertexCount * 3);
  const normals = new Int16Array(record.vertexCount * 3);
  const words = stride / 2;
  for (let v = 0; v < record.vertexCount; v++) {
    const base = v * words;
    for (let k = 0; k < 3; k++) {
      positions[v * 3 + k] = lo[k] + u16[base + k] * scale[k];
      normals[v * 3 + k] = i16[base + 4 + k] << shift;
    }
  }

  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  geometry.setAttribute('normal', new THREE.BufferAttribute(normals, 3, true));
  const indices = record.indexSize === 2
    ? new Uint16Array(indexBytes.buffer)
    : new Uint32Array(indexBytes.buffer);
  geometry.setIndex(new THREE.BufferAttribute(indices, 1));

  const mesh = new THREE.Mesh(geometry, sharedMaterial(part.system));
  mesh.userData.partIndex = partIndex;
  mesh.userData.system = part.system;
  mesh.userData.sharedMaterial = true;
  mesh.visible = visibleForSystem(part.system);
  return mesh;
}

function packEntry(layer, level) {
  return layers?.packs.get(`${layer}:${level}`);
}

// Loads one pack (a layer at one detail level) once; later calls share it. A
// failure is remembered so the patient sees why, and forgotten on the next
// tap so a reconnect can fix it.
function loadPack(layer, level) {
  const state = layers;
  if (!state) return Promise.resolve();
  const key = `${layer}:${level}`;
  const existing = state.packs.get(key);
  if (existing && existing.status !== 'failed') return existing.promise;

  const chunk = state.manifest.chunks.find((c) => c.layer === layer && c.level === level);
  if (!chunk) return Promise.resolve();
  const entry = { status: 'loading', error: null };
  entry.promise = (async () => {
    performance.mark(`atomybridge-${layer}-${level}-start`);
    // Full detail must never land before the coarse mesh it replaces, or the
    // late coarse pack would overwrite it.
    if (level === 'hi') await loadPack(layer, 'lo');
    await MeshoptDecoder.ready;
    const bytes = new Uint8Array(await decodeChunk(chunk));
    if (state.token !== layerToken) return;

    // Build in slices so a large pack never freezes rotating or tapping: after
    // about 10 ms of work, hand the thread back to the browser.
    const built = [];
    let sliceStart = performance.now();
    const parts = state.manifest.parts;
    for (let i = 0; i < parts.length; i++) {
      const part = parts[i];
      if (part.layer !== layer) continue;
      const record = level === 'lo' ? part.lo : part.hi;
      if (!record) continue;
      built.push([i, buildLayerMesh(state.manifest, part, record, bytes, state.base + i)]);
      if (performance.now() - sliceStart > 10) {
        await new Promise((resolve) => setTimeout(resolve, 0));
        if (state.token !== layerToken) break;
        sliceStart = performance.now();
      }
    }
    if (state.token !== layerToken) {
      disposeMeshes(built.map(([, mesh]) => mesh));
      return;
    }

    // Swap detail in one step: the coarse mesh of a part is replaced by its
    // full one in the same frame, so nothing flickers or goes missing.
    const replaced = new Set();
    for (const [i, mesh] of built) {
      const previous = state.meshByPart.get(i);
      if (previous) replaced.add(previous);
      state.meshByPart.set(i, mesh);
      scene.add(mesh);
    }
    if (replaced.size > 0) {
      disposeMeshes(replaced);
      currentMeshes = currentMeshes.filter((mesh) => !replaced.has(mesh));
    }
    for (const [, mesh] of built) currentMeshes.push(mesh);
    entry.status = 'ready';
    performance.mark(`atomybridge-${layer}-${level}-ready`);
    applyLayerVisibility();
  })().catch((error) => {
    entry.status = 'failed';
    entry.error = error;
  }).finally(updateLayerStatus);
  state.packs.set(key, entry);
  return entry.promise;
}

// Fetch what a layer needs: the coarse level first, then its full detail.
// All the coarse packs the patient asked for go first, together; detail only
// starts once every one of them is on screen, and one pack at a time, so the
// detail never slows down what was asked for.
function ensureLayers(names) {
  Promise.all(names.map((layer) => loadPack(layer, 'lo'))).then(async () => {
    for (const layer of names) await loadPack(layer, 'hi');
  });
}

// Resolves once every coarse pack for the layer on screen has finished (or
// failed), so background prefetch never competes with it.
async function requestedLayersSettled(state) {
  for (;;) {
    if (state.token !== layerToken) return;
    const busy = LAYERS_FOR[activeLayer].some((layer) => {
      const entry = packEntry(layer, 'lo');
      return !entry || entry.status === 'loading';
    });
    if (!busy) return;
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
}

// The small pill under the layer bar: busy while the layer the patient asked
// for has no geometry yet, and honest when it cannot be fetched.
function updateLayerStatus() {
  if (!layerStatusEl) return;
  const wanted = LAYERS_FOR[activeLayer];
  const waiting = [];
  let failed = null;
  for (const layer of wanted) {
    const entry = packEntry(layer, 'lo');
    if (!entry || entry.status === 'loading') waiting.push(layer);
    else if (entry.status === 'failed') failed = layer;
  }
  if (failed) {
    layerStatusEl.textContent =
      `The ${LAYER_LABEL[failed]} are not saved on this device yet. Connect once to download them.`;
    layerStatusEl.hidden = false;
  } else if (waiting.length > 0) {
    layerStatusEl.textContent = `Loading ${LAYER_LABEL[waiting[0]]}…`;
    layerStatusEl.hidden = false;
  } else {
    layerStatusEl.hidden = true;
  }
}

// Warms the remaining packs without ever competing with a layer the patient
// asked for. Quiet on failure (offline, or the pack is simply not cached yet),
// and skipped on connections that ask to save data.
async function prefetchLayers(state) {
  if (navigator.connection?.saveData) return;
  for (const [layer, level] of PREFETCH_ORDER) {
    if (state.token !== layerToken) return;
    await requestedLayersSettled(state);
    await loadPack(layer, level);
  }
}

function fetchLayerManifest(name) {
  return fetch(`models/atlas-layers-${name}.json`).then(async (response) => {
    if (!response.ok) throw new Error(`models/atlas-layers-${name}.json (${response.status})`);
    const manifest = await response.json();
    performance.mark('atomybridge-manifest-parsed');
    return manifest;
  });
}

async function startLayers(name, manifestPromise) {
  const token = ++layerToken;
  let manifest;
  try {
    manifest = await manifestPromise;
  } catch (error) {
    statusEl.textContent = `Layers unavailable: ${error.message}`;
    if (token === layerToken) {
      layerStatusEl.textContent = 'The anatomy layers are not available right now.';
      layerStatusEl.hidden = activeLayer === 'skin';
    }
    return;
  }
  if (token !== layerToken) return;
  if (!MeshoptDecoder.supported) {
    layerStatusEl.textContent = 'This browser cannot show the anatomy layers.';
    layerStatusEl.hidden = activeLayer === 'skin';
    return;
  }

  const base = currentParts.length;
  const state = { token, name, manifest, base, packs: new Map(), meshByPart: new Map() };
  layers = state;
  // Layer parts are appended after the skin so every mesh keeps one index
  // into one list, which is what tap resolution reads.
  currentParts = currentParts.concat(manifest.parts);
  overallBounds = computeOverallBounds(currentParts);
  performance.mark('atomybridge-layers-started');

  ensureLayers(LAYERS_FOR[activeLayer]);
  updateLayerStatus();
  // Let the requested layer go first, then warm the rest.
  setTimeout(() => { prefetchLayers(state).catch(() => {}); }, 400);
}

// Show the skin silhouette first (well under 1 MB), then bring the layers in.
function loadWithUpgrade(name) {
  resetLayers();
  const mine = layerToken;
  // The layer manifest downloads while the skin does, so layers can start the
  // moment the skin is up. A failure is reported when startLayers awaits it.
  const manifestPromise = fetchLayerManifest(name);
  manifestPromise.catch(() => {});
  loadAtlas(name, { lite: true }).then(() => {
    // A gender switch while the skin was loading has already moved on.
    if (mine !== layerToken) return;
    startLayers(name, manifestPromise);
  }, (error) => {
    statusEl.textContent = `Failed to load ${name} atlas: ${error.message}`;
    showLoadFailure();
  });
}

genderSelect.addEventListener('change', () => loadWithUpgrade(genderSelect.value));

// The embedding app (Flutter's Anatomy3DTapView) passes the current
// patient's gender via ?gender=male|female so the right atlas loads
// immediately, instead of always starting on male and requiring a manual
// dropdown change every time.
// `v` carries the gender on the URL the Flutter app uses. The parameter is
// named `v` so Flutter's generated service worker normalises the request to
// `anatomy3d/viewer.html` and caches it for offline use; a plain `gender=`
// query is not in its resource manifest and is never intercepted. The
// standalone harness below keeps using `gender=` and both forms are accepted.
const params = new URLSearchParams(location.search);
const initialGender =
  (params.get('v') === 'female' || params.get('gender') === 'female') ? 'female' : 'male';
genderSelect.value = initialGender;
loadWithUpgrade(initialGender);

const raycaster = new THREE.Raycaster();
const pointerNDC = new THREE.Vector2();
const projected = new THREE.Vector3();
let downPos = null;

// Fallback for when the exact ray misses everything — ported from the
// same technique the upstream human-atlas viewer uses (its own `findTarget`
// in app/scene.tsx), because several real structures here are only a
// centimeter or two across (a cornea is ~1.4cm, a toe bone under 1.3cm).
// At normal zoom that's a handful of screen pixels, so triangle-exact
// raycasting reliably misses even a well-aimed click — this was reported
// directly: taps on eyes/ears/nose/mouth/toes were registering as nothing
// at all, not as the wrong region. This scans every rendered part's own
// bounds-center in screen space and snaps to the nearest one within a
// small pixel radius, the same "near enough counts" behavior the proven
// upstream picker relies on for exactly these small structures.
function findNearestPartByScreen(clientX, clientY, rect, maxPixelDist) {
  let best = -1;
  let bestDist = maxPixelDist;
  for (const mesh of currentMeshes) {
    if (!mesh.visible) continue;
    const part = currentParts[mesh.userData.partIndex];
    const cx = (part.bounds[0][0] + part.bounds[1][0]) / 2;
    const cy = (part.bounds[0][1] + part.bounds[1][1]) / 2;
    const cz = (part.bounds[0][2] + part.bounds[1][2]) / 2;
    projected.set(cx, cy, cz).project(camera);
    if (projected.z < -1 || projected.z > 1) continue; // behind the camera / clipped
    const sx = ((projected.x + 1) / 2) * rect.width + rect.left;
    const sy = ((1 - projected.y) / 2) * rect.height + rect.top;
    const dist = Math.hypot(sx - clientX, sy - clientY);
    if (dist < bestDist) {
      bestDist = dist;
      best = mesh.userData.partIndex;
    }
  }
  return best;
}

renderer.domElement.addEventListener('pointerdown', (e) => {
  downPos = { x: e.clientX, y: e.clientY };
});

renderer.domElement.addEventListener('pointerup', (e) => {
  if (!downPos) return;
  const moved = Math.hypot(e.clientX - downPos.x, e.clientY - downPos.y);
  downPos = null;
  if (moved > 6) return; // treat as an orbit drag, not a tap

  const rect = renderer.domElement.getBoundingClientRect();
  pointerNDC.set(
    ((e.clientX - rect.left) / rect.width) * 2 - 1,
    -((e.clientY - rect.top) / rect.height) * 2 + 1
  );
  raycaster.setFromCamera(pointerNDC, camera);
  const visibleMeshes = currentMeshes.filter((m) => m.visible);
  const hits = raycaster.intersectObjects(visibleMeshes, false);

  let part, hitPoint, snapped = false;
  if (hits.length > 0) {
    const hit = hits[0];
    part = currentParts[hit.object.userData.partIndex];
    // hit.point is the actual 3D point the ray struck, in the same
    // coordinate space as part.bounds (meshes here carry no extra
    // transform). This matters most for the whole-body skin mesh, which
    // spans the entire figure — using the part's own aggregate bounds
    // instead of the real tap point was the original bug (every skin tap
    // resolved to the same region). See region-map.js for the full
    // explanation.
    hitPoint = [hit.point.x, hit.point.y, hit.point.z];
  } else {
    // The exact ray hit nothing — likely a natural opening in the skin
    // mesh (eye socket, nostril, ear canal, mouth) or a very small
    // structure (a cornea, a toe bone) that a pixel-exact ray easily
    // slips past. Snap to the nearest part's own center within a small
    // screen-space radius instead of reporting no result at all.
    const nearestIndex = findNearestPartByScreen(e.clientX, e.clientY, rect, 22);
    if (nearestIndex < 0) return;
    part = currentParts[nearestIndex];
    hitPoint = [
      (part.bounds[0][0] + part.bounds[1][0]) / 2,
      (part.bounds[0][1] + part.bounds[1][1]) / 2,
      (part.bounds[0][2] + part.bounds[1][2]) / 2,
    ];
    snapped = true;
  }

  const region = resolveKbRegion(part, hitPoint, overallBounds);

  const normX = (e.clientX - rect.left) / rect.width;
  const normY = (e.clientY - rect.top) / rect.height;

  resultEl.innerHTML = `<strong>${part.name}</strong> <span class="muted">(${part.system}${snapped ? ', snapped to nearest' : ''})</span><br>resolved region: <strong>${region}</strong>`;

  // `part` stays the resolved KB region (one of the 14 strings the backend
  // understands, unchanged contract) — `partName` carries the precise
  // anatomical structure that was actually tapped (e.g. "Distal phalanx of
  // left index finger"), for the app to show the patient a more specific
  // label than the coarse region alone, without changing what gets sent to
  // /anatomy/ask.
  //
  // postMessage, not a same-window CustomEvent: when this page is embedded
  // in an iframe (the real, patient-facing case), `window` here is the
  // IFRAME's own window, not the Flutter app's — a dispatchEvent on it
  // never reaches anything outside the iframe. window.parent is always
  // reachable and resolves to the embedding page (or to this same window
  // when not embedded at all, i.e. the standalone harness use case, where
  // it's a harmless no-op since nothing listens for it there).
  window.parent.postMessage({
    type: 'atomybridge-bodypart',
    part: region,
    partName: part.name,
    x: normX,
    y: normY,
    // The real 3D point, in this scene's own world-space — the parent app
    // stores this per pain point and sends the full list back via
    // 'atomybridge-set-markers' (below) so markers can be drawn as actual
    // objects in this scene, which then rotate correctly with the body
    // instead of a flat overlay that only matched the camera angle at the
    // moment of the original tap.
    hx: hitPoint[0],
    hy: hitPoint[1],
    hz: hitPoint[2],
  }, '*');
});

// --- Persistent 3D pain markers -------------------------------------------
// Small red spheres placed at the real 3D point of each marked location,
// so they stay correctly attached to the body through any rotation —
// unlike a 2D screen overlay, which only lines up at the camera angle it
// was drawn at. The parent Flutter app owns the actual list of marked
// points (it's the one thing that survives navigating away and back); this
// just mirrors whatever list it's told about. (markerMeshes itself is
// declared earlier, near the other top-level state, see the comment there.)
const markerGeometry = new THREE.SphereGeometry(0.012, 16, 12);
const markerMaterial = new THREE.MeshBasicMaterial({ color: 0xdc2626 });

function setMarkers(points) {
  const seen = new Set();
  for (const p of points) {
    if (typeof p.x !== 'number' || typeof p.y !== 'number' || typeof p.z !== 'number') continue;
    seen.add(p.id);
    let mesh = markerMeshes.get(p.id);
    if (!mesh) {
      mesh = new THREE.Mesh(markerGeometry, markerMaterial);
      scene.add(mesh);
      markerMeshes.set(p.id, mesh);
    }
    mesh.position.set(p.x, p.y, p.z);
  }
  for (const [id, mesh] of markerMeshes) {
    if (seen.has(id)) continue;
    scene.remove(mesh);
    mesh.geometry === markerGeometry ? null : mesh.geometry.dispose();
    markerMeshes.delete(id);
  }
}

window.addEventListener('message', (event) => {
  const data = event.data;
  if (!data || data.type !== 'atomybridge-set-markers' || !Array.isArray(data.points)) return;
  setMarkers(data.points);
});

function resize() {
  // Ignore zero-size resize events (can happen during iframe layout)
  if (innerWidth === 0 || innerHeight === 0) return;
  camera.aspect = innerWidth / innerHeight;
  camera.updateProjectionMatrix();
  renderer.setSize(innerWidth, innerHeight);
}
addEventListener('resize', resize);

// Also trigger resize on next tick to catch initial layout
setTimeout(resize, 0);

function animate() {
  requestAnimationFrame(animate);
  controls.update();
  // Gentle pulse on the pain markers, echoing the old 2D view's growing/
  // shrinking ring — purely cosmetic, doesn't affect their (correct,
  // rotation-stable) position.
  if (markerMeshes.size > 0) {
    const pulse = 1 + 0.35 * (0.5 + 0.5 * Math.sin(performance.now() / 260));
    for (const mesh of markerMeshes.values()) mesh.scale.setScalar(pulse);
  }
  renderer.render(scene, camera);
}
animate();
