// SPDX-License-Identifier: MIT
// Copyright (c) 2026 404
//
// 相机防抖：任何进程里的 AVFoundation 摄像头连接默认开启视频防抖。
//
// 全部通过 Objective-C 运行时调用 AVCaptureConnection / AVCaptureSession 的方法，
// 不链接 AVFoundation 符号，这样注入到不碰相机的 App 里也不会把整个框架拉进来。
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <os/log.h>
#import <substrate.h>

static os_log_t TweakLog(void) {
    static os_log_t log;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        log = os_log_create(APELIN_PACKAGE_ID, "tweak");
    });
    return log;
}

// AVCaptureVideoStabilizationMode
enum {
    StabilizationOff = 0,
    StabilizationStandard = 1,
    StabilizationCinematic = 2,
    StabilizationAuto = -1,
};

static void (*OriginalSetPreferredMode)(id, SEL, NSInteger);
static void (*OriginalSetEnablesWhenAvailable)(id, SEL, BOOL);
static void (*OriginalStartRunning)(id, SEL);
static void (*OriginalCommitConfiguration)(id, SEL);
static void (*OriginalAddOutput)(id, SEL, id);
static void (*OriginalAddConnection)(id, SEL, id);

#pragma mark - 设置开关

static CFStringRef TweakDomain(void) {
    static CFStringRef domain;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        domain = CFStringCreateWithCString(kCFAllocatorDefault, APELIN_PACKAGE_ID, kCFStringEncodingUTF8);
    });
    return domain;
}

// 设置面板里的开关，值在插件自己的偏好域；没写过就按开启处理。
static BOOL StabilizationEnabled(void) {
    BOOL enabled = YES;
    CFPropertyListRef value = CFPreferencesCopyAppValue(CFSTR("enabled"), TweakDomain());
    if (value != NULL) {
        if (CFGetTypeID(value) == CFBooleanGetTypeID()) {
            enabled = CFBooleanGetValue((CFBooleanRef)value);
        } else if (CFGetTypeID(value) == CFNumberGetTypeID()) {
            int number = 0;
            if (CFNumberGetValue((CFNumberRef)value, kCFNumberIntType, &number)) {
                enabled = number != 0;
            }
        }
        CFRelease(value);
    }
    return enabled;
}

static void NoteDisabledOnce(void) {
    static int noted = 0;
    if (__atomic_exchange_n(&noted, 1, __ATOMIC_ACQ_REL) == 0) {
        os_log(TweakLog(), "Disabled by settings in %{public}s", getprogname());
    }
}

#pragma mark - 连接上的防抖

static BOOL SupportsVideoStabilization(id connection) {
    if (connection == nil) return NO;
    if (![connection respondsToSelector:@selector(isVideoStabilizationSupported)]) return NO;
    return ((BOOL (*)(id, SEL))objc_msgSend)(connection, @selector(isVideoStabilizationSupported));
}

static NSInteger PreferredMode(id connection) {
    if (![connection respondsToSelector:@selector(preferredVideoStabilizationMode)]) return StabilizationOff;
    return ((NSInteger (*)(id, SEL))objc_msgSend)(connection, @selector(preferredVideoStabilizationMode));
}

// 连接支持防抖而当前没要求防抖时，设成 Auto（由系统按格式和帧率挑合适的模式）。
static void ApplyStabilization(id connection, const char *reason) {
    if (connection == nil) return;
    if (!StabilizationEnabled()) return;
    @try {
        if (!SupportsVideoStabilization(connection)) return;
        if (PreferredMode(connection) != StabilizationOff) return;
        ((void (*)(id, SEL, NSInteger))objc_msgSend)(connection,
                                                     @selector(setPreferredVideoStabilizationMode:),
                                                     (NSInteger)StabilizationAuto);
        os_log(TweakLog(), "Stabilization on in %{public}s (%{public}s)", getprogname(), reason);
    } @catch (__unused NSException *exception) {
        // 宿主状态异常时宁可不动，也别把它弄崩。
    }
}

static void ApplyStabilizationToSession(id session, const char *reason) {
    if (session == nil) return;
    @try {
        NSArray *connections = ((id (*)(id, SEL))objc_msgSend)(session, @selector(connections));
        if (![connections isKindOfClass:[NSArray class]]) return;
        for (id connection in connections) {
            ApplyStabilization(connection, reason);
        }
    } @catch (__unused NSException *exception) {
    }
}

