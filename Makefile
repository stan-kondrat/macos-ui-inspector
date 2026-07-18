CC = clang
CFLAGS = -std=c2x -fobjc-arc -Wall -Wextra -Wno-deprecated-declarations -Wno-unused-parameter
FRAMEWORKS = -framework Foundation -framework ApplicationServices -framework CoreGraphics -framework Cocoa -framework QuartzCore

TARGET = macOS-UI-Inspector
BUILD_DIR = build
APP_BUNDLE = $(BUILD_DIR)/$(TARGET).app
BINARY = $(APP_BUNDLE)/Contents/MacOS/$(TARGET)

SRC_DIR = src
SOURCES = $(SRC_DIR)/AXUtils.m $(SRC_DIR)/AXAppInfo.m $(SRC_DIR)/AXElement.m $(SRC_DIR)/GlassComponents.m $(SRC_DIR)/ScreenshotPreview.m $(SRC_DIR)/ScreenshotPanel.m $(SRC_DIR)/InspectorPanel.m $(SRC_DIR)/AppListPanel.m $(SRC_DIR)/TreePanel.m $(SRC_DIR)/TopBar.m $(SRC_DIR)/LogPanel.m $(SRC_DIR)/main.m
HEADERS = $(SRC_DIR)/AXUtils.h $(SRC_DIR)/AXAppInfo.h $(SRC_DIR)/AXElement.h

# ──────────────────────────────────────────────
# Default: GUI mode (app bundle)
# ──────────────────────────────────────────────

all: gui

gui: build run

build: $(BINARY)

ICONSET = $(BUILD_DIR)/AppIcon.iconset
ICNS = $(BUILD_DIR)/AppIcon.icns

$(ICNS): icon.svg
	@mkdir -p "$(ICONSET)"
	@echo "  →  Generating app icon from icon.svg…"
	@for size in 16 32 64 128 256 512; do \
		sips -z $$size $$size icon.svg --out "$(ICONSET)/icon_$${size}x$${size}.png" 2>/dev/null || \
		rsvg-convert -w $$size -h $$size icon.svg -o "$(ICONSET)/icon_$${size}x$${size}.png" 2>/dev/null || \
		qlmanage -t -s $$size icon.svg -o /tmp/ 2>/dev/null && cp /tmp/icon.svg.png "$(ICONSET)/icon_$${size}x$${size}.png" 2>/dev/null; \
		cp "$(ICONSET)/icon_$${size}x$${size}.png" "$(ICONSET)/icon_$${size}x$${size}@2x.png" 2>/dev/null; \
	done || true
	@iconutil -c icns "$(ICONSET)" -o "$(ICNS)" 2>/dev/null || echo "  ⚠ iconutil failed — skipping icon"
	@rm -rf "$(ICONSET)" 2>/dev/null; true

$(BINARY): $(SOURCES) $(HEADERS) Info.plist $(ICNS)
	@mkdir -p "$(APP_BUNDLE)/Contents/MacOS"
	@mkdir -p "$(APP_BUNDLE)/Contents/Resources"
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o "$(BINARY)" $(SOURCES)
	@cp Info.plist "$(APP_BUNDLE)/Contents/Info.plist"
	@if [ -f "$(ICNS)" ]; then cp "$(ICNS)" "$(APP_BUNDLE)/Contents/Resources/AppIcon.icns"; echo "  ✓  Icon installed"; fi
	@codesign --force --deep --sign - "$(APP_BUNDLE)" 2>/dev/null; true
	@echo "  ✓  Built & signed $(APP_BUNDLE)"

# ──────────────────────────────────────────────
# CLI mode (single binary, no bundle) — for future
# ──────────────────────────────────────────────

cli: $(SRC_DIR)/AXUtils.m $(SRC_DIR)/AXAppInfo.m $(SRC_DIR)/AXElement.m $(SRC_DIR)/AXInspectorCLI.m
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o $(BUILD_DIR)/$(TARGET)-cli \
		$(SRC_DIR)/AXUtils.m $(SRC_DIR)/AXAppInfo.m $(SRC_DIR)/AXElement.m $(SRC_DIR)/AXInspectorCLI.m
	@echo "  ✓  Built $(BUILD_DIR)/$(TARGET)-cli"
	./$(BUILD_DIR)/$(TARGET)-cli

# ──────────────────────────────────────────────
# Clean
# ──────────────────────────────────────────────

clean:
	rm -rf $(BUILD_DIR)
	@echo "  ✓  Cleaned"

# ──────────────────────────────────────────────
# Run (GUI)
# ──────────────────────────────────────────────

run: $(BINARY)
	@pkill -x "$(TARGET)" 2>/dev/null || true
	@sleep 0.3
	open "$(APP_BUNDLE)"

.PHONY: all gui cli build clean run
