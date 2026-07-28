"""
Modele Kyutai Pocket TTS (texte -> voix), avec support de deux voix clonees
distinctes, selectionnables par requete via le champ voice_id.
Tourne entierement sur CPU, aucune VRAM utilisee.

Le modele et les deux voix clonees sont charges UNE SEULE FOIS au demarrage
et restent en memoire entre chaque requete.

Lancement : automatique, via narratorTTS.gd au demarrage du jeu.
Arguments : [chemin_voix_reference_1] [chemin_voix_reference_2] [port]
"""

import os
import sys
import time

_t0 = time.perf_counter()

def _log_elapsed(message: str) -> None:
    print(f"[timing] {message} : {time.perf_counter() - _t0:.2f}s")
    return

os.environ["HF_HUB_OFFLINE"] = "1"

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
LOG_PATH = os.path.join(BASE_DIR, "narrator_pocket_tts_server.log")

_log_file = open(LOG_PATH, "w", buffering=1, encoding="utf-8")
sys.stdout = _log_file
sys.stderr = _log_file

import numpy as np
from fastapi import FastAPI, HTTPException
from fastapi.responses import Response
from pydantic import BaseModel
from pocket_tts import TTSModel

_log_elapsed("Imports termines")

DEFAULT_VOICE_REFERENCE_1 = os.path.join(BASE_DIR, "voice_reference_fr_15s.wav")
DEFAULT_VOICE_REFERENCE_2 = os.path.join(BASE_DIR, "voice_reference_fr_15s_2.wav")
VOICE_REFERENCE_PATH_1 = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_VOICE_REFERENCE_1
VOICE_REFERENCE_PATH_2 = sys.argv[2] if len(sys.argv) > 2 else DEFAULT_VOICE_REFERENCE_2
PORT = int(sys.argv[3]) if len(sys.argv) > 3 else 8123
LANGUAGE = "french_24l"

print(f"[narrator_pocket_tts_server] Dossier de base : {BASE_DIR}")
print(f"[narrator_pocket_tts_server] Voix 1 : {VOICE_REFERENCE_PATH_1}")
print(f"[narrator_pocket_tts_server] Voix 2 : {VOICE_REFERENCE_PATH_2}")

for path in (VOICE_REFERENCE_PATH_1, VOICE_REFERENCE_PATH_2):
    if not os.path.isfile(path):
        raise FileNotFoundError(f"Echantillon de voix introuvable : {path}")

print("Chargement de Pocket TTS (francais, quantise)...")
tts_model = TTSModel.load_model(language=LANGUAGE, quantize=True)
SAMPLE_RATE = tts_model.sample_rate
_log_elapsed("Modele charge")

print("Traitement des voix de reference (une seule fois)...")
voice_states = {
    "voice1": tts_model.get_state_for_audio_prompt(VOICE_REFERENCE_PATH_1),
    "voice2": tts_model.get_state_for_audio_prompt(VOICE_REFERENCE_PATH_2),
}
_log_elapsed("Voix traitees")
print("Voix pretes. Narrateur operationnel sur /tts.")


app = FastAPI(title="Narrateur IA - Pocket TTS")


class TTSRequest(BaseModel):
    text: str
    voice_id: str = "voice1"


def _tensor_to_pcm16(audio_tensor) -> bytes:
    audio = audio_tensor.squeeze().cpu().numpy()
    audio = np.clip(audio, -1.0, 1.0)
    audio_int16 = (audio * 32767.0).astype(np.int16)
    return audio_int16.tobytes()


@app.post("/tts")
def tts(req: TTSRequest):
    voice_state = voice_states.get(req.voice_id)
    if voice_state is None:
        raise HTTPException(
            status_code=400,
            detail=f"voice_id inconnu : '{req.voice_id}' (attendu : {list(voice_states.keys())})",
        )
    audio = tts_model.generate_audio(voice_state, req.text)
    pcm_bytes = _tensor_to_pcm16(audio)
    headers = {"X-Sample-Rate": str(SAMPLE_RATE)}
    return Response(content=pcm_bytes, media_type="application/octet-stream", headers=headers)


@app.get("/health")
def health():
    return {"status": "ok"}


import uvicorn
_log_elapsed("Demarrage d'uvicorn")
uvicorn.run(app, host="127.0.0.1", port=PORT)