// 会话跑起来之后，硬件实际采用的防抖模式（Auto 不会出现在这里）。
static void LogActiveModes(id session) {
    if (session == nil) return;
    @try {
        NSArray *connections = ((id (*)(id, SEL))objc_msgSend)(session, @selector(connections));
        if (![connections isKindOfClass:[NSArray class]]) return;
        for (id connection in connections) {
            if (!SupportsVideoStabilization(connection)) continue;
            NSInteger active = ((NSInteger (*)(id, SEL))objc_msgSend)(connection,
                                                                      @selector(activeVideoStabilizationMode));
            os_log(TweakLog(), "Active stabilization mode %ld in %{public}s", (long)active, getprogname());
        }
    } @catch (__unused NSException *exception) {
    }
}

#pragma mark - 钩子

// App 主动关掉防抖时改成 Auto；它自己指定的标准／电影模式照旧保留。
static void HookedSetPreferredMode(id self, SEL _cmd, NSInteger mode) {
    NSInteger forwarded = mode;
    if (mode == StabilizationOff && StabilizationEnabled() && SupportsVideoStabilization(self)) {
        forwarded = StabilizationAuto;
        os_log(TweakLog(), "Stabilization off request raised to auto in %{public}s", getprogname());
    }
    OriginalSetPreferredMode(self, _cmd, forwarded);
}

// 旧接口（enablesVideoStabilizationWhenAvailable）一律打开。
static void HookedSetEnablesWhenAvailable(id self, SEL _cmd, BOOL enabled) {
    OriginalSetEnablesWhenAvailable(self, _cmd, StabilizationEnabled() ? YES : enabled);
}

static void HookedStartRunning(id self, SEL _cmd) {
    BOOL enabled = StabilizationEnabled();
    if (!enabled) {
        NoteDisabledOnce();
    } else {
        ApplyStabilizationToSession(self, "startRunning");
    }
    OriginalStartRunning(self, _cmd);
    if (enabled) {
        LogActiveModes(self);
    }
}

static void HookedCommitConfiguration(id self, SEL _cmd) {
    OriginalCommitConfiguration(self, _cmd);
    ApplyStabilizationToSession(self, "commitConfiguration");
}

static void HookedAddOutput(id self, SEL _cmd, id output) {
    OriginalAddOutput(self, _cmd, output);
    ApplyStabilizationToSession(self, "addOutput");
}

static void HookedAddConnection(id self, SEL _cmd, id connection) {
    OriginalAddConnection(self, _cmd, connection);
    ApplyStabilization(connection, "addConnection");
}

static void InstallHooks(void) {
    static int installed = 0;
    if (__atomic_load_n(&installed, __ATOMIC_ACQUIRE)) return;

    Class connectionClass = objc_getClass("AVCaptureConnection");
    Class sessionClass = objc_getClass("AVCaptureSession");
    if (connectionClass == Nil || sessionClass == Nil) return;

    if (__atomic_exchange_n(&installed, 1, __ATOMIC_ACQ_REL)) return;

    MSHookMessageEx(connectionClass,
                    @selector(setPreferredVideoStabilizationMode:),
                    (IMP)HookedSetPreferredMode,
                    (IMP *)&OriginalSetPreferredMode);
    MSHookMessageEx(connectionClass,
                    @selector(setEnablesVideoStabilizationWhenAvailable:),
                    (IMP)HookedSetEnablesWhenAvailable,
                    (IMP *)&OriginalSetEnablesWhenAvailable);
    MSHookMessageEx(sessionClass, @selector(startRunning), (IMP)HookedStartRunning, (IMP *)&OriginalStartRunning);
    MSHookMessageEx(sessionClass,
                    @selector(commitConfiguration),
                    (IMP)HookedCommitConfiguration,
                    (IMP *)&OriginalCommitConfiguration);
    MSHookMessageEx(sessionClass, @selector(addOutput:), (IMP)HookedAddOutput, (IMP *)&OriginalAddOutput);
    MSHookMessageEx(sessionClass,
                    @selector(addConnection:),
                    (IMP)HookedAddConnection,
                    (IMP *)&OriginalAddConnection);
    os_log(TweakLog(), "Hooks installed in %{public}s", getprogname());
    os_log(TweakLog(), "Setting enabled: %d in %{public}s", (int)StabilizationEnabled(), getprogname());
}

__attribute__((constructor)) static void TweakInitialize(void) {
    // Apelin's confirm_loaded looks for this exact marker and build id under
    // the package id's subsystem. Keep the line, and keep it public.
    os_log(TweakLog(), "ApelinLoaded %{public}s in %{public}s", APELIN_BUILD_ID, getprogname());

    if (objc_getClass("AVCaptureConnection") != Nil) {
        InstallHooks();
        return;
    }

    // AVFoundation 也可能在 App 起来之后才被 dlopen，稍后再试几次。
    static const int64_t delays[] = {1, 3, 10};
    for (size_t i = 0; i < sizeof(delays) / sizeof(delays[0]); i++) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delays[i] * NSEC_PER_SEC),
                       dispatch_get_main_queue(), ^{
                           InstallHooks();
                       });
    }
}
