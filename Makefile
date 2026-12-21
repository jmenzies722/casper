APP = dist/Casper.app
# Any stable identity works. A stable one keeps macOS permissions across rebuilds.
SIGN_ID ?= $(shell security find-identity -v -p codesigning | awk '/Apple Development/ {print $$2; exit}')

.PHONY: build test run stop clean

build: Resources/AppIcon.icns
	swift build -c release --product Casper
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS $(APP)/Contents/Resources
	cp Resources/Info.plist $(APP)/Contents/Info.plist
	cp Resources/AppIcon.icns $(APP)/Contents/Resources/AppIcon.icns
	cp -R Resources/Sounds $(APP)/Contents/Resources/Sounds
	cp .build/release/Casper $(APP)/Contents/MacOS/Casper
	codesign --force --sign "$(if $(SIGN_ID),$(SIGN_ID),-)" --identifier com.shualabs.casper $(APP)
	codesign --verify --strict $(APP)

Resources/AppIcon.icns: scripts/make_icon.swift
	swift scripts/make_icon.swift .build/AppIcon.iconset
	iconutil -c icns .build/AppIcon.iconset -o $@

test:
	swift test --disable-xctest

run: build stop
	open $(APP)

stop:
	-pkill -x Casper

clean:
	rm -rf dist .build
