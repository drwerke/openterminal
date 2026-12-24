// SPDX-License-Identifier: GPL-3.0-or-later
#import "OTSettings.h"

NSString *const OTSettingsChanged = @"OTSettingsChanged";

#define ANSI_DARK { 0x000000, 0xcc3333, 0x33aa33, 0xc4a000, 0x4477dd, 0xb356b3, 0x22aaaa, 0xcccccc, \
                    0x666666, 0xff5f5f, 0x66dd66, 0xffdd44, 0x6699ff, 0xe080e0, 0x55dddd, 0xffffff }
#define ANSI_LIGHT { 0x000000, 0xb00000, 0x007000, 0x806000, 0x0040b0, 0x880088, 0x007080, 0x909090, \
                     0x505050, 0xd02020, 0x208820, 0x996e00, 0x2060d0, 0xa030a0, 0x108a99, 0x606060 }

const OTTheme OTThemes[] = {
    { 0xd8d8d8, 0x000000, 0xd8d8d8, ANSI_DARK, "Dark" },
    { 0x111111, 0xffffff, 0x333333, ANSI_LIGHT, "Light" },
    { 0x40e060, 0x001004, 0x80ff90, ANSI_DARK, "Green" },
    { 0xffb840, 0x100a00, 0xffd080, ANSI_DARK, "Amber" },
    { 0xf0f0f0, 0x10245c, 0xffff66, ANSI_DARK, "Blue" },
    { 0x333333, 0xf6efdc, 0x555555, ANSI_LIGHT, "Paper" },
};
const int OTThemeCount = sizeof OTThemes / sizeof *OTThemes;

@implementation OTSettings
+ (void)registerDefaults
{
    [[NSUserDefaults standardUserDefaults] registerDefaults:@{
        @"theme" : @0, @"font" : @"DejaVu Sans Mono", @"fontSize" : @(OT_ISPAD ? 14 : 10), @"scrollback" : @1000,
        @"cursor" : @0, @"bell" : @1, @"keepAwake" : @NO, @"shell" : @""
    }];
}
+ (NSInteger)integer:(NSString *)key { return [[NSUserDefaults standardUserDefaults] integerForKey:key]; }
+ (NSString *)string:(NSString *)key { return [[NSUserDefaults standardUserDefaults] stringForKey:key] ?: @""; }
+ (void)changed
{
    [[NSUserDefaults standardUserDefaults] synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:OTSettingsChanged object:nil];
}
+ (void)setInteger:(NSInteger)v forKey:(NSString *)key
{
    [[NSUserDefaults standardUserDefaults] setInteger:v forKey:key];
    [self changed];
}
+ (void)setString:(NSString *)v forKey:(NSString *)key
{
    [[NSUserDefaults standardUserDefaults] setObject:v forKey:key];
    [self changed];
}
+ (const OTTheme *)theme
{
    NSInteger i = [self integer:@"theme"];
    return &OTThemes[i >= 0 && i < OTThemeCount ? i : 0];
}
@end
