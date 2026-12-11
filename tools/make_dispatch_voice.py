"""Build the dispatch radio clips for Leonida Patrol.

Voices: Piper (local neural TTS), en_US-lessac-high (dispatch), en_US-ryan-high (Jason, "j_" clips). Radio sound: ffmpeg.
Output: scripts/leonida_patrol/voice/<id>.opus (mono Ogg Opus, 24 kbit/s)
plus scripts/leonida_patrol/voice/lengths.txt (id seconds), which goes into
C.VOICE_LEN in the script.

Needs: piper-tts (pip install piper-tts), ffmpeg with libopus on PATH, and the two
Piper voices (.onnx + .onnx.json) from huggingface.co/rhasspy/piper-voices in a
folder given by PIPER_VOICES (default: ../../tools/piper-voices next to this repo).

Run:  python make_dispatch_voice.py   (with piper-tts installed in that Python)
"""

import os
import subprocess
import sys
import tempfile
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
MOD = os.path.dirname(HERE)
OUT = os.path.join(MOD, "scripts", "leonida_patrol", "voice")
VOICE_DIR = os.environ.get("PIPER_VOICES") or os.path.join(MOD, "..", "tools", "piper-voices")
VOICES = {
    "dispatch": os.path.join(VOICE_DIR, "en_US-lessac-high.onnx"),
    "jason": os.path.join(VOICE_DIR, "en_US-ryan-high.onnx"),
}
RATE = 16000
# loudness of the finished clips (1.0 = as made; 0.25 = about 12 dB quieter)
OUT_GAIN = 0.25

# Codes: Florida Highway Patrol 10-codes and signals (RadioReference wiki,
# "Highway Patrol (FL)"): 10-4 ok, 10-7 out of service, 10-8 in service,
# 10-15 prisoner in custody, 10-22 disregard, 10-31 in pursuit, 10-50 traffic
# stop (10-20 and tag), 10-51 en route, 10-98 completed/cleared; signal 1 DUI,
# signal 10 stolen vehicle, signal 99C confirmed computer hit.
# id -> (text, chirp in front, squelch at the end); "j_" ids are Jason's voice
UNIT = "unit one-four"
CLIPS = {
    # dispatch (lessac)
    "intro_1": ("All units, be advised.", True, False),
    "intro_2": ("Dispatch to all units.", True, False),
    "kind_traffic": ("Traffic violation in progress,", False, False),
    "kind_stolen": ("Signal ten, stolen vehicle reported,", False, False),
    "kind_dui": ("Signal one, possible D U I driver,", False, False),
    "kind_fugitive": ("Signal ninety-nine, wanted subject spotted,", False, False),
    "kind_pursuit": ("Ten thirty-one, units in pursuit, suspect fleeing at high speed,", False, False),
    "place_none": ("near your position.", False, False),
    "ask_1": ("Any unit available to respond?", False, True),
    "ask_2": ("Need a unit to respond, over.", False, True),
    "accept_1": ("Ten-four, one-four, show you ten fifty-one. Suspect is marked on your map.", True, True),
    "accept_2": ("Copy, one-four, ten fifty-one. Suspect is marked on your map.", True, True),
    "gone_1": ("Unit one-four, ten twenty-two, call is covered by another unit.", True, True),
    "gone_2": ("Ten twenty-two, one-four, another unit is responding.", True, True),
    "copy_1": ("Ten-four, one-four.", True, False),
    "copy_2": ("Copy, one-four.", True, False),
    "on_duty": ("Ten-four, one-four, you are ten-eight.", True, True),
    "off_duty": ("Ten-four, one-four, ten-seven. Have a good night.", True, True),
    "plate_clear": ("Tag comes back clear, no wants.", False, True),
    "plate_issue": ("Tag comes back with a registration or insurance issue.", False, True),
    "plate_stolen": ("Be advised, tag comes back signal ten, stolen vehicle. Use caution.", False, True),
    "pursuit": ("Ten-four, ten thirty-one in progress. Units in the area, assist one-four.", True, True),
    "custody": ("Ten-four, one-four, one in custody.", True, True),
    # Jason (ryan)
    "j_on_duty": ("Dispatch, " + UNIT + ", ten-eight.", True, True),
    "j_off_duty": ("Dispatch, " + UNIT + ", ten-seven, end of shift.", True, True),
    "j_enroute": ("Dispatch, " + UNIT + ", show me ten fifty-one.", True, True),
    "j_stop": ("Dispatch, " + UNIT + ", ten fifty,", True, False),
    "j_tag": ("tag", False, False),
    "j_end": ("over.", False, True),
    "j_pursuit": ("Dispatch, " + UNIT + ", ten thirty-one! Vehicle failed to stop,", True, False),
    "j_custody": ("Dispatch, " + UNIT + ", ten fifteen, one in custody.", True, True),
    "j_clear": ("Dispatch, " + UNIT + ", ten ninety-eight, clear.", True, True),
    "j_place_none": ("my location,", False, False),
}
# the tag, spelled with the phonetic alphabet
PHONETIC = {
    "a": "Alpha", "b": "Bravo", "c": "Charlie", "d": "Delta", "e": "Echo", "f": "Foxtrot",
    "g": "Golf", "h": "Hotel", "j": "Juliet", "k": "Kilo", "l": "Lima", "m": "Mike",
    "n": "November", "p": "Papa", "r": "Romeo", "s": "Sierra", "t": "Tango", "u": "Uniform",
    "v": "Victor", "w": "Whiskey", "x": "X-ray", "y": "Yankee", "z": "Zulu",
    "0": "Zero", "1": "One", "2": "Two", "3": "Three", "4": "Four", "5": "Five",
    "6": "Six", "7": "Seven", "8": "Eight", "9": "Niner",
}
for ch, word in PHONETIC.items():
    CLIPS["j_" + ch] = (word, False, False)

