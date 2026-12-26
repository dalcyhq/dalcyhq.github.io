#!/usr/bin/env python3
"""Render the site's original scripts with Kokoro-82M v1.0 on the CPU.

Use Python 3.12 with CPU torch 2.8.0, kokoro 0.9.4, misaki[en] 0.9.4 and the
spaCy en_core_web_sm 3.8.0 pipeline. The model directory contains config.json,
kokoro-v1_0.pth and voices/af_heart.pt from the official release at
https://huggingface.co/hexgrad/Kokoro-82M/tree/f3ff3571791e39611d31c381e3a41a3af07b4987

CUDA_VISIBLE_DEVICES="" OMP_NUM_THREADS=4 python media-src/synthesize-speech.py \
    dispatch /path/to/model dispatch-raw.wav
CUDA_VISIBLE_DEVICES="" OMP_NUM_THREADS=4 python media-src/synthesize-speech.py \
    coffee /path/to/model speech-en.wav
"""

import argparse
from pathlib import Path
import wave

from kokoro import KModel, KPipeline
import numpy as np
import torch


RATE = 24_000
SCRIPTS = {
    "dispatch": (
        1.0,
        (
            ("Canal relay.", 1.35),
            ("Um.", 0.41),
            ("The ship is in view. Keep the channel clear.", 0.10),
        ),
    ),
    "coffee": (
        1.0,
        (
            ("Today we are making coffee.", 0.30),
            ("Um.", 1.98),
            ("Start by heating the water.", 0.10),
        ),
    ),
}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("script", choices=SCRIPTS)
    parser.add_argument("model", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()

    torch.set_num_threads(4)
    torch.set_num_interop_threads(1)
    model = KModel(
        repo_id="hexgrad/Kokoro-82M",
        config=str(args.model / "config.json"),
        model=str(args.model / "kokoro-v1_0.pth"),
    ).eval()
    pipeline = KPipeline(lang_code="a", model=model, device="cpu", repo_id="hexgrad/Kokoro-82M")
    voice = torch.load(args.model / "voices" / "af_heart.pt", map_location="cpu", weights_only=True)
    speed, lines = SCRIPTS[args.script]
    pieces = [np.zeros(round(RATE * 0.05))]
    for text, pause in lines:
        for result in pipeline(text, voice=voice, speed=speed):
            samples = result.audio.numpy()
            audible = np.flatnonzero(np.abs(samples) > 0.006)
            edge = round(RATE * 0.035)
            pieces.append(samples[max(0, audible[0] - edge):audible[-1] + edge + 1])
            pieces.append(np.zeros(round(RATE * 0.10)))
        pieces[-1] = np.zeros(round(RATE * pause))

    samples = np.concatenate(pieces)
    samples *= 0.78 / np.max(np.abs(samples))
    with wave.open(str(args.output), "wb") as wav:
        wav.setparams((1, 2, RATE, 0, "NONE", "not compressed"))
        wav.writeframes(np.round(samples * 32767).astype("<i2").tobytes())


if __name__ == "__main__":
    main()
