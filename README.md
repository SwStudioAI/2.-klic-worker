# kLic series worker (RunPod) — Fase 2

Imagen propia de RunPod para generar las series de kLic con IA: clips de
video y narración, además de las imágenes de la Fase 1. Se construye
sobre la misma imagen stock de `runpod-workers/worker-comfyui` que corre
el endpoint vivo (`oc4bzuky9qb241`, "ComfyUI 5.11.0") y le suma dos
piezas gratuitas de código abierto. El contrato con la API no cambia.

## Qué trae la imagen

1. **Wan 2.2 TI2V-5B** (Apache-2.0): convierte la imagen de cada escena
   en un clip vertical de ~5 s (image-to-video), o genera el clip solo
   desde el texto (text-to-video). Un solo modelo para las dos cosas,
   24 fps, cabe de sobra en la GPU de 24 GB del endpoint.
   Archivos (~17 GB, de los repos repackaged de Comfy-Org):
   `wan2.2_ti2v_5B_fp16.safetensors`, `wan2.2_vae.safetensors`,
   `umt5_xxl_fp8_e4m3fn_scaled.safetensors`.
2. **Kokoro-82M vía stavsap/comfyui-kokoro** (nodo MIT, modelo
   Apache-2.0): narración TTS de cada `script_text`. Voces en español:
   `ef_dora`, `em_alex`, `em_santa`. El nodo descarga su modelo ONNX y
   las voces la primera vez que se usa en cada worker.
3. **Workflows de kLic** en `/opt/klic/workflows`:
   `flux_txt2img.json` (Fase 1, verificado en vivo),
   `wan22_t2v.json` y `wan22_i2v.json` (convertidos de la plantilla
   oficial de Comfy-Org `video_wan2_2_5B_ti2v.json`, ya en vertical
   704×1280) y `kokoro_tts.json` (construido desde el código del nodo).

## Cómo lo usa la API

La API construye los mismos workflows en código
(`app/services/comfy_workflows.py`) y los manda al endpoint:

- `POST /studio/scenes/{id}/generate-clip`: clip Wan 2.2; si la escena
  tiene imagen, va como primer frame (la API la manda en
  `input.images` como `scene_start.<ext>`).
- `POST /studio/scenes/{id}/generate-audio`: narración Kokoro.
- `POST /studio/episodes/{id}/generate-media`: encola narraciones y
  clips de todo el capítulo (cola `studio:generate`, kinds audio/clip).

El render final ya sabe usar el clip: si la escena tiene
`video_asset_id`, el render worker lo repite en bucle hasta cubrir la
duración de la escena, con la narración encima y el texto como subtítulo.

## Pasos para construir y publicar

1. En la consola de RunPod, abrir el endpoint y copiar la referencia
   exacta de la imagen actual; fijarla en `BASE_IMAGE` del Dockerfile
   (no adivinar el tag).
2. Construir la imagen y subirla a un registro:
   `docker build -t <registro>/klic-worker:f2 .` y `docker push`.
   Alternativa sin Docker local: crear el endpoint/release desde un
   repo de GitHub con este Dockerfile (RunPod construye la imagen).
3. En el endpoint: **New release** apuntando a la imagen nueva, con la
   misma configuración (GPU 24 GB, max workers 1, escala a cero).
4. Pruebas de humo contra la release nueva, en este orden:
   el workflow FLUX de la Fase 1, el de Kokoro y el de Wan i2v.
5. Recién entonces pasar el endpoint a la release nueva.

## Punto a confirmar en la primera prueba

El handler stock devuelve los archivos guardados como base64 en
`output.images[]` (así llegaron los PNG de la Fase 1). La primera prueba
de la Fase 2 debe confirmar que también devuelve ahí el `.mp4` de
SaveVideo y el `.flac` de SaveAudio; la API busca los archivos por
extensión en `output.images` y `output.videos`, así que si la release
los separa en otra lista, el ajuste es de una línea.

## Costos de referencia (verificados el 1 dic 2026)

- GPU 24 GB del endpoint: $0.75/h activa, $0 en reposo.
- Un capítulo de 60–90 s (12–18 clips) se estimó en $0.20–0.50 de GPU.
