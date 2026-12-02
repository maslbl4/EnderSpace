# EnderSpace

> Internal storage manager for the Creality Ender-3 V3 KE: files, print time, filament weight, deletion.

![Platform](https://img.shields.io/badge/platform-Windows-blue)
![Wails](https://img.shields.io/badge/Wails-v3-purple)
![License](https://img.shields.io/badge/license-MIT-green)

[Русская версия](README.ru.md)

---

## About

A desktop app (Go + WebView via [Wails v3](https://v3.wails.io)) for managing the internal
storage of a Creality Ender-3 V3 KE printer:

- Internal storage: used / free / total (8 GB eMMC, shared with the firmware — values are
  estimates, with a separate estimated firmware/system line)
- G-code file list: name, size, print time, filament in grams (parsed from the G-code header,
  with fallbacks), high-quality previews
- Batch file deletion with a confirmation dialog and a partial-failure report
- Russian / English interface (toggle in the header, choice is remembered)

The app supports both operating systems of the Ender-3 V3 KE and picks the
right driver automatically on connect:

- **Creality OS** (stock firmware) — the printer's own HTTP :80 + WebSocket :9999
  protocol, documented in [`docs/api-contract.md`](docs/api-contract.md);
- **NebulaOS** (Klipper + Moonraker) — standard Moonraker REST + WebSocket JSON-RPC
  on port 7125.

No extra servers, a single self-contained Windows binary.

![Connection screen](docs/screenshots/connect.png)

---

## Why EnderSpace?

The printer's web UI doesn't show print time or filament usage per file, and deletion is one file at a time, with no safety net. EnderSpace is **a single self-contained binary (Go + WebView)** — no servers, no Docker.

| | EnderSpace | Printer web UI |
|---|---|---|
| Print time / grams per file | **Yes** (from the G-code header) | No |
| Batch deletion | **Yes**, with a "deleted k of n" report | One at a time |
| Last connection | Remembered in config | No |
| Dependencies | Go + WebView2 (bundled with Win 11) | — |

**Works with both printer operating systems**: Creality OS (stock firmware, HTTP :80 + WS :9999 — protocol documented in [`docs/api-contract.md`](docs/api-contract.md)) and NebulaOS (Klipper + Moonraker, port 7125). The driver is detected automatically on connect.

---

## Features

**Connection**
- Manual IP (remembered in `config.json`)
- Creality OS (stock firmware) and NebulaOS (Klipper + Moonraker) — the driver is picked automatically

**Storage**
- Used / free / total for the 8 GB eMMC ("≈" estimates — the memory is shared with the firmware)
- Used = sum of file sizes
- System (firmware + system files) on a separate estimated line
  (`systemBytes` in the config, default 512 MB; the printer never reports the real value)

**Files**
- Name, size, print time, filament in grams
- Time and grams come from the G-code header (OrcaSlicer patterns; fallback: filament length × density × nozzle diameter)
- Cache keyed by `(path, size)` — Refresh doesn't re-download G-codes

**Deletion**
- Batch, sequential, with a partial-success report
- Blocked while the printer is printing

**Language**
- Russian / English, toggled in the header (the choice is remembered)

![Files screen](docs/screenshots/files.png)

---

## Quick start

1. Build the app (below) or start dev mode: `wails3 dev`.
2. Enter the printer IP (e.g. `192.168.3.166`) → **Connect**.
3. The header shows the status (model, whether the printer is printing) and storage.
4. The table lists the files: name, size, print time, grams.
5. Select files → **Delete** (confirmation) → result report.

---

## Automatic OS detection

EnderSpace never asks which OS the printer runs — it figures it out on connect:

1. **Creality OS** is probed first: `GET /info` (port 80). The stock firmware answers with JSON including the model — the Creality driver is selected.
2. If that fails, **NebulaOS** is probed: `GET /server/info` (port 7125, Moonraker). On NebulaOS, port 80 serves the Mainsail web interface, where `/info` returns 404, so the first probe fails fast and the connection never "hangs".
3. The winning driver serves the whole session. If both probes fail — a connection error listing both reasons.
4. **The chosen driver is remembered in the config** (next to the IP). The next connection to the same printer probes it first — the other OS is only queried if the first one doesn't answer (e.g. after a reflash).

In other words: flash the printer to NebulaOS (or back to the stock firmware) — you connect the same way, by IP, with no settings at all.

---

## Building

**Prerequisites:** Go 1.26+, Node.js 18+, Wails v3 CLI, Windows 11 (native build, no WSL).

```powershell
# Wails v3 CLI (if not installed yet)
go install github.com/wailsapp/wails/v3/cmd/wails3@latest
```

```bash
# 1. Frontend dependencies (once)
cd frontend && npm install && cd ..

# 2. Dev mode: frontend hot reload (vite) + Go auto-rebuild
wails3 dev

# 3. Production build for the current platform
wails3 build        # → build/bin/ender-space.exe
```

**Plain `go build`** (in CI, scripts):

```bash
cd frontend && npm run build && cd ..   # the frontend is embedded from frontend/dist
go build .            # → ender-space.exe
```

> `go build ./...` doesn't work: the `build/ios` directory is a Wails template that doesn't compile on Windows. Build `.` (the root package) instead.

**Tests and quality** (natively, on Windows):

```bash
gofmt -l internal/ main.go     # must be empty
go vet ./internal/...
go test ./internal/... -count=1
```

**After changing the public methods of `App`** (`internal/app`), regenerate the TS bindings:

```bash
wails3 generate bindings       # → frontend/bindings/ (DO NOT EDIT)
```

The generator strips `context.Context` from signatures on its own — the frontend sees clean methods: `Connect(ip)`, `ListFiles()`, `DeleteFiles(paths)`.

---

## Debugging

**Dev mode** — the main workflow:

```bash
wails3 dev
```

- Frontend: vite dev server, hot reload.
- Go: rebuild and restart on `.go` changes (the `frontend/` directory is ignored — the frontend runs through vite).

**Go breakpoints** — any IDE with Delve support (IntelliJ IDEA + Go plugin, VS Code + Go extension):

- Run the root package `.` in debug mode (requires a built `frontend/dist` — `go build .` / `wails3 build` embed it).
- Or from the terminal: `dlv debug .` (`go install github.com/go-delve/delve/cmd/dlv@latest`).

**Printer protocol diagnostics** — without launching the app:

```bash
go run ./tools/probe 192.168.3.166 [file-name.gcode]
```

Walks through every Creality OS contract point: `/info`, the WS file list, G-code download, previews. Full details in [`docs/api-contract.md`](docs/api-contract.md).

**Network requirements**

| Channel | Where | For what |
|---|---|---|
| HTTP :80 | printer (Creality OS) | `/info`, G-code and preview download |
| WebSocket :9999 | printer (Creality OS) | file list, status, deletion |
| HTTP :7125 | printer (NebulaOS) | `/server/info`, files, previews, OS version |
| WebSocket :7125 | printer (NebulaOS) | status (`print_stats`), deletion (JSON-RPC) |

---

## Configuration

| Platform | Location |
|---|---|
| Windows | `%APPDATA%\EnderSpace\config.json` |

| Field | Description |
|---|---|
| `lastIP` | IP of the last printer (pre-filled on startup) |
| `lastDriver` | Driver the last printer connected with (`creality`/`nebulaos`) — probed first on reconnect to the same IP |
| `totalBytes` | Total eMMC capacity; unset → 8 GiB |
| `systemBytes` | Estimated firmware + system files; unset → 512 MiB |

---

## Project structure

```
main.go                  Wails entry point: registers *app.App
internal/app/            service layer (Connect/Storage/ListFiles/DeleteFiles)
internal/printer/        Printer interface + OS drivers: Creality (HTTP+WS :9999), NebulaOS (Moonraker :7125)
internal/gcode/          G-code header parser (print time, grams)
internal/config/         config.json
frontend/                React 18 + TypeScript + Vite
  bindings/              generated TS bindings (wails3 generate bindings)
tools/probe/             diagnostic CLI for the printer contract
docs/api-contract.md     protocol contract (live printer research)
```

Tests live next to the code (`*_test.go`); network parts are covered by mock clients and httptest — no live printer required.

---

## Tech Stack

| Layer | Technology |
|---|---|
| Native window + RPC bridge | [Wails v3](https://v3.wails.io) |
| Backend | Go 1.26 |
| WS client | [gorilla/websocket](https://github.com/gorilla/websocket) |
| UI | React 18 + TypeScript + Vite |
| Localization | `frontend/src/i18n/` (ru + en), `t(key)`, RU/EN toggle in the header |

---

## Contributing

Pull requests are welcome. The rules that are easy to get wrong:

1. **After changing `App` methods** — run `wails3 generate bindings` (never edit `frontend/bindings/` by hand).
2. **All UI strings** go through `i18n/` (`t(key)`; new keys in both `ru.ts` and `en.ts`), no hardcoding.
3. **Backend without Wails**: service logic lives in `internal/` and is tested without the app; `main.go` stays thin.
4. Before committing: `gofmt`, `go vet ./internal/...`, `go test ./internal/... -count=1`.
