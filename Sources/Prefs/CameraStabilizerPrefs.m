// SPDX-License-Identifier: MIT
// Copyright (c) 2026 404
//
// 相机防抖的设置面板：Root.plist 描述那一行开关，值存在
// com.404.camerastabilizer 偏好域里，改动后 Preferences 会发
// com.404.camerastabilizer/changed，插件读同一个域。
#import <Preferences/PSListController.h>

@interface CameraStabilizerPrefsRootListController : PSListController
@end

@implementation CameraStabilizerPrefsRootListController

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

@end
