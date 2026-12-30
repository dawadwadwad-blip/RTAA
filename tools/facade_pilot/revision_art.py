"""Single palette and art-direction source for the 200 North 21st revision.

Both the metadata builder and the Blender material generator import this
module.  Keeping the delivered palette here prevents the profile from
describing an older material recipe than the GLB.
"""
from __future__ import annotations

PALETTE = {
    "brick": "#986550",
    "mortar": "#806b5c",
    "shingle": "#786d5f",
    "shingle_mid": "#807667",
    "shingle_dark": "#685f54",
    "shingle_light": "#857a6b",
    "trim": "#ddd3c1",
    "trim_shadow": "#aa9b88",
    "glass": "#405057",
    "door": "#1b2925",
    "stone": "#8b8174",
    "iron": "#242826",
    "shell_shadow": "#413a32",
}

SHINGLES = (
    PALETTE["shingle"],
    PALETTE["shingle_mid"],
    PALETTE["shingle_dark"],
    PALETTE["shingle_light"],
)

ART_NOTES = [
    "Original RVA treatment, not a pixel filter: muted warm brick, weathered warm gray-brown shingles, matte blocks, restrained trim.",
    "Sable-like cues are limited to clean silhouettes, broad readable shadows, controlled value blocks and quiet trim; this is not a Sable imitation.",
    "Brick and shingle courses are generated at low contrast so they stay legible at sidewalk distance without high-frequency shimmer.",
    "Textures are small and deterministic; Godot uses linear filtering with mipmaps and anisotropic sampling for the illustrated variant.",
    "Broad readable light comes from the existing sun and roof/wall relief; no screen-space posterization, dither or full-screen filter.",
    "The concepts in outputs/freebuff-model-mission/references and the findings in docs/Stylization_Gauntlet.md informed palette and outline restraint.",
]