# place ids must match C.VOICE_PLACES in the script
PLACES = {
    "ambrosia": "Ambrosia", "balsero": "Balsero", "big_pine": "Big Pine",
    "buckskin": "Buckskin Swamp", "capri": "Capri", "civic": "Vice Civic Center",
    "dalton": "Dalton Island", "downtown": "Downtown", "draper": "Draper Island",
    "gloriana": "Gloriana Key", "grayson": "Grayson", "hamlet": "Hamlet",
    "key_lento": "Key Lento", "la_perle": "La Perle", "millport": "Millport",
    "mountainside": "Mountainside", "ocean_beach": "Ocean Beach",
    "port_gellhorn": "Port Gellhorn", "ranchers": "Ranchers", "salton": "Salton",
    "vice_beach": "Vice Beach", "airport": "Vice City Airport",
    "waning_sands": "Waning Sands", "vice_city": "Vice City", "vice_dale": "Vice Dale",
    "leonard": "Leonard County",
}
for pid, name in PLACES.items():
    CLIPS["place_" + pid] = (name + " area.", False, False)
    CLIPS["j_place_" + pid] = (name + " area,", False, False)


def run(args):
    subprocess.run(args, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)


def main():
    os.makedirs(OUT, exist_ok=True)
    tmp = tempfile.mkdtemp()
    chirp = os.path.join(tmp, "chirp.wav")
    squelch = os.path.join(tmp, "squelch.wav")
    run(["ffmpeg", "-y", "-f", "lavfi", "-i", "sine=frequency=1800:duration=0.06",
         "-f", "lavfi", "-i", "sine=frequency=2400:duration=0.07", "-filter_complex",
         f"[0][1]concat=n=2:v=0:a=1,volume=0.25,aresample={RATE}", chirp])
    run(["ffmpeg", "-y", "-f", "lavfi", "-i", "anoisesrc=color=white:amplitude=0.5:duration=0.22",
         "-af", f"highpass=f=800,lowpass=f=3500,afade=t=out:st=0.05:d=0.17,aresample={RATE}", squelch])
    silence = os.path.join(tmp, "silence.wav")
    run(["ffmpeg", "-y", "-f", "lavfi", "-i", f"anullsrc=r={RATE}:cl=mono", "-t", "0.01", silence])
    lengths = []
    for cid, (text, with_chirp, with_squelch) in CLIPS.items():
        raw = os.path.join(tmp, cid + "_raw.wav")
        voice = VOICES["jason" if cid.startswith("j_") else "dispatch"]
        subprocess.run([sys.executable, "-m", "piper", "-m", voice, "--length-scale", "0.88",
                        "--noise-scale", "0.75", "--noise-w-scale", "0.9",
                        "--sentence-silence", "0.1", "-f", raw],
                       input=text.encode("utf-8"), check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        done = os.path.join(tmp, cid + ".wav")
        head = chirp if with_chirp else silence
        tail = squelch if with_squelch else silence
        run(["ffmpeg", "-y", "-i", head, "-i", raw, "-i", tail,
             "-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=0.012:duration=30",
             "-filter_complex",
             f"[1:a]aresample={RATE},highpass=f=320,lowpass=f=3000,equalizer=f=1800:t=q:w=1.2:g=5,"
             "acompressor=threshold=-22dB:ratio=8:attack=3:release=60,volume=3,asoftclip=type=tanh,"
             "volume=0.7,areverse,silenceremove=start_periods=1:start_threshold=-50dB,areverse[v];"
             f"[0:a]aresample={RATE}[c];[2:a]aresample={RATE},volume=0.5[q];"
             "[c][v][q]concat=n=3:v=0:a=1[s];"
             f"[3:a]aresample={RATE},highpass=f=400,lowpass=f=3500[n];"
             "[s][n]amix=inputs=2:duration=first:normalize=0,alimiter=limit=0.9,aformat=channel_layouts=mono",
             "-ar", str(RATE), done])
        with wave.open(done) as w:
            secs = w.getnframes() / w.getframerate()
        run(["ffmpeg", "-y", "-i", done, "-af", f"volume={OUT_GAIN}", "-c:a", "libopus", "-b:a", "24k", "-ac", "1",
             os.path.join(OUT, cid + ".opus")])
        lengths.append((cid, secs))
        print(f"{cid:22s} {secs:5.2f} s  {text}")
    with open(os.path.join(OUT, "lengths.txt"), "w", encoding="utf-8") as f:
        for cid, secs in lengths:
            f.write(f"{cid} {secs:.2f}\n")


if __name__ == "__main__":
    main()
