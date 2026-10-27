"""
Modele Kyutai Pocket TTS (texte -> voix), avec support de deux voix clonees
distinctes, selectionnables par requete via le champ voice_id.
Tourne entierement sur CPU, aucune VRAM utilisee.

Le modele et les deux voix clonees sont charges UNE SEULE FOIS au demarrage
et restent en memoire entre chaque requete.

Deux endpoints :
  POST /tts_stream : renvoie l'audio (PCM 16 bits mono) par morceaux, des qu'ils
                     sont generes. C'est celui qu'utilise le jeu.
  POST /tts        : renvoie l'audio complet une fois la phrase terminee
                     (conserve pour les tests).

Les print() vont dans narrator_pocket_tts_server.log (a cote de ce script).

Lancement : automatique, via narratorTTS.gd au demarrage du jeu.
Arguments : [chemin_voix_reference_1] [chemin_voix_reference_2] [port]
"""

import os
import sys
import threading
import time
import faulthandler

_t0 = time.perf_counter()

def _log_elapsed(message: str) -> None:
    print(f"[timing] {message} : {time.perf_counter() - _t0:.2f}s")
    return

os.environ["HF_HUB_OFFLINE"] = "1"

BASE_DIR = os.path.dirname(os.path.abspath(__file__))
LOG_PATH = os.path.join(BASE_DIR, "narrator_pocket_tts_server.log")

if os.path.exists(LOG_PATH) and os.path.getsize(LOG_PATH) > 1_000_000:
    os.remove(LOG_PATH)  # évite un log qui grossit sans fin
_log_file = open(LOG_PATH, "a", buffering=1, encoding="utf-8")
sys.stdout = _log_file
sys.stderr = _log_file

import numpy as np
import torch
from fastapi import FastAPI, HTTPException
from fastapi.responses import Response, StreamingResponse
from pydantic import BaseModel
from pocket_tts import TTSModel

_log_elapsed("Imports termines")

# Meilleur reglage mesure sur ce PC (benchmark threads) : 2 threads
TORCH_THREADS = 2
torch.set_num_threads(TORCH_THREADS)

DEFAULT_VOICE_REFERENCE_1 = os.path.join(BASE_DIR, "voice_reference_fr_15s.wav")
DEFAULT_VOICE_REFERENCE_2 = os.path.join(BASE_DIR, "voice_reference_fr_15s_2.wav")
VOICE_REFERENCE_PATH_1 = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_VOICE_REFERENCE_1
VOICE_REFERENCE_PATH_2 = sys.argv[2] if len(sys.argv) > 2 else DEFAULT_VOICE_REFERENCE_2
PORT = int(sys.argv[3]) if len(sys.argv) > 3 else 8123
LANGUAGE = "french_24l"

print(f"[narrator_pocket_tts_server] Dossier de base : {BASE_DIR}")
print(f"[narrator_pocket_tts_server] Voix 1 : {VOICE_REFERENCE_PATH_1}")
print(f"[narrator_pocket_tts_server] Voix 2 : {VOICE_REFERENCE_PATH_2}")
print(f"[narrator_pocket_tts_server] Langue : {LANGUAGE} | threads torch : {torch.get_num_threads()}")

for path in (VOICE_REFERENCE_PATH_1, VOICE_REFERENCE_PATH_2):
    if not os.path.isfile(path):
        raise FileNotFoundError(f"Echantillon de voix introuvable : {path}")

print("Chargement de Pocket TTS (francais, quantise)...")
tts_model = TTSModel.load_model(language=LANGUAGE, quantize=True, temp=0.3)
SAMPLE_RATE = tts_model.sample_rate
_log_elapsed("Modele charge")

print("Traitement des voix de reference (une seule fois)...")
voice_states = {
    "voice1": tts_model.get_state_for_audio_prompt(VOICE_REFERENCE_PATH_1),
    "voice2": tts_model.get_state_for_audio_prompt(VOICE_REFERENCE_PATH_2),
}
_log_elapsed("Voix traitees")
print("Voix pretes. Narrateur operationnel sur /tts et /tts_stream.")


app = FastAPI(title="Narrateur IA - Pocket TTS")

