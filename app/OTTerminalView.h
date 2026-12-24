// SPDX-License-Identifier: GPL-3.0-or-later
#import "OTCommon.h"
#import "OTRenderer.h"
#import "OTSession.h"
#import "OTKeyBar.h"

@class OTTerminalView;
@protocol OTTerminalViewDelegate <NSObject>
- (void)terminalViewClose:(OTTerminalView *)v;
- (void)terminalViewPaste:(OTTerminalView *)v;
- (void)terminalView:(OTTerminalView *)v zoomTo:(int)size;
@end

@interface OTTerminalView : UIScrollView <UIKeyInput, UIScrollViewDelegate, OTKeyBarDelegate>
@property (nonatomic, weak) id<OTTerminalViewDelegate> terminalDelegate;
@property (nonatomic, strong) OTSession *session;
@property (nonatomic, strong) OTRenderer *renderer;
@property (nonatomic, strong) OTKeyBar *keyBar;
@property (nonatomic) UITextAutocorrectionType autocorrectionType;
@property (nonatomic) UITextAutocapitalizationType autocapitalizationType;
@property (nonatomic) UITextSpellCheckingType spellCheckingType;
@property (nonatomic) UIKeyboardType keyboardType;
@property (nonatomic) UIKeyboardAppearance keyboardAppearance;
@property (nonatomic) UIReturnKeyType returnKeyType;
- (void)getRows:(int *)rows cols:(int *)cols;
- (void)refresh;
- (void)scrollToBottom;
- (void)pasteString:(NSString *)s;
@end
