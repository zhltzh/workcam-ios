# TM-06 E12: Engineering-Photo Scene Classification — Candidate Research

Status: RESEARCH COMPLETE (candidate evaluation; NO production
integration) · 2026-11-29
Read this together with E14 (the license-clean eval-set
requirement) and the standing rule: free/offline/commercially
usable only; no big models; human confirmation for anything
downstream.

## The product question

Can WorkCam sort engineering photos into useful categories
(equipment / wall / floor / piping / open area) OFFLINE on
device, cheaply, with honest confidence and human correction?

## Candidates evaluated

| # | Approach | License | Offline | Cost | Verdict |
|---|---|---|---|---|---|
| 1 | **Perceptual-hash clustering** (already ours: aHash/dHash, TM-03 C05) | ours (MIT-family) | yes | ~0 | **Reuse for "visually similar scenes" TODAY** - zero new deps; but it clusters, it does not NAME scenes |
| 2 | **Color + edge-statistics heuristics** (hand-crafted features: edge density, warm-metal hue ratios, texture entropy) | ours | yes | low | **Candidate ADOPTED for the prototype below** - fully offline, explainable, per-feature thresholds tunable; honest limits: weak on cluttered scenes, no rotation robustness beyond EXIF-upright |
| 3 | CoreML third-party taggers (e.g. open Vision model) | VARIES - many "personal-use only" licenses | yes | low | **REJECTED for now**: the license audit (E14) found no engineering-domain classifier with a clean commercial license at usable accuracy; revisit after Mac evaluates Vision's built-in `VNClassifyImageRequest`-adjacent APIs which are OS-provided (no license issue) but Apple-platform-only - a Mac decision, not ours |
| 4 | On-device LLM / CLIP-style zero-shot | open-weight licenses exist (e.g. Apache-2.0) but model size (100MB+) + battery + the standing "no big models" rule | yes | high | **REJECTED**: violates the no-large-models constraint for a first release |
| 5 | Cloud vision APIs | - | no | paid | **REJECTED**: violates offline + free + privacy (evidence photos leaving the device is a hard no) |

## The prototype (candidate 2, isolated techlab)

`techlab/scene_classification/heuristics.py`: three hand-crafted
feature families over a JPEG thumbnail:
  - **edge_density** (Sobel-ish gradient energy): equipment/
    piping scenes have high structured edges; blank walls/floors
    low
  - **warm_metal_ratio** (hue histogram share in the metallic/
    warm band): nameplate/equipment clusters rise
  - **texture_entropy** (gray-level entropy): bare concrete/
    drywall low; cluttered interiors high

It returns per-category advisory scores + the honest `OTHER`
bucket + no claim beyond "advisory, human-confirmable". Tests
pin behavior on SYNTHETIC patterned images (generated in-test:
no external images, no license questions at all) - the real
evaluation on real photos is the E14 eval-set work (license-
clean sources only) and finally the Mac device pass.

## What this is NOT

- Not shipped: the prototype stays in techlab (isolated), the
  product review decides promotion
- Not accurate-by-assertion: no percentage claims exist here;
  the synthetic tests pin DIRECTIONAL behavior (edge density
  ranks a lined pattern above a flat fill), not accuracy
- Not a replacement for human tagging: any downstream use goes
  through the human-confirmation model (E08 discipline)
