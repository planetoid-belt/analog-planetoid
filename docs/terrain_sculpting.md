# Terrain & Sculpting
How the planet's terrain is stored, how it turns into a mesh, and how sculpting works. (Doc is mostly AI generated) 

## The big picture
```
input (QWERTY / MIDI)
  → SculptController   decides WHEN and WHERE to sculpt (strokes, placement, growth)
  → TerrainManager     decides HOW: apply_brush() writes into the heightmap
  → Heightmap          the actual terrain data (one height per pixel, 6 cube faces)
  → TerrainChunk       rebuilds its mesh (+ collision) from the heightmap
```
Rule of thumb: **the heightmap is the source of truth, the mesh is just a view of it.** Never edit chunk vertices directly, write to the heightmap and let the chunks rebuild.

Files:
- `src/heightmap.gd` → `Heightmap`
- `src/terrain_manager.gd` → `TerrainManager`
- `src/terrain_chunk.gd` → `TerrainChunk`
- `src/sculpt_controller.gd` → `SculptController`

---

## Heightmap
The planet is a cube inflated into a sphere, so it has 6 faces. The heightmap puts an N×N grid of pixels (`resolution`, default 64) on each face, so it's **6 float images** (`Image.FORMAT_RF`, one float per pixel in the red channel). Each pixel = how high the ground is at that spot, as an offset from the base sphere (0 = original surface, positive = up, negative = down), in world units.

### Direction → pixel
Everything is addressed by **direction from the planet center** (a unit `Vector3`), never by mesh vertex. Going from a direction to a pixel is 3 steps:

```
direction → face (dir_to_face) → 0..1 position on that face (dir_to_uv) → pixel (_uv_to_pixel)
```

- `dir_to_face(dir)`: the axis with the biggest absolute component wins. Faces are numbered in pairs per axis: 0 = +X, 1 = −X, 2 = +Y, 3 = −Y, 4 = +Z, 5 = −Z (same as `QuadSphere.CHUNK_NAMES`).
- `dir_to_uv(dir, face)`: scale the direction until it touches the cube face, then map the other two components from −1..1 to 0..1.
- `_uv_to_pixel(uv)`: `round(uv * (resolution - 1))`. The `- 1` matters: pixel 0 and pixel N−1 sit **exactly on the face edges**, so neighbouring faces share their edge points. No seams.

And backwards (needed by the brush, "for every pixel, where on the planet is it?"):
- `uv_to_dir(face, uv)` / `pixel_to_dir(face, x, y)`

### Reading heights
- `get_height(dir)`: nearest pixel (steppy).
- `sample(dir)`: **bilinear**, blends the 4 surrounding pixels (smooth). This is what the mesh uses.
- `set_height(dir, h)`: write the nearest pixel.

> [!TIP]
> Want to see what's in there? `heightmap.save_debug_png("user://debug_heightmap.png", min_h, max_h)` saves all 6 faces as an unfolded cube (greyscale, black = min_h, white = max_h). Find it via **Project → Open User Data Folder**.

### Where it lives
`TerrainManager.heightmap`. It's created once in `_ready()` and **survives chunk rebuilds** (changing chunking factor etc. doesn't wipe your terrain). It's not saved to disk yet.

---

## Chunks read the heightmap
When a `TerrainChunk` gets its mesh (`configure()`), it remembers its **undeformed shape** (`_capture_base_shape`):
- `_base_dirs[i]` = direction of vertex i
- `_base_lengths[i]` = its original distance from the center

`apply_heightmap(hm)` rebuilds the mesh from scratch:
```gdscript
vertex = _base_dirs[i] * (_base_lengths[i] + hm.sample(_base_dirs[i]))
```
Always computed from the original (undeformed) position, so a vertex is placed at exactly the height stored in the heightmap, no matter how often the chunk rebuilds. Vertices on chunk/face borders exist in multiple chunks but have the **same direction**, so they read the same height → no gaps between chunks.

After rebuilding, the chunk queues a collision update (`_queue_collision_update`, 0.1 s debounce, baked on a worker thread) and emits `mesh_changed`.

### Bounding caps (skipping chunks)
Each chunk also stores a **cap**: `bound_center` (average vertex direction) and `bound_angle` (biggest angle from there to any vertex). A cap is just a round patch on the sphere, measured as an angle from the planet center.

