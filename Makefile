.PHONY: build test app icon screenshots
build:
	swift build --product Marksman
test:
	swift run SyncCoreChecks
app:
	bash scripts/build-app.sh
icon:
	swift scripts/make-icon.swift "$(CURDIR)"
screenshots: app
	"dist.noindex/Marksman.app/Contents/MacOS/Marksman" --render-screenshots "$(CURDIR)/docs/images"
	ICON_PREVIEW="$(CURDIR)/docs/images/icon.png" swift scripts/make-icon.swift "$(CURDIR)"
	sips -Z 256 docs/images/icon.png >/dev/null
