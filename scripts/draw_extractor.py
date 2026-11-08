#!/usr/bin/env python3
"""
Autonomous Lineart & Drawing Extractor for DankMaterialShell (DMS).
Extracts lineart stroke maps using onnxruntime without external suite dependencies.
"""

import sys
import os
import argparse
import hashlib
import time
from pathlib import Path

def get_file_sha256(filepath: str) -> str:
    hasher = hashlib.sha256()
    with open(filepath, "rb") as f:
        while chunk := f.read(65536):
            hasher.update(chunk)
    return hasher.hexdigest()

def find_model_path(custom_path: str = None) -> str:
    if custom_path and os.path.exists(custom_path):
        return custom_path
    
    candidates = [
        "/usr/share/skwd-deck/models/drawing/lineart.onnx",
        os.path.expanduser("~/.local/share/dms-models/lineart.onnx"),
        os.path.expanduser("~/.config/dms/models/lineart.onnx")
    ]
    for c in candidates:
        if os.path.exists(c):
            return c
    return ""

def main():
    parser = argparse.ArgumentParser(description="Extract lineart from wallpaper using ONNX Runtime")
    parser.add_argument("--input", "-i", required=True, help="Input wallpaper path")
    parser.add_argument("--output", "-o", default="", help="Output lineart path (default: cache directory)")
    parser.add_argument("--model", "-m", default="", help="Path to lineart.onnx")
    parser.add_argument("--max-size", type=int, default=1280, help="Max width/height for processing (default: 1280)")
    parser.add_argument("--force", action="store_true", help="Force recomputation even if cache exists")
    args = parser.parse_args()

    input_path = os.path.abspath(args.input)
    if not os.path.exists(input_path):
        print(f"Error: input file does not exist: {input_path}", file=sys.stderr)
        sys.exit(1)

    model_path = find_model_path(args.model)
    if not model_path:
        print("Error: lineart.onnx model not found in standard paths", file=sys.stderr)
        sys.exit(2)

    # Determine cache destination
    cache_dir = Path.home() / ".cache" / "dms-transitions"
    cache_dir.mkdir(parents=True, exist_ok=True)
    
    file_hash = get_file_sha256(input_path)
    output_path = args.output or str(cache_dir / f"{file_hash}_lineart.png")

    if os.path.exists(output_path) and not args.force:
        print(f"Cache hit: {output_path}")
        print(output_path)
        sys.exit(0)

    try:
        import onnxruntime as ort
        import numpy as np
        from PIL import Image
    except ImportError as e:
        print(f"Error importing dependencies (onnxruntime, numpy, PIL): {e}", file=sys.stderr)
        sys.exit(3)

    t0 = time.time()
    img = Image.open(input_path).convert("RGB")
    orig_w, orig_h = img.size

    # Resize keeping aspect ratio for fast inference
    scale = min(args.max_size / max(orig_w, orig_h), 1.0)
    target_w = int(orig_w * scale)
    target_h = int(orig_h * scale)
    img_resized = img.resize((target_w, target_h), Image.Resampling.LANCZOS)

    arr = np.array(img_resized).astype(np.float32) / 255.0
    arr = np.transpose(arr, (2, 0, 1))  # HWC -> CHW
    arr = np.expand_dims(arr, 0)        # -> 1CHW

    # Setup ONNX session
    available_providers = ort.get_available_providers()
    providers = []
    if "CUDAExecutionProvider" in available_providers:
        providers.append("CUDAExecutionProvider")
    providers.append("CPUExecutionProvider")

    sess = ort.InferenceSession(model_path, providers=providers)
    input_name = sess.get_inputs()[0].name
    out = sess.run(None, {input_name: arr})[0]

    # Convert output [1, 1, H, W] to uint8 grayscale
    line_arr = (out[0, 0] * 255.0).clip(0, 255).astype(np.uint8)
    line_img = Image.fromarray(line_arr)

    # Restore to original image dimensions if needed
    if (target_w, target_h) != (orig_w, orig_h):
        line_img = line_img.resize((orig_w, orig_h), Image.Resampling.BILINEAR)

    line_img.save(output_path, "PNG")
    dt = time.time() - t0
    print(f"Lineart extracted in {dt:.2f}s -> {output_path}")
    print(output_path)

if __name__ == "__main__":
    main()