`overlaps_cap(dir, angle)` = "can a brush of this size at this spot touch me?":
```
angle(brush center, chunk center) <= brush angle + chunk angle
```

## The brush: `TerrainManager.apply_brush(center_dir, radius_deg, amount)`
`center_dir` is in TerrainManager's local space (so it rotates with the planet), `radius_deg` is the brush size as an angle, `amount` is how much to raise (+) or lower (−) in world units.

For every pixel:
1. **Inside the brush?** `pixel_dir.dot(center_dir) >= cos(radius)`. Dot product of two unit vectors = cos of the angle between them, so this is "within radius_deg".
2. **Falloff:** hard edge (every pixel gets the full amount, flat top + steep walls) or smooth (`smooth_brush` on: rounded hill). 
3. **Add + clamp:** `h = clamp(h + amount * falloff, min_h, max_h)`. Limits are `min/max_height_ratio × base radius`.

Speedups:
- **Skip faces:** every point of a cube face is within ~54.7° of the face center (that's the corner: `acos(1/√3)`). If the brush center is further than `radius + 55°` from a face center, skip the whole face.
- **Only rebuild overlapping chunks:** using the bounding caps, plus a margin of 2 pixels (bilinear sampling means vertices just outside the brush can still read changed pixels).

---

## SculptController: strokes
This is the only thing input should talk to. One **held note = one stroke**.

```gdscript
sculpt_controller.start_stroke(id: String, pitch: float, strength: float = 1.0)  # note down
sculpt_controller.end_stroke(id: String)                                           # note up
```
- `id`: unique while the note is held, e.g. `"keys_3"`, `"midi_60"`, `"guitar_2"`. Used to end the right stroke.
- `pitch`: **normalized 0..1** (lowest..highest). Each instrument converts its own input to this.
- `strength`: optional multiplier for growth speed (e.g. MIDI velocity / 127).

### Pitch → what happens (split keyboard)
```
pitch:  0.0   0.2   0.4 | 0.6   0.8   1.0
key:     Q     W     E  |  R     T     Y
		 big   mid  small| small  mid   big
		 ───── dig ─────|───── raise ─────
```
- below 0.5 digs, above 0.5 raises
- further from 0.5 = bigger brush (`min_radius_deg` .. `max_radius_deg`)

### Duration → height (growth while held)
On `start_stroke` the controller picks a location **once** and stores it (in planet space, so it stays on the same spot while the planet rotates). While the note is held, `_process` grows every active stroke once per `growth_interval` (0.1 s):
```
amount per tick = strength × growth_rate × growth_interval × base_radius
```
`growth_rate` is per second, so changing the tick interval doesn't change the speed. Longer hold = taller/deeper, until the height clamp stops it. Multiple notes at once = multiple strokes in different places. Overlaps are allowed for now.

### Placement
`placement` in the inspector:
- `CENTER`: always the point facing the camera.
- `RANDOM_VISIBLE` (default): random spot on the visible side, i.e.
  - within `visible_angle_deg` (55°) of the camera-facing point (90° would be the horizon, but stuff there is seen edge-on), and
  - within ±`max_latitude_deg` (60°), since the camera sits at the equator and the poles are barely visible.

## Tunables
| Node | Property | Default | What |
|---|---|---|---|
| TerrainManager | `heightmap_resolution` | 64 | pixels per face edge |
| TerrainManager | `max_height_ratio` | 0.25 | highest terrain, × planet radius |
| TerrainManager | `min_height_ratio` | −0.15 | lowest terrain, × planet radius |
| TerrainManager | `smooth_brush` | off | hard edge vs rounded hill |
| TerrainManager | `chunking_factor` | 1 | 1 = 6 chunks, 2 = 24, 3 = 96. Must be ≥ 1 (see below) |
| SculptController | `placement` | RANDOM_VISIBLE | CENTER / RANDOM_VISIBLE |
| SculptController | `visible_angle_deg` | 55 | how far from the center sculpts can land |
| SculptController | `max_latitude_deg` | 60 | keep sculpts away from the poles |
| SculptController | `min_radius_deg` / `max_radius_deg` | 6 / 15 | smallest / biggest brush |
| SculptController | `growth_rate` | 0.1 | × planet radius per second while held |
| SculptController | `growth_interval` | 0.1 | seconds between growth steps |

---
