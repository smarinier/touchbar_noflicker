// Copyright (C) 2026 Sébastien Marinier <seb@smarinier.net>
// SPDX-License-Identifier: AGPL-3.0-or-later
// Licensed under the GNU Affero General Public License v3.0 or later, see LICENSE.
//
// probe — reads (and optionally changes) the Touch Bar brightness state.
// Usage: probe [off|on|<step>]
//
// Build: clang -fobjc-arc -O2 -framework Foundation probe.m -o probe

#import <Foundation/Foundation.h>
#include <dlfcn.h>

@interface DFRBrightnessClient : NSObject
- (long long)getDimmingStep;
- (long long)displayState;   // 1 = off, 2 = on
- (long long)harmonyState;
- (id)copyPropertyForKey:(id)key;
- (BOOL)turnOff;
- (BOOL)turnOn;
- (BOOL)dimToStep:(long long)step;
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        dlopen("/System/Library/PrivateFrameworks/DFRBrightness.framework/DFRBrightness", RTLD_NOW);
        DFRBrightnessClient *c = [[NSClassFromString(@"DFRBrightnessClient") alloc] init];
        printf("client=%p\n", c);
        if (!c) return 1;

        printf("dimmingStep=%lld displayState=%lld harmony=%lld\n",
               [c getDimmingStep], [c displayState], [c harmonyState]);
        for (NSString *k in @[@"DFRDimmingStep", @"DFRBrightness", @"DFRDisplayState"])
            printf("%s=%s\n", k.UTF8String, [[[c copyPropertyForKey:k] description] UTF8String]);

        if (argc > 1) {
            NSString *a = @(argv[1]);
            BOOL r;
            if ([a isEqual:@"off"])     r = [c turnOff];
            else if ([a isEqual:@"on"]) r = [c turnOn];
            else                        r = [c dimToStep:a.longLongValue];
            printf("%s -> %d\n", argv[1], r);
            sleep(1);
            printf("after: dimmingStep=%lld displayState=%lld\n", [c getDimmingStep], [c displayState]);
        }
    }
    return 0;
}
