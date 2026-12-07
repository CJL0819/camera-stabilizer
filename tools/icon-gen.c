// SPDX-License-Identifier: MIT
// Copyright (c) 2026 404
//
// 生成一套「相机防抖」图标：圆角深蓝到青色的渐变底，加白色相机与镜头。
// 用 CoreGraphics 绘制、ImageIO 写 PNG，只跑在 CPU 上。
// 用法：./icon-gen 1024:apelin-icon.png 29:Resources/icon.png …
#include <CoreFoundation/CoreFoundation.h>
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <math.h>

static void FillRoundedRect(CGContextRef ctx, CGRect rect, CGFloat radius) {
    CGPathRef path = CGPathCreateWithRoundedRect(rect, radius, radius, NULL);
    CGContextAddPath(ctx, path);
    CGContextFillPath(ctx);
    CGPathRelease(path);
}

static void DrawIcon(CGContextRef ctx, CGFloat size) {
    CGFloat s = size;

    // 底：圆角方块 + 斜向渐变
    CGPathRef background = CGPathCreateWithRoundedRect(CGRectMake(0, 0, s, s), s * 0.2237f, s * 0.2237f, NULL);
    CGContextSaveGState(ctx);
    CGContextAddPath(ctx, background);
    CGContextClip(ctx);

    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGFloat components[8] = {0.07f, 0.11f, 0.30f, 1.0f, 0.04f, 0.49f, 0.62f, 1.0f};
    CGFloat locations[2] = {0.0f, 1.0f};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(space, components, locations, 2);
    CGContextDrawLinearGradient(ctx, gradient,
                                CGPointMake(0, 0), CGPointMake(s, s),
                                kCGGradientDrawsBeforeStartLocation | kCGGradientDrawsAfterEndLocation);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(space);

    // 机身
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    FillRoundedRect(ctx, CGRectMake(s * 0.16f, s * 0.28f, s * 0.68f, s * 0.42f), s * 0.075f);
    // 取景器凸起
    FillRoundedRect(ctx, CGRectMake(s * 0.34f, s * 0.66f, s * 0.22f, s * 0.09f), s * 0.03f);

    // 镜头：深色圈 + 青色内圈
    CGFloat cx = s * 0.5f;
    CGFloat cy = s * 0.49f;
    CGContextSetRGBStrokeColor(ctx, 0.05f, 0.13f, 0.32f, 1);
    CGContextSetLineWidth(ctx, s * 0.045f);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - s * 0.135f, cy - s * 0.135f, s * 0.27f, s * 0.27f));
    CGContextSetRGBFillColor(ctx, 0.05f, 0.45f, 0.60f, 1);
    CGContextFillEllipseInRect(ctx, CGRectMake(cx - s * 0.075f, cy - s * 0.075f, s * 0.15f, s * 0.15f));

    // 闪光灯
    CGContextSetRGBFillColor(ctx, 0.05f, 0.45f, 0.60f, 1);
    CGContextFillEllipseInRect(ctx, CGRectMake(s * 0.225f, s * 0.60f, s * 0.055f, s * 0.055f));

    // 防抖：镜头两侧对称的双弧，表示被稳住的画面
    CGContextSetRGBStrokeColor(ctx, 0.05f, 0.60f, 0.72f, 1);
    CGContextSetLineWidth(ctx, s * 0.028f);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextAddArc(ctx, cx, cy, s * 0.205f, (CGFloat)M_PI * 0.78f, (CGFloat)M_PI * 1.22f, 0);
    CGContextStrokePath(ctx);
    CGContextAddArc(ctx, cx, cy, s * 0.205f, (CGFloat)M_PI * -0.22f, (CGFloat)M_PI * 0.22f, 0);
    CGContextStrokePath(ctx);

    CGContextRestoreGState(ctx);
    CGPathRelease(background);
}

static int WritePNG(CGContextRef ctx, const char *path) {
    CGImageRef image = CGBitmapContextCreateImage(ctx);
    if (image == NULL) {
        fprintf(stderr, "CGBitmapContextCreateImage failed for %s\n", path);
        return 1;
    }
    CFMutableDataRef data = CFDataCreateMutable(NULL, 0);
    CGImageDestinationRef destination = CGImageDestinationCreateWithData(data, CFSTR("public.png"), 1, NULL);
    if (destination == NULL) {
        fprintf(stderr, "CGImageDestinationCreateWithData failed for %s\n", path);
        CFRelease(image);
        CFRelease(data);
        return 1;
    }
    CGImageDestinationAddImage(destination, image, NULL);
    int status = 0;
    if (!CGImageDestinationFinalize(destination)) {
        fprintf(stderr, "CGImageDestinationFinalize failed for %s\n", path);
        status = 1;
    } else {
        FILE *file = fopen(path, "wb");
        if (file == NULL) {
            fprintf(stderr, "cannot open %s\n", path);
            status = 1;
        } else {
            fwrite(CFDataGetBytePtr(data), 1, (size_t)CFDataGetLength(data), file);
            fclose(file);
        }
    }
    CFRelease(destination);
    CFRelease(data);
    CFRelease(image);
    return status;
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "usage: icon-gen <size>:<path> [...]\n");
        return 2;
    }
    int status = 0;
    for (int i = 1; i < argc; i++) {
        char *argument = argv[i];
        char *colon = strchr(argument, ':');
        if (colon == NULL) {
            fprintf(stderr, "bad argument %s\n", argument);
            status = 2;
            continue;
        }
        *colon = '\0';
        size_t size = (size_t)atoi(argument);
        const char *path = colon + 1;
        if (size < 8 || size > 4096) {
            fprintf(stderr, "bad size in %s\n", argument);
            status = 2;
            continue;
        }
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(NULL, size, size, 8, size * 4, space,
                                                 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
        CGColorSpaceRelease(space);
        if (ctx == NULL) {
            fprintf(stderr, "CGBitmapContextCreate failed for %s\n", path);
            status = 1;
            continue;
        }
        CGContextSetShouldAntialias(ctx, true);
        CGContextSetAllowsAntialiasing(ctx, true);
        CGContextClearRect(ctx, CGRectMake(0, 0, (CGFloat)size, (CGFloat)size));
        DrawIcon(ctx, (CGFloat)size);
        if (WritePNG(ctx, path) != 0) status = 1;
        CGContextRelease(ctx);
        printf("%s (%zu px)\n", path, size);
    }
    return status;
}
