

# Plants (Phase 3)

## TL;DR for the MIDI and states
- **Phase 3 (plants):** talk to `PlantController` → `start_grove(id, pitch, strength)` / `end_grove(id)`. Same as sculpting, so one held note = one grove.
- Plants need the biome map, so biomes must have been refreshed at least once (should be done in phase 2).
- Terrain and water must not change after plants exist (plants don't follow the ground).
---

## How it works for the player
- **Note on:** a small grove (3 trees) appears at a random **valid** spot on the visible side.
- **Hold:** the grove grows outward, next to its own trees, until it's full (25 trees) or runs out of room.
- **Release:** the grove stops growing.
- **Several notes:** several groves grow at once.
- **Pitch:** where the grove prefers to start. Low = coast / underwater, high = mountains.
- **Velocity:** how fast the grove grows (1–3 trees per step).

The **species is chosen by the spot**, not by the player: a grove that starts in a desert grows cacti, one underwater grows kelp. A grove crossing a biome border changes species naturally.

---

## PlantController
| Function | What |
|---|---|
| `start_grove(id, pitch, strength = 1.0)` | Note on. `id` = any unique string per held note, `pitch` 0..1, `strength` 0..1 (velocity) |
| `end_grove(id)` | Note off |
| `_on_normalized_midi_note(pitch, velocity, note_down, note_id)` | MIDI hook, same signature as `SculptController`'s |

Exports (Inspector):
| Group | Export | Default | |
|---|---|---|---|
| Placement | `visible_angle_deg` | 55 | how far from the camera-facing point a grove may start |
| | `max_latitude_deg` | 60 | groves start within this latitude band |
| | `seed_candidates` | 40 | spots tried for a new grove (more = pitch followed more closely) |
| Grove | `start_size` | 3 | trees planted on note on |
| | `max_grove_size` | 25 | grove stops here |
| | `spread_interval` | 0.25 | seconds between growth steps while held |
| | `spread_radius_deg` | 5 | new trees appear this close to an existing tree of the grove |
| | `max_trees_per_step` | 3 | trees per step at full velocity |
| | `max_failed_spreads` | 3 | grove stops after this many failed steps in a row |

Keyboard (testing):
| Action | Default key | |
|---|---|---|
| `plant_1` … `plant_6` | 1 … 6 | 6-note instrument, `plant_1` = lowest pitch. Tap = small grove, hold = grow |

---

## PlantManager
Places plants and draws them (one `MultiMeshInstance3D` per species, rotates with the planet).

| Function / signal | What |
|---|---|
| `plant(category, candidates, preferred_elevation = -1)` | Plants one plant at the best of the candidate directions. Returns the direction, or `Vector3.ZERO` if none was valid |
| `clear()` | Removes all plants |
| `get_count(category)` | Number of placed plants |
| signal `plant_placed(species, dir)` | Every placed plant (e.g. a sound per tree) |
| signal `placement_failed(category)` | A **new grove** found no valid spot (visible side full, or nothing can grow there). Hook some sound/effect here?

### Placement rules
For every candidate spot:
1. Read the **biome** and **altitude** there.
2. Each species gets a **suitability** 0..1 = biome weight × altitude curve. The best species wins the spot.
3. Spots **too close** to existing plants (species `spacing_deg`) are skipped.
4. With a pitch: spots at the preferred elevation score higher (`elevation_preference_strength`).
5. **Random roll:** the first spot whose score beats a random number gets the plant.
6. Nobody won the roll → plant at the best valid spot anyway.
7. No valid spot at all → `placement_failed`.

Loosely based on Nascimento et al. 2018 (adaptability values multiplied together, random threshold, spacing) and the Horizon Zero Dawn GDC 2017 talk (biome decides which species grow, with a weight per species).

---

## Species
| Species | Grows in (weight) | Altitude preference | Placeholder |
|---|---|---|---|
| Kelp | seabed 1 | shallow water | thin capsule, olive |
| Palm | beach 1, grassland 0.15 | right at the coast | thin capsule, tan |
| Broadleaf | forest 1, grassland 0.5 | lower land | capsule, green |
| Cactus | desert 1 | none | box, light green |
| Pine | rock 0.7, snow 0.4, forest 0.2 | high ground | cone, dark green |


### Adding real models
Each species is a `PlantType` resource. While `PlantManager → Species` is empty, the placeholders above are built in code.
1. FileSystem → right-click → **New Resource → PlantType**, save as e.g. `res://plants/pine.tres`.
2. Set **Mesh**, size, spacing, biome weights and the **Altitude Curve** in the Inspector.
3. Add all `.tres` files to `PlantManager → Species` (this replaces all placeholders, so add every species).

**Mesh convention:** 1 unit tall, **origin at the base** (where it touches the ground), growing along **+Y**. The mesh's own material is used. It is scaled to `height_ratio` × planet radius when placed.

`PlantType` exports:
| Export | |
|---|---|
| `category` | TREE or SHRUB (which input spawns it) |
| `mesh` | the model |
| `height_ratio` | height as a fraction of the planet radius (~0.03–0.07) |
| `size_variation` | random size per plant, 0.3 = 70%–130% |
| `spacing_deg` | free space it needs around it |
| `aquatic` | altitude curve reads depth below water instead of height above it |
| `altitude_curve` | x: 0 = water line → 1 = highest peak (or deepest seabed if aquatic). y: 0..1 multiplier. Empty = no preference |
| Biome Weights | 0..1 per biome. 0 = never grows there. Underwater plants: only `seabed` > 0 |

---
