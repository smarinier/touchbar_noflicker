// Copyright (C) 2026 Sébastien Marinier <seb@smarinier.net>
// SPDX-License-Identifier: AGPL-3.0-or-later
// Licensed under the GNU Affero General Public License v3.0 or later, see LICENSE.
//
// touchbar_noflicker — prevents the Touch Bar from flickering in its "black" state.
//
// After a period of inactivity, TouchBarServer clears the Touch Bar and then
// sets it to dimming step 4. On this Mac the OLED panel flickers (right side)
// at that step, whereas it stays black and stable at step 1, since its content
// has been cleared. This program watches the dimming step and replaces 4 with
// 1. TouchBarServer itself is left untouched: on wake, it restores the
// brightness it wants.
//
// When the Mac's display goes to sleep, TouchBarServer turns the Touch Bar off
// (displayState=1) instead of changing the step, and that flickers too. In
// that case we turn it back on at step 1, but only if TouchBarServer has
// already cleared it (bit 0x4 of the touchbarserver.state notification), so
// that no content is ever shown again.
//
// When the Mac is put to sleep from the Apple menu, TouchBarServer turns the
// Touch Bar off and releases the hardware (state 0x0) about 15 s before the
// actual sleep, which flickers as well. We turn it back on at step 1 too.
//
// Diagnosis (2026-12-26/27, MacBookPro15,1, macOS 15.7.4):
//   TouchBarServer running + step 4         -> flickers
//   TouchBarServer running + turnOff        -> flickers
//   TouchBarServer running + step 1         -> black, stable
//   TouchBarServer stopped + step 4         -> flickers
//   TouchBarServer stopped + turnOff/step 1 -> black, stable
//   Display sleep -> TouchBarServer calls turnOff         -> flickers
//   Menu sleep    -> turnOff + hardware released (0x0)    -> flickers until actual sleep
//
// Build: clang -fobjc-arc -O2 -framework Foundation touchbar_noflicker.m -o touchbar_noflicker

#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <signal.h>
#include <notify.h>
#include <unistd.h>

@interface DFRBrightnessClient : NSObject
- (long long)getDimmingStep;
- (long long)displayState;   // 1 = off, 2 = on
- (BOOL)turnOn;
- (BOOL)dimToStep:(long long)step;
@end

#ifndef VERSION
#define VERSION "dev"   // set by the Makefile from the VERSION file
#endif

static const uint64_t kTBSCleared = 0x4;  // touchbarserver.state: display disabled and cleared

static const long long kFlickerStep = 4;
static const long long kSafeStep = 1;
static const useconds_t kPollMicros = 250000;
static volatile sig_atomic_t gStop = 0;
static void onSignal(int s) { (void)s; gStop = 1; }

static void logmsg(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *m = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSDateFormatter *df = [NSDateFormatter new];
    df.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    printf("%s %s\n", [df stringFromDate:[NSDate date]].UTF8String, m.UTF8String);
    fflush(stdout);
}

static void usage(FILE *out, const char *prog) {
    fprintf(out,
        "usage: %s [-h | -V]\n"
        "\n"
        "Keeps the Touch Bar of a MacBook Pro with a T2 chip from flickering when it\n"
        "goes black (idle, display sleep, system sleep).\n"
        "\n"
        "TouchBarServer dims the cleared Touch Bar to step 4, or turns it off, and on\n"
        "some panels both states flicker. This program polls the Touch Bar state\n"
        "4 times per second and sets it back to step 1 instead: still black, since\n"
        "its content is cleared, but stable. TouchBarServer itself is not modified.\n"
        "\n"
        "It runs in the foreground and logs to stdout until it receives SIGINT or\n"
        "SIGTERM. It is meant to run as a LaunchAgent (see `make install`). No root\n"
        "privileges are needed.\n"
        "\n"
        "options:\n"
        "  -h, --help      show this help and exit\n"
        "  -V, --version   show the version and exit\n"
        "\n"
        "note: relies on Apple's private DFRBrightness framework; a macOS update may\n"
        "break it.\n",
        prog);
}

int main(int argc, char **argv) {
    const char *prog = strrchr(argv[0], '/') ? strrchr(argv[0], '/') + 1 : argv[0];
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "-h") || !strcmp(argv[i], "--help")) { usage(stdout, prog); return 0; }
        if (!strcmp(argv[i], "-V") || !strcmp(argv[i], "--version")) { printf("%s %s\n", prog, VERSION); return 0; }
        fprintf(stderr, "%s: unknown option: %s\n\n", prog, argv[i]);
        usage(stderr, prog);
        return 64;  // EX_USAGE
    }

    @autoreleasepool {
        if (!dlopen("/System/Library/PrivateFrameworks/DFRBrightness.framework/DFRBrightness", RTLD_NOW)) {
            logmsg(@"cannot load DFRBrightness: %s", dlerror());
            return 1;
        }
        Class cls = NSClassFromString(@"DFRBrightnessClient");
        DFRBrightnessClient *c = cls ? [[cls alloc] init] : nil;
        if (!c) { logmsg(@"DFRBrightnessClient unavailable"); return 1; }

        signal(SIGTERM, onSignal);
        signal(SIGINT, onSignal);

        char key[128];
        snprintf(key, sizeof key, "user.uid.%d.com.apple.system.touchbarserver.state", getuid());
        int token = -1;
        BOOL haveState = notify_register_check(key, &token) == NOTIFY_STATUS_OK;
        logmsg(@"started v%s (step=%lld, display=%lld, notification %@)", VERSION, [c getDimmingStep], [c displayState],
               haveState ? @"ok" : @"unavailable");

        while (!gStop) {
            @autoreleasepool {
                uint64_t tbs = 0;
                BOOL cleared = haveState && notify_get_state(token, &tbs) == NOTIFY_STATUS_OK && (tbs & kTBSCleared);
                long long step = [c getDimmingStep];
                BOOL acted = NO, ok = YES;

                if (cleared && [c displayState] == 1) {
                    // Display sleep: TouchBarServer turned off an already cleared Touch Bar.
                    ok = [c turnOn] && [c dimToStep:kSafeStep];
                    logmsg(@"Touch Bar off (display sleep) -> turned back on at step %lld (%@)", kSafeStep, ok ? @"ok" : @"failed");
                    acted = YES;
                } else if (haveState && tbs == 0 && [c displayState] == 1) {
                    // Mac going to sleep: TouchBarServer turned the Touch Bar off and
                    // released the hardware (state 0x0) ~15 s before the actual sleep.
                    ok = [c turnOn] && [c dimToStep:kSafeStep];
                    logmsg(@"Touch Bar off (hardware released, before sleep) -> turned back on at step %lld (%@)", kSafeStep, ok ? @"ok" : @"failed");
                    acted = YES;
                } else if (step == kFlickerStep) {
                    ok = [c dimToStep:kSafeStep];
                    logmsg(@"step %lld -> %lld (%@)", kFlickerStep, kSafeStep, ok ? @"ok" : @"failed");
                    acted = YES;
                }
                if (acted) sleep(ok ? 1 : 5);  // avoid looping if something keeps undoing our change
            }
            usleep(kPollMicros);
        }
        logmsg(@"stopped");
    }
    return 0;
}
