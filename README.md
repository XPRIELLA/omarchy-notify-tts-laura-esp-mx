# omarchy-notify-tts

Omarchy bar widget for voice notifications (Piper TTS).

![Notify TTS popup](docs/screenshot.png)

- Toggle mute/unmute (Mode: On/Off)
- Volume slider (0–100%)
- Reading speed slider (50–200%)
- Right-click on bar icon: quick mute/unmute

## Requirements

- Omarchy / Quickshell shell
- `piper-tts` (or `piper`) in `PATH`
- A Piper voice model (`es_MX-laura-high.onnx` + `es_MX-laura-high.json`)
- PipeWire (`pw-cat`) and D-Bus session bus
- `notify-send` (`libnotify`)

Default model path used by the daemon:

- `~/.local/share/piper/voices/es_MX-laura-high.onnx` — [Download `.onnx`](https://huggingface.co/HirCoir/Piper-TTS-Laura/resolve/e0c134a42e8c945cf7bfa2044cf97f8ae2ca92ae/es_MX-laura-high.onnx)
- `~/.local/share/piper/voices/es_MX-laura-high.json` — [Download `.json`](https://huggingface.co/HirCoir/Piper-TTS-Laura/resolve/e0c134a42e8c945cf7bfa2044cf97f8ae2ca92ae/es_MX-laura-high.json)

## Install

1. Install the plugin:

```bash
omarchy plugin add [https://github.com/XPRIELLA/omarchy-notify-tts-laura-esp-mx.git](https://github.com/XPRIELLA/omarchy-notify-tts-laura-esp-mx.git) --enable
```

2. Download the Laura (`es_MX`) voice model:

```bash
mkdir -p ~/.local/share/piper/voices
curl -L -o ~/.local/share/piper/voices/es_MX-laura-high.onnx \
  "[https://huggingface.co/HirCoir/Piper-TTS-Laura/resolve/e0c134a42e8c945cf7bfa2044cf97f8ae2ca92ae/es_MX-laura-high.onnx](https://huggingface.co/HirCoir/Piper-TTS-Laura/resolve/e0c134a42e8c945cf7bfa2044cf97f8ae2ca92ae/es_MX-laura-high.onnx)"
curl -L -o ~/.local/share/piper/voices/es_MX-laura-high.json \
  "[https://huggingface.co/HirCoir/Piper-TTS-Laura/resolve/e0c134a42e8c945cf7bfa2044cf97f8ae2ca92ae/es_MX-laura-high.json](https://huggingface.co/HirCoir/Piper-TTS-Laura/resolve/e0c134a42e8c945cf7bfa2044cf97f8ae2ca92ae/es_MX-laura-high.json)"
```

3. Install backend scripts and service:

```bash
mkdir -p ~/.local/bin ~/.config/omarchy/bar/scripts ~/.config/systemd/user
cp scripts/notify-tts.sh ~/.local/bin/notify-tts.sh
cp scripts/notify-tts-toggle ~/.local/bin/notify-tts-toggle
cp scripts/notify-tts-status ~/.config/omarchy/bar/scripts/notify-tts-status
cp scripts/notify-tts.service ~/.config/systemd/user/notify-tts.service
chmod +x ~/.local/bin/notify-tts.sh ~/.local/bin/notify-tts-toggle ~/.config/omarchy/bar/scripts/notify-tts-status
```

4. Enable and start the daemon:

```bash
systemctl --user daemon-reload
systemctl --user enable --now notify-tts.service
```

5. Reload Omarchy shell if needed:

```bash
omarchy-restart-shell
```

## Update

```bash
omarchy plugin update xpriella.notify-tts
```

Then re-copy backend scripts if they changed:

```bash
cp scripts/notify-tts.sh ~/.local/bin/notify-tts.sh
cp scripts/notify-tts-toggle ~/.local/bin/notify-tts-toggle
cp scripts/notify-tts-status ~/.config/omarchy/bar/scripts/notify-tts-status
cp scripts/notify-tts.service ~/.config/systemd/user/notify-tts.service
chmod +x ~/.local/bin/notify-tts.sh ~/.local/bin/notify-tts-toggle ~/.config/omarchy/bar/scripts/notify-tts-status
systemctl --user daemon-reload
systemctl --user restart notify-tts.service
```

## Uninstall

```bash
omarchy plugin remove xpriella.notify-tts
```

Optional: remove backend scripts and service:

```bash
systemctl --user disable --now notify-tts.service
rm -f ~/.local/bin/notify-tts.sh ~/.local/bin/notify-tts-toggle
rm -f ~/.config/omarchy/bar/scripts/notify-tts-status
rm -f ~/.config/systemd/user/notify-tts.service
systemctl --user daemon-reload
```

## Files

- `BarWidget.qml` — Omarchy bar widget (popup with mode/volume/speed)
- `scripts/notify-tts.sh` — D-Bus notification listener + Piper + `pw-cat` playback
- `scripts/notify-tts-toggle` — Mute/volume/speed control CLI
- `scripts/notify-tts-status` — JSON status output for bar/script use
- `scripts/notify-tts.service` — User systemd service

## CLI

```bash
notify-tts-toggle          # toggle mute/unmute
notify-tts-toggle up       # volume +10
notify-tts-toggle down     # volume -10
notify-tts-toggle 80       # set volume
notify-tts-toggle speed:140
notify-tts-toggle speed-up
notify-tts-toggle speed-down
```

## Notes

- Volume is stored in `~/.cache/notify-tts.volume` (0–100).
- Speed is stored in `~/.cache/notify-tts.speed` (50–200, 100 = normal).
- Mute flag is `~/.cache/notify-tts.muted`.

## License

MIT