# Le modele n'est pas prevu pour generer deux phrases en meme temps
generation_lock = threading.Lock()
# Si une génération n'avance plus pendant STALL_S secondes (verrou jamais libéré, modèle figé...),
# le serveur écrit dans le log ce que fait chaque thread puis s'arrête. Le jeu relance alors un serveur neuf.
STALL_S = 20
active_requests = set()                  # requêtes /tts_stream en attente du verrou ou en génération
last_progress = {"t": time.monotonic()}  # dernière fois que la génération a avancé


def _watchdog():
    while True:
        time.sleep(2)
        t = last_progress["t"]
        if active_requests and t is not None and time.monotonic() - t > STALL_S:
            print(f"[watchdog] aucune progression depuis {STALL_S} s, arret du serveur")
            faulthandler.dump_traceback(file=_log_file)
            _log_file.flush()
            os._exit(1)


threading.Thread(target=_watchdog, daemon=True).start()


class TTSRequest(BaseModel):
    text: str
    voice_id: str = "voice1"


def _tensor_to_pcm16(audio_tensor) -> bytes:
    audio = np.atleast_1d(audio_tensor.squeeze().cpu().numpy())
    audio = np.clip(audio, -1.0, 1.0)
    audio_int16 = (audio * 32767.0).astype(np.int16)
    return audio_int16.tobytes()


def _get_voice_state(voice_id: str):
    voice_state = voice_states.get(voice_id)
    if voice_state is None:
        raise HTTPException(
            status_code=400,
            detail=f"voice_id inconnu : '{voice_id}' (attendu : {list(voice_states.keys())})",
        )
    return voice_state


@app.post("/tts")
def tts(req: TTSRequest):
    voice_state = _get_voice_state(req.voice_id)
    t = time.perf_counter()
    with generation_lock:
        audio = tts_model.generate_audio(voice_state, req.text)
    pcm_bytes = _tensor_to_pcm16(audio)
    audio_s = len(pcm_bytes) / 2 / SAMPLE_RATE
    elapsed = time.perf_counter() - t
    print(f"[tts] {len(req.text)} caracteres -> {audio_s:.2f} s d'audio en {elapsed:.2f} s")
    headers = {"X-Sample-Rate": str(SAMPLE_RATE)}
    return Response(content=pcm_bytes, media_type="application/octet-stream", headers=headers)


@app.post("/tts_stream")
def tts_stream(req: TTSRequest):
    voice_state = _get_voice_state(req.voice_id)
    request_t0 = time.perf_counter()
    print(f"[stream] requete recue : {req.voice_id}, {len(req.text)} caracteres")

    def audio_chunks():
        request_id = object()
        if not active_requests:
            last_progress["t"] = time.monotonic()  # serveur au repos : le chrono repart de maintenant
        active_requests.add(request_id)
        n_chunks = 0
        n_samples = 0
        try:
            with generation_lock:
                last_progress["t"] = time.monotonic()
                lock_wait = time.perf_counter() - request_t0
                if lock_wait > 0.05:
                    print(f"[stream] attente du verrou de generation : {lock_wait * 1000:.0f} ms")
                for chunk in tts_model.generate_audio_stream(voice_state, req.text):
                    pcm = _tensor_to_pcm16(chunk)
                    if not pcm:
                        continue
                    n_chunks += 1
                    n_samples += len(pcm) // 2
                    if n_chunks == 1:
                        first_ms = (time.perf_counter() - request_t0) * 1000
                        print(f"[stream] premier morceau pret apres {first_ms:.0f} ms ({len(pcm) // 2} echantillons)")
                    last_progress["t"] = None  # on attend que le jeu lise le morceau : pas un blocage du serveur
                    yield pcm
                    last_progress["t"] = time.monotonic()
        finally:
            active_requests.discard(request_id)
        elapsed = time.perf_counter() - request_t0
        audio_s = n_samples / SAMPLE_RATE
        ratio = elapsed / audio_s if audio_s > 0 else 0.0
        print(f"[stream] termine : {n_chunks} morceaux, {audio_s:.2f} s d'audio en {elapsed:.2f} s ({ratio:.2f}x la duree de l'audio)")

    headers = {"X-Sample-Rate": str(SAMPLE_RATE)}
    return StreamingResponse(audio_chunks(), media_type="application/octet-stream", headers=headers)


@app.get("/health")
def health():
    return {"status": "ok"}


import uvicorn
_log_elapsed("Demarrage d'uvicorn")
uvicorn.run(app, host="127.0.0.1", port=PORT)