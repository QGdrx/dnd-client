"""Benchmark Pocket TTS sur CPU : quantize on/off x nombre de threads."""
import os
import sys
import time

os.environ["HF_HUB_OFFLINE"] = "1"

import torch
from pocket_tts import TTSModel

VOICE = sys.argv[1]
LANGUAGE = "french_24l"
TEXTS = [
    "Une torche... Quel effort.",
    "Ah, un bronze. Ça ne changera rien à ton sort.",
    "Un loup ? Quel spectacle pathétique. Tu as vraiment cru que tu allais me divertir avec ça ?",
]

cores = os.cpu_count() or 1
print(f"torch {torch.__version__} | CUDA dispo : {torch.cuda.is_available()} | "
      f"threads par défaut : {torch.get_num_threads()} | coeurs logiques : {cores}")

thread_counts = sorted({t for t in (1, 2, 4, 6, 8, torch.get_num_threads()) if t <= cores})

for quantize in (True, False):
    t0 = time.perf_counter()
    model = TTSModel.load_model(language=LANGUAGE, quantize=quantize)
    load_s = time.perf_counter() - t0
    state = model.get_state_for_audio_prompt(VOICE)
    model.generate_audio(state, "Prêt.")  # chauffe
    print(f"\nquantize={quantize} (chargement {load_s:.1f} s)")
    for threads in thread_counts:
        torch.set_num_threads(threads)
        gen_s = 0.0
        audio_s = 0.0
        for text in TEXTS:
            t = time.perf_counter()
            audio = model.generate_audio(state, text)
            gen_s += time.perf_counter() - t
            audio_s += audio.squeeze().numel() / model.sample_rate
        print(f"  threads={threads:2d} : {gen_s / audio_s:.2f}x la durée de l'audio "
              f"({audio_s:.0f} s d'audio générées en {gen_s:.0f} s)")