# Shared design references: story and map

Use this index in cloud and local agent missions instead of attaching duplicate files.

## Story authority

- [RVA_PILOT_STORY.md](RVA_PILOT_STORY.md): current adopted story, implementation decisions and status.
- [RVA_PILOT_PROPOSAL.md](RVA_PILOT_PROPOSAL.md): full November 25, 2026 proposal, *The Pilot: An Alternative Direction for RVA*, in agent-readable Markdown. Its unanswered questions and proposals are not automatically adopted requirements.
- [pilot_work_orders.json](../data/pilot_work_orders.json): authoritative current work-order data.
- [Richmond_Screen_Print_Experiment.md](Richmond_Screen_Print_Experiment.md): reversible illustrated-art experiment.

The original PDF is not required to read the proposal; the Markdown is already tracked. Older Mara/Unreal designs are historical.

## Geographic references

- [pilot/coverage.geojson](../pilot/coverage.geojson): existing machine-readable pilot core, acquisition halo and terrain tiles. This is pilot coverage, NOT the final city boundary.
- [Pilot_Data_Contract.md](Pilot_Data_Contract.md): pilot coordinate and coverage contract.
- [Richmond_Offline_Free_Drive.md](Richmond_Offline_Free_Drive.md): existing playable geographic scope and verification.
- [data/richmond_free_drive.json](../data/richmond_free_drive.json): current free-drive configuration.

The story's eventual neighborhood roster includes Church Hill, Shockoe Bottom, Downtown, Jackson Ward, VCU/Monroe Park, the Fan, Museum District, Carytown, Scott's Addition, Manchester and Belle Isle/the James. The planning discussion describes a bounded core with northern Manchester. These are long-term design targets, not a verified surveyed polygon or permission to expand current production.

Current work remains scoped to Church Hill and Shockoe per AGENTS.md. Preserve real geography and individual building identities. Do not infer an exact final boundary from the roster or the pilot coverage.

## Original target map image: pending

The intended `RVA_Target_Map_Reference.png` has not been located in the shared repository or available source files. Do not create a substitute and label it the original. When the owner supplies the original, verify its provenance and sharing rights, then place it at `docs/references/RVA_Target_Map_Reference.png` (or document the verified existing path here). If digitizing its boundary, retain the original image and document the coordinate source, uncertainty and owner approval. Keep large GIS/imagery caches outside Git.

Until that image is available, agents should use the checked-in pilot geographic contract and the story's neighborhood roster only for their stated purposes. The final geographic boundary remains unverified.
