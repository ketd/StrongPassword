APP_NAME := StrongPassword
APP_INSTALL_DIR ?= $(HOME)/Applications

.PHONY: build release app package install uninstall clean

build:
	swift build

release:
	swift build -c release

app:
	./scripts/build-app.sh

package:
	./scripts/package-release.sh

install: app
	mkdir -p "$(APP_INSTALL_DIR)"
	rm -rf "$(APP_INSTALL_DIR)/$(APP_NAME).app"
	cp -R ".build/app/$(APP_NAME).app" "$(APP_INSTALL_DIR)/$(APP_NAME).app"
	@echo "Installed $(APP_NAME).app to $(APP_INSTALL_DIR)/$(APP_NAME).app"

uninstall:
	rm -rf "$(APP_INSTALL_DIR)/$(APP_NAME).app"

clean:
	swift package clean
	rm -rf .build/app .build/dist
