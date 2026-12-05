"""Offline dictation: PipeWire/PulseAudio recording and a local Vosk model. Audio never leaves the computer."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import threading

PYTHON = "/usr/bin/python3.9"  # the interpreter that has the vosk package
MODEL = Path.home()/"vosk-model-small-ru-0.22"
LIMIT = 300  # seconds
SCRIPT = r"""
import json,sys,wave
from vosk import Model,KaldiRecognizer,SetLogLevel
SetLogLevel(-1)
w=wave.open(sys.argv[2],"rb");r=KaldiRecognizer(Model(sys.argv[1]),w.getframerate())
parts=[]
while True:
    d=w.readframes(8000)
    if not d:break
    if r.AcceptWaveform(d):parts.append(json.loads(r.Result()).get("text",""))
parts.append(json.loads(r.FinalResult()).get("text",""))
print(" ".join(p for p in parts if p).strip())
"""

def recorder():
    return shutil.which("parecord") or shutil.which("pw-record")

def available():
    return bool(recorder() and os.path.exists(PYTHON) and (MODEL/"conf").is_dir())

class Recorder:
    def __init__(self,desk,glib):
        self.d=desk;self.glib=glib;self.proc=None;self.key=None;self.dir=None;self.timer=None

    def start(self,key):
        if self.proc:return
        if not available():raise ValueError("Диктовка недоступна: нужны запись звука и локальная модель Vosk.")
        self.key=key
        self.dir=tempfile.mkdtemp(prefix="acc-voice-")
        path=os.path.join(self.dir,"voice.wav")
        tool=recorder()
        args=([tool,"--rate=16000","--channels=1","--format=s16le","--file-format=wav",path] if tool.endswith("parecord")
              else [tool,"--rate","16000","--channels","1","--format","s16",path])
        self.proc=subprocess.Popen(args,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        self.timer=self.glib.timeout_add_seconds(LIMIT,lambda:self.stop(True))
        self.d.send("dictation",state="recording",key=key)

    def cancel(self):
        if self.timer:self.glib.source_remove(self.timer);self.timer=None
        if self.proc:
            self.proc.terminate()
            try:self.proc.wait(3)
            except subprocess.TimeoutExpired:self.proc.kill()
            self.proc=None
        if self.dir:shutil.rmtree(self.dir,ignore_errors=True);self.dir=None

    def stop(self,expired=False):
        if not self.proc:return False
        if self.timer and not expired:self.glib.source_remove(self.timer)
        self.timer=None
        proc,folder,key=self.proc,self.dir,self.key
        self.proc=None;self.dir=None
        proc.terminate()
        try:proc.wait(3)
        except subprocess.TimeoutExpired:proc.kill()
        self.d.send("dictation",state="transcribing",key=key)
        def work():
            text,error="",""
            try:
                # vosk lives in the user's site-packages, so no -I; -E and an empty working folder keep imports clean.
                r=subprocess.run([PYTHON,"-E","-c",SCRIPT,str(MODEL),os.path.join(folder,"voice.wav")],
                                 capture_output=True,timeout=180,text=True,cwd=folder)
                text=r.stdout.strip()
                if r.returncode:error="Не удалось распознать запись."
                elif not text:error="Речь не распознана. Говорите ближе к микрофону."
            except (OSError,subprocess.SubprocessError):error="Не удалось распознать запись."
            finally:shutil.rmtree(folder,ignore_errors=True)
            self.glib.idle_add(lambda:self.d.send("dictation",state="done",key=key,text=text,error=error))
        threading.Thread(target=work,daemon=True).start()
        return False
