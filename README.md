# macOS UI Inspector

A native macOS application for inspecting the accessibility (AX) tree of running applications.
Built with Objective-C and AppKit.

## Features

### GUI Mode
- **Application list** — browse all running applications, view their accessibility hierarchy
- **Tree viewer** — navigate the full accessibility tree of any app (role, title, value, children)
- **Inspector panel** — inspect detailed attributes of any UI element (position, size, enabled state, actions, etc.)
- **Screen picker** — click any element on screen to jump directly to it in the tree
- **Search** — find elements by role, title, or value across the entire tree
- **Screenshot preview** — live capture with highlighted element rectangle
- **Action execution** — perform AX actions (press, confirm, show menu, etc.) on selected elements
- **Always-on-top** — pin the window over other apps
- **Pause / resume** — freeze UI scanning when inspecting a live app
- **Glass design** — frosted-glass visual style with dark vibrancy

### CLI Mode

All GUI features are available from the command line. All commands support `--json` for machine-readable output.

Exit codes: `0`=ok, `1`=error, `2`=app not found, `3`=window not found, `4`=AX unavailable, `5`=screenshot failed, `6`=permission denied.

#### Using `open --args` (correct app identity in permissions)

Launches via LaunchServices so permission prompts show **"macOS-UI-Inspector"**. Output goes to a file.

```bash
open build/macOS-UI-Inspector.app --args list-apps --json --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args list-windows --app Safari --json --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args list-elements --window window-0 --app Safari --json --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args list-element-tree --window window-0 --app Safari --json --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args find-apps --text Safari --json --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args find-windows --app Safari --text "Downloads" --json --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args find-elements --window window-0 --app Safari --text "Save" --json --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args get-app --app Safari --screenshot --output-screenshot ~/Desktop/screenshot.png --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args get-window --window window-0 --app Safari --screenshot --tree --output-screenshot ~/Desktop/screenshot.png --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args get-element --window window-0 --app Safari --id element-23 --screenshot --output-screenshot ~/Desktop/element.png --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args perform-action --window window-0 --app Safari --id element-5 --action AXPress --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args bring-to-top --window window-0 --app Safari --output-file /tmp/out.json && cat /tmp/out.json
open build/macOS-UI-Inspector.app --args version --output-file /tmp/out.json && cat /tmp/out.json
```

#### Direct binary (simpler, output goes to terminal)

