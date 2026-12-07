#!/usr/bin/env python3
import os
import signal
import subprocess
import threading
import queue
import shutil
from pathlib import Path

MODEL = Path.home() / '.local/share/piper-voices/es_MX-laura-high.onnx'
MUTE_FILE = Path.home() / '.cache/notify-tts.muted'
VOL_FILE = Path.home() / '.cache/notify-tts.volume'
SPEED_FILE = Path.home() / '.cache/notify-tts.speed'
PIPER = shutil.which('piper-tts') or shutil.which('piper') or str(Path.home() / '.local/bin/piper-tts')
PW_CAT = shutil.which('pw-cat') or '/usr/bin/pw-cat'
DBUS_MONITOR = shutil.which('dbus-monitor') or '/usr/bin/dbus-monitor'

q = queue.Queue()
stop_event = threading.Event()
current_proc_lock = threading.Lock()
current_procs = []  # [piper_proc, pwcat_proc]


def log(msg):
    print(msg, flush=True)


def ensure_cache():
    VOL_FILE.parent.mkdir(parents=True, exist_ok=True)
    if not VOL_FILE.exists():
        VOL_FILE.write_text('80\n', encoding='utf-8')
    if not SPEED_FILE.exists():
        SPEED_FILE.write_text('100\n', encoding='utf-8')


def read_volume():
    try:
        v = int(VOL_FILE.read_text(encoding='utf-8').strip())
    except Exception:
        v = 80
    return max(0, min(100, v))


def read_speed():
    # speed percent: 50-200 (100 = normal). piper length-scale = 100/speed.
    try:
        v = int(float(SPEED_FILE.read_text(encoding='utf-8').strip()))
    except Exception:
        v = 100
    return max(50, min(200, v))


def is_muted():
    return MUTE_FILE.exists()


def speak(text):
    if stop_event.is_set() or is_muted():
        return
    text = ' '.join(str(text).split()).strip()
    if not text:
        return
    if not MODEL.exists():
        log(f'notify-tts: model not found: {MODEL}')
        return
    if not os.path.exists(PIPER):
        log(f'notify-tts: piper not found: {PIPER}')
        return

    vol = read_volume() / 100.0
    vol_s = format(vol, '.2f')  # locale-safe
    speed = read_speed()
    length_scale = 100.0 / speed
    length_scale_s = format(length_scale, '.3f')

    env = os.environ.copy()
    env['LC_ALL'] = 'C'
    env['LANG'] = 'C'

    piper_cmd = [PIPER, '--model', str(MODEL), '--output-raw', '--length-scale', length_scale_s]
    pw_cmd = [PW_CAT, '--playback', '--raw', '--rate', '22050', '--channels', '1', '--format', 's16', '--volume', vol_s, '-']

    piper_proc = None
    pw_proc = None
    try:
        piper_proc = subprocess.Popen(
            piper_cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            env=env,
        )
        pw_proc = subprocess.Popen(
            pw_cmd,
            stdin=piper_proc.stdout,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            env=env,
        )
        if piper_proc.stdout:
            piper_proc.stdout.close()
        with current_proc_lock:
            current_procs[:] = [piper_proc, pw_proc]

        try:
            piper_proc.stdin.write((text + '\n').encode('utf-8', errors='ignore'))
            piper_proc.stdin.close()
        except Exception:
            pass

        pw_rc = pw_proc.wait()
        piper_rc = piper_proc.wait()

        pw_err = b''
        piper_err = b''
        try:
            if pw_proc.stderr:
                pw_err = pw_proc.stderr.read() or b''
        except Exception:
            pass
        try:
            if piper_proc.stderr:
                piper_err = piper_proc.stderr.read() or b''
        except Exception:
            pass

        if pw_rc != 0 and not stop_event.is_set() and not is_muted():
            err = pw_err.decode('utf-8', errors='ignore').strip().splitlines()
            tail = err[-1] if err else f'pw-cat exit {pw_rc}'
            log(f'notify-tts: pw-cat error: {tail}')
        if piper_rc != 0 and not stop_event.is_set() and not is_muted():
            err = piper_err.decode('utf-8', errors='ignore').strip().splitlines()
            bad = [l for l in err if ('error' in l.lower() or 'fail' in l.lower() or 'exception' in l.lower())]
            if bad:
                log(f'notify-tts: piper error: {bad[-1]}')
        log(f'notify-tts: spoke vol={int(vol*100)}% speed={speed}% chars={len(text)} rc_piper={piper_rc} rc_pw={pw_rc}')
    except Exception as e:
        log(f'notify-tts: speak failed: {e}')
    finally:
        with current_proc_lock:
            current_procs[:] = []
        for p in (piper_proc, pw_proc):
            try:
                if p and p.poll() is None:
                    p.kill()
            except Exception:
                pass


def worker():
    while not stop_event.is_set():
        try:
            text = q.get(timeout=0.5)
        except queue.Empty:
            continue
        try:
            if text is None:
                return
            speak(text)
        except Exception as e:
            log(f'notify-tts: worker error: {e}')
        finally:
            q.task_done()


def stop_current_audio():
    with current_proc_lock:
        procs = list(current_procs)
    for p in procs:
        try:
            if p and p.poll() is None:
                p.terminate()
        except Exception:
            pass


