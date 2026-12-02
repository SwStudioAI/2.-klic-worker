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
# (ComfyUI + torch, ~12 GB, no model files).
#
# NO FLUX checkpoint in this image: the first build (2026-12-01) died on
# RunPod's 1800 s build limit while moving a 32.5 GB layer. Image
# generation stays on the F1 endpoint (oc4bzuky9qb241), whose stock
# image already carries FLUX; this worker is video + voice only, which
# keeps the image near 29 GB and the build inside the limit.
#
ARG BASE_IMAGE=runpod/worker-comfyui:main-base
FROM ${BASE_IMAGE}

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

# ── Patched stock handler ──────────────────────────────────────────────
# handler.py is the stock worker-comfyui handler (upstream main
# b7574c8fc, the exact commit the base image was built from) with ONE
# kLic patch: it also returns files listed under the "audio" output
# key. The stock handler only harvests "images" (SaveImage/SaveVideo),
# so SaveAudio output (Kokoro narration .flac) was dropped and jobs
# completed as "success_no_images" (F2 smoke test, 2026-12-02).
# Verified contract after the patch:
#   in : {"input": {"workflow": {...}, "images": [...]}}
#   out: output.images[] entries with base64 data + filename
#   (.png from F1-style jobs, .mp4 from SaveVideo, .flac from SaveAudio)
COPY handler.py /handler.py
