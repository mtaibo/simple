SCHEME := Simple-iOS
PROJECT := App/Simple.xcodeproj
DERIVED := App/build-ios
BUNDLE_ID := com.migueltaibo.simple
LOCAL_CONFIG := App/Config/Local.xcconfig
APP_PATH := $(DERIVED)/Build/Products/Release-iphoneos/Simple.app

CONFIG_DEVICE := $(shell awk -F= '/^[[:space:]]*DEVICE_UDID[[:space:]]*=/ {gsub(/[[:space:]]/, "", $$2); print $$2; exit}' $(LOCAL_CONFIG) 2>/dev/null)
DEVICE ?= $(CONFIG_DEVICE)

.PHONY: test generate open build-sim device clean

test:
	swift test

generate:
	xcodegen generate --spec App/project.yml

open: generate
	open $(PROJECT)

build-sim: generate
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) -destination 'generic/platform=iOS Simulator' -derivedDataPath $(DERIVED) CODE_SIGNING_ALLOWED=NO build

device: generate
	@test -f "$(LOCAL_CONFIG)" || (echo "Missing $(LOCAL_CONFIG). Copy $(LOCAL_CONFIG).example and set DEVELOPMENT_TEAM." && exit 1)
	@set -e; \
	UDID="$(DEVICE)"; \
	if [ -z "$$UDID" ]; then \
		UDID=$$(xcrun devicectl list devices | awk '/available \(paired\)/ && /physical/ {for (i=1; i<=NF; i++) if ($$i ~ /^[0-9A-Fa-f-]{16,}$/) {print $$i; exit}}'); \
	fi; \
	test -n "$$UDID" || (echo "No paired iPhone found. Connect it or pass DEVICE=<udid>." && exit 1); \
	echo "Building Release for device $$UDID..."; \
	xcodebuild -project "$(PROJECT)" -scheme "$(SCHEME)" -configuration Release \
		-destination "id=$$UDID" -derivedDataPath "$(DERIVED)" \
		-allowProvisioningUpdates build; \
	echo "Installing $(APP_PATH) on $$UDID..."; \
	for attempt in 1 2 3; do \
		xcrun devicectl device install app --device "$$UDID" "$(APP_PATH)" && break; \
		if [ "$$attempt" -eq 3 ]; then exit 1; fi; \
		echo "Install retry $$attempt/3..."; \
		sleep 2; \
	done; \
	echo "Launching $(BUNDLE_ID) on $$UDID..."; \
	for attempt in 1 2 3; do \
		xcrun devicectl device process launch --device "$$UDID" --terminate-existing "$(BUNDLE_ID)" && break; \
		if [ "$$attempt" -eq 3 ]; then exit 1; fi; \
		echo "Launch retry $$attempt/3..."; \
		sleep 2; \
	done

clean:
	rm -rf .build $(DERIVED) $(PROJECT)
