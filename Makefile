APP_NAME    = LyricBar
VERSION     = 0.1.4
BUILD       = 1
BUILD_DIR   = .build/release
APP_DIR     = build/$(APP_NAME).app
LSREGISTER  = /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Relocate SwiftPM caches into the repo and disable SwiftPM's manifest
# sandbox — required inside restricted build environments (e.g. agent
# sandboxes); harmless in a normal terminal.
SWIFTPM_FLAGS = --manifest-cache local --cache-path .swiftpm-cache --disable-sandbox

.PHONY: all build test icon app register install run zip clean

all: app

## Compile the app (release).
build:
	swift build -c release $(SWIFTPM_FLAGS)

## Run the SwiftPM unit tests.
test:
	swift test $(SWIFTPM_FLAGS)

## Build the .icns from the iconset (uses macOS's iconutil).
icon: build/AppIcon.icns

build/AppIcon.icns: design/AppIcon.iconset
	@mkdir -p build
	iconutil -c icns design/AppIcon.iconset -o build/AppIcon.icns

## Assemble a signed (ad-hoc) .app bundle.
app: build icon
	@rm -rf "$(APP_DIR)"
	@mkdir -p "$(APP_DIR)/Contents/MacOS" "$(APP_DIR)/Contents/Resources"
	@cp "$(BUILD_DIR)/$(APP_NAME)" "$(APP_DIR)/Contents/MacOS/$(APP_NAME)"
	@cp build/AppIcon.icns "$(APP_DIR)/Contents/Resources/AppIcon.icns"
	@sed -e "s/@VERSION@/$(VERSION)/g" -e "s/@BUILD@/$(BUILD)/g" scripts/Info.plist > "$(APP_DIR)/Contents/Info.plist"
	@printf 'APPL????' > "$(APP_DIR)/Contents/PkgInfo"
	@codesign --force --sign - "$(APP_DIR)"
	@echo "✅  Built $(APP_DIR)"

## Re-register the freshly re-signed bundle with LaunchServices — custom
## URL schemes (lyricbar://) go stale after every rebuild otherwise.
register:
	$(LSREGISTER) -u "$(APP_DIR)" 2>/dev/null || true
	$(LSREGISTER) -f "$(APP_DIR)"

## Build and launch straight from ./build.
run: app register
	open "$(APP_DIR)"

install: app register
	@if rm -rf "/Applications/$(APP_NAME).app" 2>/dev/null && cp -R "$(APP_DIR)" /Applications/ 2>/dev/null; then \
		echo "✅  Installed to /Applications/$(APP_NAME).app"; \
	else \
		mkdir -p ~/Applications && rm -rf ~/Applications/"$(APP_NAME).app" && cp -R "$(APP_DIR)" ~/Applications/; \
		echo "✅  Installed to ~/Applications/$(APP_NAME).app"; \
	fi

## Zip the app for a release.
zip: app
	cd build && ditto -c -k --keepParent "$(APP_NAME).app" "$(APP_NAME)-$(VERSION)-macOS.zip"
	@echo "✅  build/$(APP_NAME)-$(VERSION)-macOS.zip"

clean:
	rm -rf .build build .swiftpm-cache
