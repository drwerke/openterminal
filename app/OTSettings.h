// SPDX-License-Identifier: GPL-3.0-or-later
// Preferenze (NSUserDefaults) e temi. Non contiene mai testo del terminale.
#import "OTCommon.h"

extern NSString *const OTSettingsChanged;

typedef struct {
    uint32_t fg, bg, cursor, ansi[16];
    const char *name;
} OTTheme;

extern const OTTheme OTThemes[];
extern const int OTThemeCount;

@interface OTSettings : NSObject
+ (void)registerDefaults;
+ (NSInteger)integer:(NSString *)key;
+ (void)setInteger:(NSInteger)v forKey:(NSString *)key;
+ (NSString *)string:(NSString *)key;
+ (void)setString:(NSString *)v forKey:(NSString *)key;
+ (const OTTheme *)theme;
@end
