TARGET := iphone:clang:16.5:15.0
ARCHS = arm64 arm64e
THEOS_PACKAGE_SCHEME = roothide
INSTALL_TARGET_PROCESSES = WeChat

include $(THEOS)/makefiles/common.mk
TWEAK_NAME = IconSizeEx
IconSizeEx_FILES = Sources/ISERuntime.m Sources/ISEPreferences.m Sources/ISESettings.m Sources/ISERegistration.m
IconSizeEx_CFLAGS = -fobjc-arc -Wall -Wextra -Werror
IconSizeEx_FRAMEWORKS = UIKit Foundation QuartzCore
IconSizeEx_LIBRARIES = substrate
include $(THEOS_MAKE_PATH)/tweak.mk