def enqueue(summary, body, app_name=''):
    parts = []
    if summary:
        parts.append(str(summary).strip())
    if body and str(body).strip() and str(body).strip() != str(summary).strip():
        parts.append(str(body).strip())
    text = '. '.join(p for p in parts if p)
    text = ' '.join(text.split()).strip()
    if not text:
        return
    # bound queue; drop oldest
    while q.qsize() > 50:
        try:
            q.get_nowait()
            q.task_done()
        except Exception:
            break
    q.put(text)
    log(f'notify-tts: queued from={app_name!s} q={q.qsize()} chars={len(text)}')


def _parse_dbus_string_line(s):
    # Parse dbus-monitor string payload after opening quote. Returns (value, closed).
    out = []
    i = 0
    while i < len(s):
        ch = s[i]
        if ch == '\\' and i + 1 < len(s):
            nxt = s[i + 1]
            if nxt == '"':
                out.append('"'); i += 2; continue
            if nxt == '\\':
                out.append('\\'); i += 2; continue
            if nxt == 'n':
                out.append('\n'); i += 2; continue
            if nxt == 't':
                out.append('\t'); i += 2; continue
            out.append(nxt); i += 2; continue
        if ch == '"':
            return ''.join(out), True
        out.append(ch)
        i += 1
    return ''.join(out), False


def parse_dbus_monitor(proc):
    # Parse dbus-monitor output for Notify method calls. Enqueue as soon as summary/body known.
    collecting = False
    strings = []   # top-level Notify strings: app_name, app_icon, summary, body
    cur = None
    in_string = False
    array_depth = 0
    enqueued = False

    def reset_state(keep_collecting=False):
        nonlocal collecting, strings, cur, in_string, array_depth, enqueued
        collecting = keep_collecting
        strings = []
        cur = None
        in_string = False
        array_depth = 0
        enqueued = False

    for raw in iter(proc.stdout.readline, b''):
        if stop_event.is_set():
            break
        line = raw.decode('utf-8', errors='ignore').rstrip('\n')

        if 'member=Notify' in line and 'interface=org.freedesktop.Notifications' in line:
            reset_state(keep_collecting=True)
            continue

        if not collecting:
            continue

        if line.startswith('method call ') or line.startswith('signal ') or line.startswith('method return ') or line.startswith('error '):
            if (not enqueued) and strings:
                if in_string and cur is not None:
                    strings.append(cur)
                app_name = strings[0] if len(strings) > 0 else ''
                summary = strings[2] if len(strings) > 2 else ''
                body = strings[3] if len(strings) > 3 else ''
                enqueue(summary, body, app_name)
            is_notify = ('member=Notify' in line and 'interface=org.freedesktop.Notifications' in line)
            reset_state(keep_collecting=is_notify)
            continue

        s = line.lstrip()

        if in_string:
            val, closed = _parse_dbus_string_line(line)
            if closed:
                cur += val
                strings.append(cur)
                cur = None
                in_string = False
                if (not enqueued) and array_depth == 0 and len(strings) >= 4:
                    app_name = strings[0]
                    summary = strings[2]
                    body = strings[3]
                    enqueue(summary, body, app_name)
                    enqueued = True
            else:
                cur += val + '\n'
            continue

        if s.startswith('array ['):
            if (not enqueued) and array_depth == 0 and len(strings) >= 3:
                app_name = strings[0] if len(strings) > 0 else ''
                summary = strings[2] if len(strings) > 2 else ''
                body = strings[3] if len(strings) > 3 else ''
                enqueue(summary, body, app_name)
                enqueued = True
            array_depth += 1
            continue
        if s == ']' or s.startswith(']'):
            if array_depth > 0:
                array_depth -= 1
            continue

        if array_depth == 0 and s.startswith('string "'):
            payload = s[len('string "') :]
            val, closed = _parse_dbus_string_line(payload)
            if closed:
                strings.append(val)
                if (not enqueued) and len(strings) >= 4:
                    app_name = strings[0]
                    summary = strings[2]
                    body = strings[3]
                    enqueue(summary, body, app_name)
                    enqueued = True
            else:
                cur = val + '\n'
                in_string = True
            continue

    if collecting and (not enqueued) and strings:
        app_name = strings[0] if len(strings) > 0 else ''
        summary = strings[2] if len(strings) > 2 else ''
        body = strings[3] if len(strings) > 3 else ''
        enqueue(summary, body, app_name)


def handle_signal(signum, frame):
    stop_event.set()
    stop_current_audio()


def main():
    ensure_cache()
    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    t = threading.Thread(target=worker, daemon=True)
    t.start()

    cmd = ['stdbuf', '-oL', DBUS_MONITOR, '--session', "type='method_call',interface='org.freedesktop.Notifications',member='Notify'"]
    log(f'notify-tts: listening (piper={PIPER}, model={MODEL.name})')

    while not stop_event.is_set():
        proc = None
        try:
            proc = subprocess.Popen(
                cmd,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                env=os.environ.copy(),
            )
            parse_dbus_monitor(proc)
        except Exception as e:
            if not stop_event.is_set():
                log(f'notify-tts: monitor error: {e}')
        finally:
            if proc:
                try:
                    if proc.poll() is None:
                        proc.terminate()
                        proc.wait(timeout=2)
                except Exception:
                    try:
                        proc.kill()
                    except Exception:
                        pass
        if not stop_event.is_set():
            # avoid tight loop if dbus-monitor dies
            stop_event.wait(1)

    stop_current_audio()
    q.put(None)
    t.join(timeout=3)
    log('notify-tts: stopped')


if __name__ == '__main__':
    main()
