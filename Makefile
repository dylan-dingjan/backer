# Backer build helpers.
# Build products go outside the source tree, because iCloud-synced folders add
# Finder metadata that codesign refuses.
BUILD_DIR ?= $(HOME)/Library/Developer/Backer
APP = $(BUILD_DIR)/Build/Products/Release/Backer.app
VERSION = $(shell grep MARKETING_VERSION project.yml | head -1 | awk '{print $$2}')

.PHONY: project build run test zip clean

project:
	xcodegen generate --quiet

build: project
	xcodebuild -project Backer.xcodeproj -scheme Backer -configuration Release \
		-derivedDataPath "$(BUILD_DIR)" -quiet build
	@echo "Built $(APP)"

run: build
	-pkill -x Backer
	open "$(APP)"

test:
	cd Packages/BackerCore && swift test --scratch-path "$(BUILD_DIR)/core"

zip: build
	mkdir -p dist
	ditto -c -k --keepParent "$(APP)" "dist/Backer-$(VERSION).zip"
	@shasum -a 256 "dist/Backer-$(VERSION).zip"

clean:
	rm -rf "$(BUILD_DIR)" dist
