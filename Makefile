# DiskR/W - darksword kernel r/w playground, rebuilt for TheosWin
ARCHS = arm64
TARGET = iphone:clang:16.5:17.0
INSTALL_PATH = /Applications

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = DiskRW

DiskRW_FILES = \
	Sources/main.m \
	Sources/DRAppDelegate.m \
	Sources/DRMainTabBarController.m \
	Sources/DRFilesViewController.m \
	Sources/DRFileInfoViewController.m \
	Sources/DRPermissionsViewController.m \
	Sources/DRTextEditorViewController.m \
	Sources/DRFileSystem.m \
	Sources/DRExploitManager.m \
	Sources/DRRootViewController.m \
	Sources/LogTextView.m \
	Sources/kexploit/kexploit_opa334.m \
	Sources/kexploit/offsets.m \
	Sources/kexploit/krw.m \
	Sources/kexploit/kutils.m \
	Sources/kexploit/vnode.m \
	Sources/utils/sandbox.m \
	Sources/utils/root.m

DiskRW_FRAMEWORKS = UIKit Foundation CoreFoundation IOSurface QuickLook MobileCoreServices
DiskRW_CFLAGS = -fobjc-arc -Wno-everything \
	-include $(CURDIR)/Sources/kexploit/compat_cpu.h \
	-I$(CURDIR)/Sources \
	-I$(CURDIR)/Sources/kexploit \
	-I$(CURDIR)/Sources/utils \
	-I$(CURDIR)/Sources/research
DiskRW_LDFLAGS = -rpath @executable_path/Frameworks

# Signing is done in build.sh with ldid (ad-hoc signature).
TARGET_CODESIGN = true

include $(THEOS_MAKE_PATH)/application.mk
