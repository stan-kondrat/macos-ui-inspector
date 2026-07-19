CC = clang
CFLAGS = -std=c2x -fobjc-arc -Wall -Wextra -Wno-deprecated-declarations -Wno-unused-parameter
FRAMEWORKS = -framework Foundation -framework ApplicationServices -framework CoreGraphics -framework Cocoa -framework QuartzCore -framework ImageIO -framework Security

TARGET = macOS-UI-Inspector
BUILD_DIR = build
APP_BUNDLE = $(BUILD_DIR)/$(TARGET).app
BINARY = $(APP_BUNDLE)/Contents/MacOS/$(TARGET)

SRC_DIR = src
CORE_SOURCES = \
	$(SRC_DIR)/core/AXUtils.m \
	$(SRC_DIR)/core/AXAppInfo.m \
	$(SRC_DIR)/core/AXElement.m \
	$(SRC_DIR)/core/CLICommands.m

GUI_SOURCES = \
	$(SRC_DIR)/gui/AppDelegate.m \
	$(SRC_DIR)/gui/GlassComponents.m \
	$(SRC_DIR)/gui/ScreenshotPreview.m \
	$(SRC_DIR)/gui/ScreenshotPanel.m \
	$(SRC_DIR)/gui/InspectorPanel.m \
	$(SRC_DIR)/gui/AppListPanel.m \
	$(SRC_DIR)/gui/TreePanel.m \
	$(SRC_DIR)/gui/TopBar.m \
	$(SRC_DIR)/gui/LogPanel.m \
	$(SRC_DIR)/gui/MCPConfigPanel.m

CLI_SOURCES = \
	$(SRC_DIR)/cli/main.m \
	$(SRC_DIR)/cli/CLIOutput.m \
	$(SRC_DIR)/cli/CLIScreenshot.m

MCP_SOURCES = \
	$(SRC_DIR)/mcp/MCPHTTPServer.m \
	$(SRC_DIR)/mcp/MCPServer.m \
	$(SRC_DIR)/mcp/MCPToolHandler.m \
	$(SRC_DIR)/mcp/MCPMain.m

HEADERS = \
	$(SRC_DIR)/core/AXUtils.h \
	$(SRC_DIR)/core/AXAppInfo.h \
	$(SRC_DIR)/core/AXElement.h \
	$(SRC_DIR)/core/CLICommands.h \
	$(SRC_DIR)/mcp/MCPHTTPServer.h \
	$(SRC_DIR)/mcp/MCPServer.h \
	$(SRC_DIR)/mcp/MCPToolHandler.h \
	$(SRC_DIR)/mcp/MCPMain.h

# ──────────────────────────────────────────────
# Default: build unified binary + CLI wrapper in the bundle
#   GUI mode:   double-click in Finder, or `make run`
#   CLI mode:   open build/macOS-UI-Inspector.app --args apps --json --output-file /tmp/out.json
# ──────────────────────────────────────────────

all: build run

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

ALL_SOURCES = $(CORE_SOURCES) $(GUI_SOURCES) $(CLI_SOURCES) $(MCP_SOURCES) $(SRC_DIR)/main.m

$(BINARY): $(ALL_SOURCES) $(HEADERS) Info.plist $(ICNS)
	@mkdir -p "$(APP_BUNDLE)/Contents/MacOS"
	@mkdir -p "$(APP_BUNDLE)/Contents/Resources"
	$(CC) $(CFLAGS) $(FRAMEWORKS) -o "$(BINARY)" $(ALL_SOURCES)
	@cp Info.plist "$(APP_BUNDLE)/Contents/Info.plist"

	@if [ -f "$(ICNS)" ]; then cp "$(ICNS)" "$(APP_BUNDLE)/Contents/Resources/AppIcon.icns"; echo "  ✓  Icon installed"; fi
	@codesign --force --deep --sign - "$(APP_BUNDLE)" 2>/dev/null; true
	@echo "  ✓  Built $(APP_BUNDLE)"

# ──────────────────────────────────────────────
# Clean
# ──────────────────────────────────────────────

clean:
	rm -rf $(BUILD_DIR)
	@echo "  ✓  Cleaned"

# ──────────────────────────────────────────────
# Run (unified app bundle — launches GUI)
# ──────────────────────────────────────────────

run: $(BINARY)
	@pkill -x "$(TARGET)" 2>/dev/null || true
	@sleep 0.3
	open "$(APP_BUNDLE)"

.PHONY: all build run clean
