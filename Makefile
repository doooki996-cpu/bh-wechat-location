# WeChatPlugin Makefile - Build arm64 dylib without Theos
# Usage: make [clean]

PLUGIN_NAME = BHWeChatPlugin
SDK_PATH := $(shell xcrun --sdk iphoneos --show-sdk-path)
CC := $(shell xcrun --sdk iphoneos -f clang)
MIN_IOS_VERSION = 15.0
ARCH = arm64

SRCS = src/BHPluginConfig.m        src/BHSettingsViewController.m        src/BHSessionBoxViewController.m        src/BHMiyouListViewController.m        src/BHNotificationSettingsViewController.m        src/BHFriendSelectViewController.m        src/BHGroupSelectViewController.m        src/BHWeChatTweak.m

CFLAGS = -arch $(ARCH)          -isysroot $(SDK_PATH)          -miphoneos-version-min=$(MIN_IOS_VERSION)          -fobjc-arc          -fmodules -fmodules-cache-path=/tmp/clang-module-cache          -Isrc          -Wall -Wno-unused-variable -Wno-undeclared-selector -Wno-arc-performSelector-leaks

LDFLAGS = -arch $(ARCH)           -isysroot $(SDK_PATH)           -miphoneos-version-min=$(MIN_IOS_VERSION)           -dynamiclib           -install_name @rpath/$(PLUGIN_NAME).dylib           -framework UIKit           -framework Foundation           -framework LocalAuthentication           -framework Security           -framework CoreMotion           -lobjc

OUTPUT = build/$(PLUGIN_NAME).dylib

.PHONY: all clean

all: build_dir $(OUTPUT)
	@echo "\n✅ Build complete: $(OUTPUT)"
	@ls -lh $(OUTPUT)

build_dir:
	@mkdir -p build

$(OUTPUT): $(SRCS)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $^

clean:
	rm -rf build
	@echo "🧹 Cleaned"
