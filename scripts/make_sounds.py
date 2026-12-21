"""Synthesises Casper's sounds. Original, no samples. Run: python3 scripts/make_sounds.py Resources/Sounds"""
import math, struct, sys, wave
SR = 48000
def note(f, dur, at=0.0, amp=0.3, slide=1.0, decay=5.0):
    """A soft glass tone with a breath of slide, which is what makes it sound like a ghost."""
    def s(t):
        t -= at
        if t < 0 or t > dur: return 0.0
        x = t / dur
        env = min(1, t / 0.006) * math.exp(-decay * x) * min(1, (dur - t) / 0.02)
        ph = 2 * math.pi * f * (t * slide + (1 - slide) * dur * (1 - math.exp(-t / dur * 6)) / 6 if slide != 1 else t)
        return amp * env * (math.sin(ph) + 0.22 * math.sin(2.0 * ph) * math.exp(-3 * x) + 0.08 * math.sin(3.01 * ph) * math.exp(-8 * x))
    return s
A4, D5, E5, A5, B5, E6, A6 = 440, 587.33, 659.25, 880, 987.77, 1318.5, 1760
SOUNDS = {
    "start":  (0.20, [note(A5, 0.10, 0, .26, 0.94), note(E6, 0.14, 0.055, .24)]),            # up: I'm listening
    "lock":   (0.30, [note(A5, 0.10, 0, .22), note(E6, 0.12, .06, .22), note(A6, .17, .12, .18)]),  # up twice: hands-free
    "stop":   (0.14, [note(E6, 0.12, 0, .16, 1.05)]),                                          # a small tick: got it
    "done":   (0.34, [note(B5, 0.12, 0, .20), note(E5, .30, .05, .20), note(E6, .28, .05, .16)]),  # lands: pasted
    "cancel": (0.22, [note(E5, 0.10, 0, .20, 1.06), note(A4, 0.15, .06, .20, 1.06)]),        # down: dropped
    "error":  (0.30, [note(D5, 0.11, 0, .24), note(D5, 0.15, .13, .24)]),                      # two knocks: look here
}
for name, (length, parts) in SOUNDS.items():
    data = [max(-1, min(1, sum(p(i / SR) for p in parts))) for i in range(int(length * SR))]
    with wave.open(f"{sys.argv[1]}/{name}.wav", "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(b"".join(struct.pack("<h", int(v * 32767)) for v in data))
    print(name, f"{length*1000:.0f}ms peak {max(map(abs, data)):.2f}")
