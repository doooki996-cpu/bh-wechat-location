# WeChatPlugin Makefile - Build arm64 dylib without Theos
# Usage: make [clean] / make test / make verify

PLUGIN_NAME = BHWeChatPlugin
SDK_PATH := $(shell xcrun --sdk iphoneos --show-sdk-path)
MACOS_SDK_PATH := $(shell xcrun --sdk macosx --show-sdk-path)
CC := $(shell xcrun --sdk iphoneos -f clang)
HOST_CC := $(shell xcrun --sdk macosx -f clang)
MIN_IOS_VERSION = 15.0
ARCH = arm64

SRCS = src/BHPluginConfig.m \
       src/BHSettingsViewController.m \
       src/BHSessionBoxViewController.m \
       src/BHMiyouListViewController.m \
       src/BHNotificationSettingsViewController.m \
       src/BHFriendSelectViewController.m \
       src/BHGroupSelectViewController.m \
       src/BHWeChatTweak.m \
       src/BHCoordMath.c \
       src/BHLocationMotion.c \
       src/BHCoordTransform.m \
       src/BHLocationEngine.m \
       src/BHLocationHook.m \
       src/BHLocationSettingsViewController.m \
       src/BHMapPickerViewController.m

CFLAGS = -arch $(ARCH) \
         -isysroot $(SDK_PATH) \
         -miphoneos-version-min=$(MIN_IOS_VERSION) \
         -fobjc-arc \
         -fmodules -fmodules-cache-path=/tmp/clang-module-cache \
         -Isrc \
         -Wall -Wno-unused-variable -Wno-undeclared-selector -Wno-arc-performSelector-leaks

LDFLAGS = -arch $(ARCH) \
          -isysroot $(SDK_PATH) \
          -miphoneos-version-min=$(MIN_IOS_VERSION) \
          -dynamiclib \
          -install_name @rpath/$(PLUGIN_NAME).dylib \
          -framework UIKit \
          -framework Foundation \
          -framework LocalAuthentication \
          -framework Security \
          -framework CoreMotion \
          -framework CoreLocation \
          -framework MapKit \
          -framework QuartzCore \
          -lobjc

OUTPUT = build/$(PLUGIN_NAME).dylib
TEST_BIN = build/BHLocationTests
TEST_CFLAGS = -isysroot $(MACOS_SDK_PATH) -fobjc-arc -fmodules -fmodules-cache-path=/tmp/clang-module-cache -Isrc \
              -framework Foundation -framework CoreLocation -framework MapKit -framework QuartzCore

.PHONY: all clean test verify build_dir

all: build_dir $(OUTPUT)
	@echo ""
	@echo "Build complete: $(OUTPUT)"
	@ls -lh $(OUTPUT)

build_dir:
	@mkdir -p build

$(OUTPUT): $(SRCS)
	$(CC) $(CFLAGS) $(LDFLAGS) -o $@ $(SRCS)

clean:
	rm -rf build
	@echo "Cleaned"

# macOS 本机单测（BHLocationTests.m + 纯 C 坐标核心 + 纯 C 运动核心）
test: build_dir
	$(HOST_CC) $(TEST_CFLAGS) Tests/BHLocationTests.m src/BHCoordTransform.m src/BHLocationEngine.m src/BHCoordMath.c src/BHLocationMotion.c -o $(TEST_BIN)
	./$(TEST_BIN)
	$(HOST_CC) -isysroot $(MACOS_SDK_PATH) -std=c11 -Isrc Tests/BHCoordMathTests.c src/BHCoordMath.c -lm -o build/BHCoordMathTests
	./build/BHCoordMathTests
	$(HOST_CC) -isysroot $(MACOS_SDK_PATH) -std=c11 -Isrc Tests/BHLocationMotionTests.c src/BHLocationMotion.c src/BHCoordMath.c -lm -o build/BHLocationMotionTests
	./build/BHLocationMotionTests

# 依赖门禁：必须为 arm64 Mach-O dylib；otool -L 只允许系统库（出现 libsubstrate 或非系统路径直接失败）
verify: $(OUTPUT)
	@echo "--- file ---"
	@file $(OUTPUT)
	@file $(OUTPUT) | grep -q "Mach-O 64-bit dynamically linked shared library arm64" || { echo "VERIFY FAIL: $(OUTPUT) is not an arm64 Mach-O dylib"; exit 1; }
	@echo "--- otool -L ---"
	@otool -L $(OUTPUT)
	@if otool -L $(OUTPUT) | grep -Eiq 'substrate|ellekit'; then echo "VERIFY FAIL: forbidden library referenced"; exit 1; fi
	@otool -L $(OUTPUT) | tail -n +2 | awk '{print $$1}' | grep -v ":$$" | grep -v "^@rpath/$(PLUGIN_NAME).dylib$$" | while read dep; do \
	  case "$$dep" in \
	    /System/Library/*|/usr/lib/*) ;; \
	    *) echo "VERIFY FAIL: non-system dependency: $$dep"; exit 1 ;; \
	  esac; \
	done
	@echo "VERIFY PASS: arm64 dylib, system libraries only, no libsubstrate"
