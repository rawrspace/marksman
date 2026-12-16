.PHONY: build test app icon
build:
	swift build --product SafariLinkwardenSync
test:
	swift run SyncCoreChecks
app:
	bash scripts/build-app.sh
icon:
	swift scripts/make-icon.swift "$(CURDIR)"