Run the binary directly. macOS will prompt you to grant **Accessibility** and
**Screen Recording** permissions to **Terminal** once — after that it works for
all future invocations (same behavior as Apple's `screencapture`).

```bash
build/macOS-UI-Inspector.app/Contents/MacOS/macOS-UI-Inspector list-apps
build/macOS-UI-Inspector.app/Contents/MacOS/macOS-UI-Inspector list-apps --json
build/macOS-UI-Inspector.app/Contents/MacOS/macOS-UI-Inspector version
```

### MCP Server Mode

Start an HTTP-based [Model Context Protocol (MCP)](https://modelcontextprotocol.io) server that
exposes all CLI commands as MCP tools via JSON-RPC 2.0. Compatible with any MCP client
(Claude Desktop, Cursor, VS Code extensions, custom scripts, etc.).

#### Starting the server

```bash
# Default: binds to 127.0.0.1:9020
open build/macOS-UI-Inspector.app --args --mcp

# Or run the binary directly
build/macOS-UI-Inspector.app/Contents/MacOS/macOS-UI-Inspector --mcp

# Custom host and port
build/macOS-UI-Inspector.app/Contents/MacOS/macOS-UI-Inspector --mcp --host 127.0.0.1 --port 9090
```

#### How it works

The MCP server listens for JSON-RPC 2.0 requests over HTTP `POST /mcp`.
Clients send structured requests to inspect macOS UI elements without
running the GUI or parsing CLI output.

```
POST /mcp          → JSON-RPC 2.0 (initialize, tools/list, tools/call)
GET /health        → Liveness check (returns 200 OK)
GET /screenshot/<key> → Single-use screenshot PNG (in-memory, deleted after first fetch)
```

#### GUI Mode MCP Server

The GUI app includes an **MCP Config Panel** — click the **MCP** button in the top toolbar to open it. Configure host, port, bearer token (auto-generated), and toggle the server on/off. Settings persist in NSUserDefaults and the server auto-starts if enabled.

#### Bearer Token Authentication

The MCP server uses bearer token authentication. The token is auto-generated and displayed in the MCP Config Panel (click **Regenerate** to create a new one). All `POST /mcp` requests must include an `Authorization: Bearer <token>` header.

#### Quick test with curl

```bash
# Get your bearer token from the MCP Config Panel first
TOKEN="your-token-here"

# 1. Health check
curl http://127.0.0.1:9020/health

# 2. List all available tools
curl -s -X POST http://127.0.0.1:9020/mcp \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}' | jq

# 3. Initialise the session
curl -s -X POST http://127.0.0.1:9020/mcp \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d '{"jsonrpc":"2.0","id":2,"method":"initialize","params":{}}' | jq

# 4. List running apps
curl -s -X POST http://127.0.0.1:9020/mcp \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_apps","arguments":{}}}' | jq

# 5. Get window with screenshot (in-memory, returns URL like /screenshot/<uuid>)
curl -s -X POST http://127.0.0.1:9020/mcp \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"get_window","arguments":{"app":"Safari","window":"window-0","include_screenshot":true}}}' | jq

# 6. Fetch the screenshot via its URL (single-use, consumed after first GET)
# Extract the "url" field from the previous response and:
# curl -O http://127.0.0.1:9020/screenshot/<uuid>

# 7. Get version
curl -s -X POST http://127.0.0.1:9020/mcp \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"get_version","arguments":{}}}' | jq
```

#### Naming Convention

| Prefix | Purpose | Screenshot allowed |
|--------|---------|--------------------|
| `list_*` | Lightweight enumeration | ❌ |
| `find_*` | Substring search/filter | ✅ (window‑scoped) |
| `get_*` | Deep detail for one resource | ✅ |

**Parameter conventions:**
- `app` (string) and `pid` (number) are **interchangeable** — provide either one
- `bring_to_top` **defaults to `true` when `include_screenshot` is `true`** — the window is automatically brought to front before capture. Set `bring_to_top: false` explicitly if the window is already visible.
- Screenshots are returned as **base64-encoded PNG** embedded in the response (`mimeType: "image/png"` + `data: "<base64>"`). No file I/O, no HTTP serving.
- The `app` parameter accepts both strings (name/bundle ID) **and numbers** (treated as PID) — type-safe.

#### Available MCP Tools

| # | Tool | Description | Required params | Optional params |
|---|---|---|---|---|
| 1 | `list_apps` | List running applications | *(none)* | — |
| 2 | `list_windows` | List windows of an app | `app`/`pid` | — |
| 3 | `list_elements` | Flat UI element list for a window | `app`/`pid`, `window` | — |
| 4 | `list_element_tree` | Element tree with parent references | `app`/`pid`, `window` | — |
| 5 | `find_apps` | Search apps by name/bundle ID | `text` | — |
| 6 | `find_windows` | Search windows by title | `app`/`pid`, `text` | `include_screenshot`, `bring_to_top` |
| 7 | `find_elements` | Search elements by text | `app`/`pid`, `window`, `text` | `include_screenshot`, `bring_to_top` |
| 8 | `get_app` | Deep detail for one app | `app`/`pid` | `include_screenshot`, `bring_to_top` |
| 9 | `get_window` | Deep detail for one window | `app`/`pid`, `window` | `include_screenshot`, `include_elements`, `include_element_tree`, `bring_to_top` |
| 10 | `get_element` | Deep detail for one element (with optional cropped screenshot) | `app`/`pid`, `window`, `id` | `include_screenshot`, `bring_to_top` |
| 11 | `perform_action` | Execute an AX action on an element | `app`/`pid`, `window`, `id`, `action` | — |
| 12 | `bring_to_top` | Focus a window | `app`/`pid`, `window` | — |
| 13 | `get_version` | Server metadata | *(none)* | — |
| 14 | `send_keys` | Type text into the active app | `text` | `pid` |
| 15 | `press_key` | Send key code + modifiers | `keyCode` | `modifiers`, `pid` |
| 16 | `mouse_move` | Move cursor to screen coordinates | `x`, `y` | — |
| 17 | `mouse_click` | Click at position | — | `x`, `y`, `button`, `clickCount` |
| 18 | `mouse_drag` | Drag between two points | `fromX`, `fromY`, `toX`, `toY` | `button` |
| 19 | `scroll` | Scroll wheel at position | `deltaX`, `deltaY` | `x`, `y` |
| 20 | `get_mouse_position` | Current cursor position | *(none)* | — |
| 21 | `pick_element` | Find UI element at screen coordinates | `x`, `y` | `include_screenshot` |

Each tool response contains `content` with `type: "text"` and a `text` field
holding the serialised JSON result, conforming to the MCP specification.

#### Using with MCP clients

The server is a standard MCP server over HTTP with bearer auth. Configure any MCP-compatible
client with:

```json
{
  "mcpServers": {
    "macos-ui-inspector": {
      "url": "http://127.0.0.1:9020/mcp",
      "auth": "bearer",
      "bearerToken": "<token-from-MCP-config-panel>"
    }
  }
}
```

## Requirements

- macOS 13.0+ (Ventura)
- **Accessibility** permission (System Settings → Privacy & Security → Accessibility)
- **Screen Recording** permission (System Settings → Privacy & Security → Screen Recording) — required for screenshot capture and the picker tool

## Build & Run

```bash
# Build and launch the GUI (default)
make

# Or step by step:
make build   # compile only
make run     # launch the GUI app

# Run CLI command
build/macOS-UI-Inspector.app/Contents/MacOS/macOS-UI-Inspector apps --json

# Run MCP server
build/macOS-UI-Inspector.app/Contents/MacOS/macOS-UI-Inspector --mcp --port 9020
```

The unified binary lives at `macOS-UI-Inspector.app/Contents/MacOS/macOS-UI-Inspector`.
Use it from the command line by passing arguments, or double-click the `.app` for the GUI.

## Clean

```bash
make clean
```

## Project Structure

```
src/
├── main.m              # Unified entry point (dispatches to GUI, CLI, or MCP)
├── core/               # Shared between GUI, CLI, and MCP
│   ├── AXUtils.h/m
│   ├── AXAppInfo.h/m
│   ├── AXElement.h/m
│   └── CLICommands.h/m # Shared command logic (used by CLI + MCP)
├── core/               # Shared between GUI, CLI, and MCP
│   ├── AXUtils.h/m
│   ├── AXAppInfo.h/m
│   ├── AXElement.h/m
│   ├── CLICommands.h/m
│   └── ScreenshotCache.h/m  # In-memory screenshot storage
├── gui/                # GUI-only code (AppKit)
│   ├── AppDelegate.h/m
│   ├── GlassComponents.h/m
│   ├── ScreenshotPreview.h/m
│   ├── ScreenshotPanel.h/m
│   ├── InspectorPanel.h/m
│   ├── AppListPanel.h/m
│   ├── TreePanel.h/m
│   ├── TopBar.h/m
│   ├── LogPanel.h/m
│   └── MCPConfigPanel.h/m  # MCP server config popup (host, port, bearer token)
├── cli/                # CLI-only code (Cocoa + CoreGraphics)
│   ├── main.m
│   ├── CLIOutput.h/m
│   └── CLIScreenshot.h/m
└── mcp/                # MCP server (HTTP + JSON-RPC 2.0)
    ├── MCPMain.h/m
    ├── MCPHTTPServer.h/m
    ├── MCPServer.h/m
    └── MCPToolHandler.h/m
```

## GUI Usage

1. Launch the app — it will ask for Accessibility and Screen Recording permissions on first run.
2. Select an application from the left panel.
3. Browse its accessibility tree in the center panel.
4. Click any element to inspect its attributes on the right panel.
5. Use the **🎯** button to pick an element from the screen directly.
6. Use the search bar to find elements by role, title, or value.
7. The **▶** button toggles pause/resume; the **📌** button toggles always-on-top.
