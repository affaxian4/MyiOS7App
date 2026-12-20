TARGET = iphone:clang:latest:7.0
ARCHS = armv7
IPHONEOS_DEPLOYMENT_TARGET = 6.0

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = MyiOS7App
MyiOS7App_FILES = main.m AppDelegate.m APIClient.m KeychainStore.m LoginViewController.m FeedViewController.m StoryViewController.m ReelsViewController.m UploadViewController.m ProfileViewController.m CommentsViewController.m
MyiOS7App_FRAMEWORKS = UIKit Foundation CoreGraphics MediaPlayer Security
MyiOS7App_CFLAGS = -fobjc-arc
MyiOS7App_RESOURCE_DIRS = Resources
MyiOS7App_INSTALL_PATH = /Applications

include $(THEOS_MAKE_PATH)/application.mk
