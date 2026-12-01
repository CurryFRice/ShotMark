# Privacy

ShotMark is designed around local processing.

## What stays local

- Screen captures are held in memory for the current screenshot session.
- Annotation rendering, OCR (Apple Vision or PP-OCRv6), scrolling capture,
  OCR translation, and image export run on the Mac.
- ShotMark does not include analytics, telemetry, crash-report upload, or
  advertising SDKs.
- ShotMark does not upload screenshots, OCR results, or translations.

## Network access

Network access happens only in these cases:

1. The user explicitly downloads the optional Hy-MT3 model from ModelScope.
2. macOS may download a system translation language pack when the user uses
   Apple Translation.
3. The user runs the developer setup script, which uses Homebrew and ModelScope
   to fetch build-time dependencies.

The optional local translation server started by ShotMark binds only to
`127.0.0.1` with a random port and random API key. It is stopped when the
translation model is unloaded or the app terminates.

## Permissions

- **Screen Recording** is required to capture the screen.
- **Accessibility** is optional and is used only for scrolling capture's
  automatic scrolling.
- No permissions are requested for OCR or translation beyond those above.

## Local data

- Optional Hy-MT3 model:
  `~/Library/Application Support/ShotMark/Models/`
- llama-server logs:
  `~/Library/Application Support/ShotMark/Logs/`
- User preferences (shortcut, toggles, selected engines):
  macOS UserDefaults for `com.shotmark.app`
- Pinned screenshots and annotated images are kept in memory unless you save
  or copy them.

You can remove the local model from Settings or by deleting the model file.
