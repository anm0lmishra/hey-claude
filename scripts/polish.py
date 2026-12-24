# Trims, evens out and softens the edges of a recorded line: polish.py in.wav out.wav
import array, math, sys, wave
w = wave.open(sys.argv[1]); sr = w.getframerate()
s = [x / 32768 for x in array.array('h', w.readframes(w.getnframes()))]
peak = max(map(abs, s)); loud = [i for i, x in enumerate(s) if abs(x) > peak * 0.02]
s = s[max(0, loud[0] - sr // 40):loud[-1] + sr // 8]
voiced = [x * x for x in s if abs(x) > peak * 0.05]
gain = min(0.17 / math.sqrt(sum(voiced) / len(voiced)), 0.93 / peak)
n, m = sr // 100, sr // 12
s = [x * gain * min(1, i / n, (len(s) - 1 - i) / m) for i, x in enumerate(s)]
o = wave.open(sys.argv[2], 'wb'); o.setnchannels(1); o.setsampwidth(2); o.setframerate(sr)
o.writeframes(array.array('h', [int(x * 32767) for x in s]).tobytes()); o.close()
