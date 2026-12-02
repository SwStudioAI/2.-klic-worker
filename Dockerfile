# syntax=docker/dockerfile:1
#
# kLic series worker — custom RunPod serverless image (Fase 2).
#
# Starts from the SAME stock worker-comfyui image the live endpoint runs
# and layers what the stock image does not have:
#   1. Wan 2.2 TI2V-5B model files (text/image-to-video scene clips)
#   2. The stavsap/comfyui-kokoro node pack (Kokoro-82M TTS, Spanish)
#   3. The kLic workflow templates under /opt/klic/workflows
#
# Base image verified on 2026-12-01 from the live endpoint
# (oc4bzuky9qb241, "ComfyUI 5.11.0"): the console shows the label
# runpod/worker-comfyui:main-base, resolved to
# registry.runpod.net/runpod-workers-worker-comfyui-main-dockerfile:b7574c8fc
#
# That Docker Hub tag is the BASE stage of the worker-comfyui Dockerfile
# (ComfyUI + torch, ~12 GB, no model files). The endpoint's own image
# also carries the FLUX checkpoint from the Dockerfile's downloader
# stage (default MODEL_TYPE=flux1-dev-fp8), so this Dockerfile downloads
# that checkpoint explicitly to stay equivalent.
#
ARG BASE_IMAGE=runpod/worker-comfyui:main-base
FROM ${BASE_IMAGE}

# ── FLUX.1-dev fp8 checkpoint (parity with the stock endpoint) ────────
RUN wget -q -O /comfyui/models/checkpoints/flux1-dev-fp8.safetensors \
    https://huggingface.co/Comfy-Org/flux1-dev/resolve/main/flux1-dev-fp8.safetensors

# ── Wan 2.2 TI2V-5B models (Apache-2.0) ────────────────────────────────
# File set and locations from the official Comfy-Org template note.
# Diffusion model and VAE come from Wan_2.2_ComfyUI_Repackaged, the text
# encoder from Wan_2.1_ComfyUI_repackaged. Total download ~17 GB.
RUN python3 - << 'PYEOF'
from huggingface_hub import hf_hub_download
import shutil

FILES = [
    ("Comfy-Org/Wan_2.2_ComfyUI_Repackaged",
     "split_files/diffusion_models/wan2.2_ti2v_5B_fp16.safetensors",
     "/comfyui/models/diffusion_models/wan2.2_ti2v_5B_fp16.safetensors"),
    ("Comfy-Org/Wan_2.2_ComfyUI_Repackaged",
     "split_files/vae/wan2.2_vae.safetensors",
     "/comfyui/models/vae/wan2.2_vae.safetensors"),
    ("Comfy-Org/Wan_2.1_ComfyUI_repackaged",
     "split_files/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors",
     "/comfyui/models/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors"),
]
for repo, path, dest in FILES:
    src = hf_hub_download(repo_id=repo, filename=path)
    shutil.copyfile(src, dest)
    print("installed", dest)
PYEOF

# ── Kokoro TTS node pack (stavsap/comfyui-kokoro) ──────────────────────
# Small audited pack: KokoroSpeaker / KokoroSpeakerCombiner /
# KokoroGenerator on kokoro-onnx. Spanish voices ef_dora, em_alex,
# em_santa. The pack downloads its ONNX model and voices file on first
# use into its own folder, so the first narration job on a fresh worker
# pays a one-time download.
RUN git clone --depth 1 https://github.com/stavsap/comfyui-kokoro.git \
        /comfyui/custom_nodes/comfyui-kokoro \
    && pip install --no-cache-dir \
        -r /comfyui/custom_nodes/comfyui-kokoro/requirements.txt

# ── kLic workflow templates (API format) ───────────────────────────────
COPY workflows/ /opt/klic/workflows/

# The stock handler executes arbitrary ComfyUI workflows sent by the API,
# so image, video and narration jobs all ride the same contract:
#   in : {"input": {"workflow": {...}, "images": [...]}}
#   out: output.images[] entries with base64 data + filename
# First F2 test must confirm the handler also returns the .mp4 and .flac
# files written by SaveVideo and SaveAudio in that same images list.
