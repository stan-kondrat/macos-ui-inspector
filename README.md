# macOS UI Inspector

A native macOS application for inspecting the accessibility (AX) tree of running applications. Built with Objective-C and AppKit.

## Features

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

## Requirements

- macOS 13.0+ (Ventura)
- **Accessibility** permission (System Settings → Privacy & Security → Accessibility)
- **Screen Recording** permission (System Settings → Privacy & Security → Screen Recording) — required for screenshot capture and the picker tool

## Build & Run

```bash
# Build and launch the GUI app
make

# Or step by step:
make build   # compile only
make run     # launch the app
```

The binary is built as a `.app` bundle in `build/macOS-UI-Inspector.app`.

## Clean

```bash
make clean
```

## Usage

1. Launch the app — it will ask for Accessibility and Screen Recording permissions on first run.
2. Select an application from the left panel.
3. Browse its accessibility tree in the center panel.
4. Click any element to inspect its attributes on the right panel.
5. Use the **🎯** button to pick an element from the screen directly.
6. Use the search bar to find elements by role, title, or value.
7. The **▶** button toggles pause/resume; the **📌** button toggles always-on-top.
