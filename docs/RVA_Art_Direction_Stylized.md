# RVA art direction — Aggressive Altruism / The Pilot

Status vocabulary used throughout this repository:

- **Accepted**: an existing project requirement. Do not change it in an art pass.
- **Experimental**: under evaluation. Reversible, off by default, not a shipped look.
- **Measured**: a number recorded on this machine with the command beside it.
- **Subjective**: an artistic observation from review, not a test result.
- **Open**: a creative or technical decision still owned by the developer.

## Accepted project requirements unchanged by this document

Godot 4.7.2 with the GL Compatibility renderer, real Richmond geography, individual
building identities, the existing Church Hill and Shockoe slice, the existing
gameplay systems, the nineteen-mission Pilot campaign direction, offline play,
$0 additional spend, and the autonomous quality gates. The Pilot with Ren Marlowe,
Gladys and the Utopia Pilot Program remains the authoritative story. The Unreal and
Mara Bell material stays legacy.

## Experimental artistic direction

RVA should read as a playable, three-dimensional Richmond gig poster: geographically
authentic geometry, PS2-era asset complexity, inexpensive modern rendering and a
distinctly local printed identity. Influences are *Sable* (illustrated architecture
and restrained colour), *Jet Set Radio* (expressive characters, bold graphic design),
*Lake* (everyday neighbourhood sociability) and Richmond's own poster, mural, tattoo
and zine culture, alongside risograph and vintage municipal illustration. These are
references for craft, not assets or properties to reproduce.

The essential distinction: **simplify how real buildings are drawn, never invent
different buildings.** Footprints, positions, heights, roof shapes, opening
positions, porches, stairs, cornices, materials and storefront arrangements come
from the observed record. The stylizer reduces palette and adds printed linework
over that record; procedural approximation only fills gaps where no reliable
observation exists.

Photographic facades, GIS and LiDAR work stay in place. Nothing here deletes
photographic assets or disables the existing facade modes (`F6`, modes A/B/C/D in
`facade_runtime.gd`). The stylized presentation is a separate, additive layer.

### Implemented in this pass

| Component | Path | Status |
|---|---|---|
| Shared stylized surface shader (banded light, posterize, halftone, grain, paper, ambient lift, flat value) | `godot/station_trial/art_style/stylized_surface.gdshader` | Experimental |
| Selective inverted-hull outline, used as `next_pass` on chosen meshes only | `godot/station_trial/art_style/stylized_outline.gdshader` | Experimental |
| Reversible applier, variants A–D, palettes, exact restore | `godot/station_trial/art_style/art_style.gd` | Experimental |
| Configurable profiles, palettes, restraint settings and shared inks | `godot/station_trial/art_style/profiles.json` | Experimental |
| Representative Church Hill comparison block and gauntlet driver | `godot/station_trial/art_style/gauntlet_block.gd`, `art_style_gauntlet.gd` | Experimental |
| Deterministic facade stylizer (median denoise, palette quantization, Sobel linework, halftone, paper tint) | `tools/stylize_facade.py` | Experimental |
| Profile and evidence validator | `tools/validate_art_style.py` | Accepted check |
| Comparison contact sheet builder | `tools/art_style_contact_sheet.py` | Experimental |

### Variants

- **A** — the existing presentation. No material is touched; this is the control and
  must stay `enabled: false` in the profiles (the validator enforces it).
- **B** — conventional cel shading: two bands, softer transition, no new linework.
- **C** — screen-printed flat: three bands, posterized albedo, restrained halftone,
  paper tint, selective outlines.
- **D** — C plus building-specific stylized facade textures with baked architectural
  linework. Each wall's palette is led by that wall's own dominant colours, so brick
  stays brick; shared inks only cover paper, trim and linework.

### Palettes

`default` (Church Hill daytime), `comedic` (saturated civic satire), `night_neon`
and `jackson_ward_sincere`. The sincere palette raises the band count, softens the
transition, lifts shadows, desaturates and scales outlines to 0.35. It is a parameter
set over the same renderer, not a second rendering system, and it is the intended
tool for Jackson Ward and historically sensitive parts of Shockoe Bottom.

## Visual principles (experimental, subject to review)

Buildings: flat or gently shaded architectural colour, strong silhouettes, selective
linework at openings, cornices and rooflines, modest texture resolution, minimal
reflection, restrained halftone. Characters: simplified expressive low-poly forms,
distinctive silhouette and accessories, illustrated 2D dialogue portraits carrying
most expression. Vehicles: recognizable silhouette, two-tone paint, selective
outlines, slightly exaggerated proportions; Gladys is the mascot and should be the
first asset rebuilt under this language. Vegetation and street furniture: simplified
foliage, reusable meshes, small palettes, recognizable Richmond signage, fences and
utility infrastructure. Lighting: broad readable shadows, two or three bands, warm
daytime architecture, muted night blues and purples with warm neon accents, seasonal
palette variation, no expensive post-processing.

Typography and printed graphic elements (municipal forms, mission notices, dialogue
portraits, flyers, skeleton clues, public-comment interfaces, the Compromise Map,
loading screens, official stamps, scandal notifications, political advertising) are
the cheapest way to make the civic satire legible and are **not yet implemented**.

## Technical constraints for any further work

Reuse the existing renderer; avoid renderer migration without measured evidence.
Prefer shared materials and shared shader parameters over per-asset shaders: the
whole city is intended to run on the two shaders above. Do not apply outlines to
every object — the outline is a measured cost, see
[Stylization_Gauntlet.md](Stylization_Gauntlet.md). Avoid mandatory screen-space
effects; the Compatibility renderer excludes them. Preserve collision geometry and
gameplay behaviour. Keep the system configurable and reversible; `revert()` must
restore identical pixels. Respect source licences and attribution for any
photographic input.

## Mission presentation

The signature moments stay supported by, but were not built in, this pass: Miss
Birdie's House paperwork boss fight, the Donor Retreat woodcut flood, the Craving
aroma ribbons and tasting-menu failure screen, The Standing Committee skeleton
costumes and ordinance clues, and Charter Day's document layouts and motion
graphics. The reusable techniques these need — printed linework, halftone surfaces,
banded shading, palette profiles, selective outlines — are the ones implemented
here.

## Open decisions

1. Which variant becomes the shipped look, if any. Nothing is adopted yet.
2. Whether outlines should follow distance, importance or neighbourhood restraint
   only, given the measured draw-call increase.
3. Whether the shared photogrammetric facades stay photographic under variant D or
   are stylized in the bake (the Python stylizer exists for the latter).
4. Printed graphic design for the civic interface, which is unbuilt.
5. Character and vehicle rebuilds under the new language, starting with Gladys.
6. Whether Jackson Ward needs additional authoring controls beyond a palette profile
   (reduced HUD activity, animation amplitude) — those live in gameplay, not here.
