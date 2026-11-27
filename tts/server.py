#!/usr/bin/env python3
"""Local Kokoro TTS server for Jarvis. POST text to http://127.0.0.1:8765/?voice=bm_george&speed=1.0 → WAV."""
import io, sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse, parse_qs
import soundfile as sf
from kokoro_onnx import Kokoro

import re
HERE = Path(__file__).resolve().parent

ONES = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split()
TENS = {2: "twenty", 3: "thirty", 4: "forty", 5: "fifty"}

def words(n):
    if n < 20: return ONES[n]
    t, o = divmod(n, 10)
    return TENS[t] + ("" if o == 0 else " " + ONES[o])

def period(h24):
    return "in the morning" if h24 < 12 else "in the afternoon" if h24 < 17 else "in the evening" if h24 < 21 else "at night"

def spoken_time(h, m, ampm=None):
    """'15:00' → 'three in the afternoon', '4:30 PM' → 'four thirty in the afternoon', '9:05' → 'nine oh five'.
    Avoids 'p.m.' (the voice pauses on the dots)."""
    if ampm:
        h24 = (h % 12) + (12 if ampm.upper().startswith("P") else 0)
    else:
        h24 = h if h > 12 or h == 0 else None   # bare 1–12 stays ambiguous
    if h24 is not None and m == 0 and h24 in (0, 12):
        return "midnight" if h24 == 0 else "noon"
    h12 = (h24 % 12 or 12) if h24 is not None else (h or 12)
    hour = words(h12)
    mins = "" if m == 0 else (" oh " + ONES[m] if m < 10 else " " + words(m))
    if h24 is None:
        return hour + (" o'clock" if m == 0 else mins)
    return hour + mins + " " + period(h24)

def normalize(text):
    text = re.sub(r"\b(\d{1,2}):(\d{2})\s*([AaPp])\.?\s?[Mm]\.?",
                  lambda m: spoken_time(int(m[1]), int(m[2]), m[3] + "M") + ("." if m[0].endswith(".") else ""), text)
    text = re.sub(r"\b(\d{1,2}):(\d{2})\b",
                  lambda m: spoken_time(int(m[1]), int(m[2])) if int(m[1]) < 24 and int(m[2]) < 60 else m[0], text)
    text = re.sub(r"\b(\d{1,2})\s*([AaPp])\.?[Mm]\.?(?=\W|$)",
                  lambda m: spoken_time(int(m[1]), 0, m[2] + "M") + ("." if m[0].endswith(".") else ""), text)
    text = re.sub(r"\b(\d+)\s*min\b", lambda m: m[1] + " minutes", text)
    return text
kokoro = Kokoro(str(HERE / "kokoro-v1.0.onnx"), str(HERE / "voices-v1.0.bin"))

class H(BaseHTTPRequestHandler):
    def do_POST(self):
        q = parse_qs(urlparse(self.path).query)
        voice = q.get("voice", ["bm_george"])[0]
        speed = float(q.get("speed", ["1.0"])[0])
        text = self.rfile.read(int(self.headers.get("Content-Length", 0))).decode("utf-8").strip()
        try:
            samples, sr = kokoro.create(normalize(text), voice=voice, speed=speed, lang="en-gb")
            buf = io.BytesIO(); sf.write(buf, samples, sr, format="WAV"); data = buf.getvalue()
            self.send_response(200); self.send_header("Content-Type", "audio/wav")
            self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
        except Exception as e:
            self.send_response(500); self.end_headers(); self.wfile.write(str(e).encode())
    def log_message(self, *a): pass

if __name__ == "__main__":
    ThreadingHTTPServer(("127.0.0.1", 8765), H).serve_forever()
