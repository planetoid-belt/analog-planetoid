
# Water, Climate & Biomes

## TL;DR for the MIDI and states
- **Phase 1 (terrain):** talk to `SculptController` → `start_stroke(id, pitch, strength)` / `end_stroke(id)`.
- **Phase 2 (water, climate):** talk to `ClimateController` → `set_water_fill(v)`, `set_humidity(v)`, `set_temperature(v)` (all 0..1), and call `refresh_biomes_now()` once when phase 2 starts.
- Biomes update by themselves after phase-2 changes, you don't have to do anything else.
---

## ClimateController
All values are **0..1**.

| Function | What |
|---|---|
| `set_water_fill(v)` | 0 = no water at all, 1 = whole planet underwater |
| `set_humidity(v)` | 0 = very dry (more desert), 1 = very wet (more forest) |
| `set_temperature(v)` | 0 = cold (snow spreads from poles/peaks), 1 = hot (no snow, more desert) |
| `change_water_fill(d)` / `change_humidity(d)` / `change_temperature(d)` | nudge by an amount, e.g. `+0.05` per note |
| `get_water_fill()` / `get_humidity()` / `get_temperature()` | current values |
| `refresh_biomes_now()` | rebuild biomes right now |

- **Absolute** (`set_…`) for knobs / sliders, **relative** (`change_…`) for notes / buttons.
- The water sphere moves instantly. Biomes are rebuilt **at most every `biome_refresh_interval` (0.5 s)** while values change, since a rebuild takes ~50 ms.
- **When phase 2 starts, call `refresh_biomes_now()` once**, so the planet gets coloured for the terrain the players made.

Keyboard (testing):
| Action | Default key | |
|---|---|---|
| `water_up` / `water_down` | Page Up / Page Down | hold to change |
| `humidity_up` / `humidity_down` | U/J | hold to change |
| `temperature_up` / `temperature_down` | I/K | hold to change |
| `debug_refresh_biomes` | B | rebuild biomes + save `user://biomes.png` |

Held keys change values at `key_change_speed` per second. 



## Water
`WaterManager` is a transparent sphere around the planet.
- `water_fill` 0..1 maps between just **below the lowest possible terrain** and just **above the highest possible terrain** 
- "Underwater" = terrain height < water level.
- **If we want a shader:** put water material into `WaterManager → Water Material`. Empty = blue placeholder.
- Signal `water_level_changed(water_level)` if anything (effects, sound) wants to react.

---

## Biomes
7 biomes: **seabed, beach, grassland, forest, desert, rock, snow.**

Every spot of the planet gets exactly one biome, decided by (first match wins):
1. **Seabed**: below the water
2. **Beach**: low and right next to water
3. **Snow**: cold = high latitude and/or high altitude and/or low temperature
4. **Rock**: high above the water
5. **Desert**: warm and dry
6. **Forest**: wet
7. **Grassland**: everything else

Humidity isn't the same everywhere: there are dry and wet regions (noise, random per planet), and coasts are wetter. The players' humidity value decides **how much** of the planet is dry/wet, the regions decide **where**. Temperature drops toward the poles and with altitude.

All thresholds and colours are exports on `BiomeManager` (groups Climate / Rules / Colors). Full rule details are in the doc comment of `BiomeManager.classify()` (press F1 → BiomeManager in Godot).

### Colours on the planet 
Biome colours are written as **vertex colours** (`COLOR`) into the terrain chunk meshes. Once biomes are applied, chunks use `TerrainManager → Biome Material`:
- empty = default `StandardMaterial3D` with **Vertex Color → Use as Albedo**
- **FOR SHADER:** a material must read vertex colours (StandardMaterial3D: Use as Albedo; shader: `COLOR.rgb`)

---

## Maps 
Planet data is stored as **maps**: a `PlanetMap` holds one float per pixel on the 6 faces of the cube sphere and is addressed by **direction from the planet centre**.
```gdscript
var h := planetoid.get_map("height").sample(dir)       # smooth (blended) value
var b := int(planetoid.get_map("biome").get_value(dir)) # nearest pixel, no blending
```
Current maps on `Planetoid.maps`:
| Name | Content | Owner |
|---|---|---|
| `"height"` | terrain height offset from the base sphere (world units). Same unit as the water level | TerrainManager |
| `"biome"` | biome ID per pixel (`BiomeManager.Biome` enum). **Never blend it**, use `get_value` | BiomeManager (exists after the first biome refresh) |

---
