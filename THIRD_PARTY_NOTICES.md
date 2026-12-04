# Third-Party Notices and Attributions

This project adapts source algorithms, shaders, and ONNX vision model definitions from the following open-source projects:

## 1. Skwd Suite (`skwd-deck`, `skwd-paper`)
- **Copyright:** Copyright (c) 2025-2026 liixini
- **Source:** https://github.com/liixini/skwd-wall
- **License:** MIT License
  - Drawing preprocessing, subject/focus localization, Zhang-Suen stroke tracing, and multi-pen stroke planning adapted in `tools/dms-draw-prep/src/`.
  - Drawing and refractive liquid-reveal fragment shader adapted in `shaders/frag/wp_drawing.frag`.
  - Studio 3D/cutout transition shaders (`photo_cutout`, `slat_turn`, `crop_relay`, `sunlit_arcade`, `paper_heart`) and PMREM lighting environment adapted in `shaders/frag/wp_*.frag` and `shaders/assets/studio_environment.png`.
  - Standard family shaders (`classic`, `cinematic`, `organic` — 29 transitions including GL Transitions ports) adapted in `shaders/frag/wp_*.frag` (MIT License).

## 2. Three.js (Studio Environment PMREM/DFG Convention)
- **Copyright:** Copyright © 2010-2025 three.js authors
- **License:** MIT License (`skwd-paper/crates/paper-shaders/src/effects/resources/studio/THREE-LICENSE`)
  - Environment radiance/DFG sampling conventions in `wp_slat_turn.frag` and `wp_sunlit_arcade.frag`.

```text
MIT License

Copyright (c) 2025-2026 liixini

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## 3. Drawing ONNX Models & Execution Runtime (`models.lock.json`)
The model pack manifests and downloads (on explicit user request) the following open-source models:

- **`lineart.onnx`** — Informative Drawings line art generator by Caroline Chan (`https://github.com/carolineec/informative-drawings`), weights `sk_model.pth` from `https://huggingface.co/lllyasviel/Annotators`, ONNX export by Skwd. **License: MIT**
- **`depth.onnx`** — Depth Anything V2 Small by the Depth Anything authors, ONNX export by `onnx-community` (`https://huggingface.co/onnx-community/depth-anything-v2-small`). **License: Apache-2.0**
- **`character.onnx`** — Anime segmentation IS-Net (`isnetis.onnx`) by SkyTNT (`https://huggingface.co/skytnt/anime-seg`). **License: Apache-2.0**
- **`salient.onnx`** — DIS IS-Net general use by Xuebin Qin et al. (`https://github.com/xuebinqin/DIS`), distributed by rembg (`https://github.com/danielgatis/rembg`). **License: Apache-2.0**
- **`subject.onnx`** — D-FINE nano COCO by the D-FINE authors (`https://huggingface.co/ustc-community/dfine-nano-coco`), ONNX export by `onnx-community` (`https://huggingface.co/onnx-community/dfine_n_coco-ONNX`). **License: Apache-2.0**
- **`faces.onnx`** — Anime face detection `face_detect_v1.4_s` by DeepGHS (`https://huggingface.co/deepghs/anime_face_detection`). **License: MIT**
- **`heads.onnx`** — Anime head detection `head_detect_v0.5_s` by DeepGHS (`https://huggingface.co/deepghs/anime_head_detection`). **License: MIT**
- **`libonnxruntime_providers_webgpu.so`** — ONNX Runtime WebGPU execution provider 0.5.0 by Microsoft Corporation (`https://pypi.org/project/onnxruntime-ep-webgpu/`). **License: MIT**
