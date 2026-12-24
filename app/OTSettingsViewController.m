// SPDX-License-Identifier: GPL-3.0-or-later
#import "OTSettingsViewController.h"
#import "OTSettings.h"

// elenco di scelte con spunta
@interface OTChoiceViewController : UITableViewController
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong) NSArray *titles, *values;
@end

@implementation OTChoiceViewController
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return (NSInteger)[_titles count]; }
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p
{
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    c.textLabel.text = _titles[p.row];
    id v = _values[p.row];
    BOOL on = [v isKindOfClass:[NSString class]] ? [[OTSettings string:_key] isEqualToString:v]
                                                 : [OTSettings integer:_key] == [v integerValue];
    c.accessoryType = on ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return c;
}
- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p
{
    id v = _values[p.row];
    if ([v isKindOfClass:[NSString class]]) [OTSettings setString:v forKey:_key];
    else [OTSettings setInteger:[v integerValue] forKey:_key];
    [self.navigationController popViewControllerAnimated:YES];
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
@end

@interface OTSettingsViewController () <UITextFieldDelegate>
@end

@implementation OTSettingsViewController {
    UITextField *_shell;
}

- (id)init
{
    self = [super initWithStyle:UITableViewStyleGrouped];
    if (self) self.title = L(@"Settings");
    return self;
}

- (void)viewDidLoad
{
    [super viewDidLoad];
    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(done)];
}

- (void)viewWillAppear:(BOOL)a { [super viewWillAppear:a]; [self.tableView reloadData]; }

- (void)done
{
    [self.view endEditing:YES];
    [self dismissViewControllerAnimated:YES completion:nil];
}

// righe: titolo, chiave, nomi, valori
- (NSArray *)choices
{
    NSMutableArray *themes = [NSMutableArray array], *ids = [NSMutableArray array];
    for (int i = 0; i < OTThemeCount; i++) {
        [themes addObject:L(@(OTThemes[i].name))];
        [ids addObject:@(i)];
    }
    NSMutableArray *fonts = [NSMutableArray arrayWithObjects:@"DejaVu Sans Mono", @"Courier", nil];
    if ([UIFont fontWithName:@"Menlo-Regular" size:10]) [fonts addObject:@"Menlo"];
    return @[
        @[ L(@"Theme"), @"theme", themes, ids ],
        @[ L(@"Font"), @"font", fonts, fonts ],
        @[ L(@"Text size"), @"fontSize", @[ @"7", @"8", @"9", @"10", @"11", @"12", @"14", @"16", @"18", @"20", @"24" ],
           @[ @7, @8, @9, @10, @11, @12, @14, @16, @18, @20, @24 ] ],
        @[ L(@"Scrollback lines"), @"scrollback", @[ @"250", @"1000", @"2000", @"5000" ], @[ @250, @1000, @2000, @5000 ] ],
        @[ L(@"Cursor"), @"cursor", @[ L(@"Block"), L(@"Underline"), L(@"Bar") ], @[ @0, @1, @2 ] ],
        @[ L(@"Bell"), @"bell", @[ L(@"None"), L(@"Visual"), L(@"Vibrate") ], @[ @0, @1, @2 ] ],
    ];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)t { return 3; }
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s { return s == 0 ? (NSInteger)[[self choices] count] + 1 : 1; }
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s { return s == 1 ? L(@"Shell") : nil; }
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s
{
    return s == 1 ? L(@"Leave empty to use your login shell. Applies to new tabs.") : nil;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)p
{
    UITableViewCell *c = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:nil];
    c.textLabel.adjustsFontSizeToFitWidth = YES;
    if (p.section == 1) {
        _shell = [[UITextField alloc] initWithFrame:CGRectInset(c.contentView.bounds, 12, 0)];
        _shell.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _shell.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
        _shell.placeholder = @"/bin/bash";
        _shell.text = [OTSettings string:@"shell"];
        _shell.autocorrectionType = UITextAutocorrectionTypeNo;
        _shell.autocapitalizationType = UITextAutocapitalizationTypeNone;
        _shell.returnKeyType = UIReturnKeyDone;
        _shell.delegate = self;
        _shell.accessibilityLabel = L(@"Shell");
        [c.contentView addSubview:_shell];
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    } else if (p.section == 2) {
        c.textLabel.text = L(@"About and licenses");
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (p.row == (NSInteger)[[self choices] count]) {
        c.textLabel.text = L(@"Keep screen on");
        UISwitch *s = [[UISwitch alloc] init];
        s.on = [OTSettings integer:@"keepAwake"] != 0;
        [s addTarget:self action:@selector(awake:) forControlEvents:UIControlEventValueChanged];
        c.accessoryView = s;
        c.selectionStyle = UITableViewCellSelectionStyleNone;
    } else {
        NSArray *r = [self choices][p.row];
        c.textLabel.text = r[0];
        NSUInteger i = [r[3] indexOfObject:[r[3][0] isKindOfClass:[NSString class]] ? (id)[OTSettings string:r[1]] : (id)@([OTSettings integer:r[1]])];
        c.detailTextLabel.text = i == NSNotFound ? [OTSettings string:r[1]] : r[2][i];
        c.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return c;
}

- (void)awake:(UISwitch *)s { [OTSettings setInteger:s.on forKey:@"keepAwake"]; }

- (BOOL)textFieldShouldReturn:(UITextField *)f { [f resignFirstResponder]; return YES; }

- (void)textFieldDidEndEditing:(UITextField *)f
{
    NSString *v = [f.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([v length] && ![[NSFileManager defaultManager] isExecutableFileAtPath:v]) {
        [[[UIAlertView alloc] initWithTitle:L(@"Not an executable file") message:v delegate:nil
                          cancelButtonTitle:L(@"OK") otherButtonTitles:nil] show];
        f.text = [OTSettings string:@"shell"];
        return;
    }
    [OTSettings setString:v ?: @"" forKey:@"shell"];
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)p
{
    [t deselectRowAtIndexPath:p animated:YES];
    if (p.section == 2) {
        UIViewController *about = [[UIViewController alloc] init];
        about.title = L(@"About");
        UITextView *text = [[UITextView alloc] initWithFrame:about.view.bounds];
        text.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        text.editable = NO;
        text.font = [UIFont systemFontOfSize:13];
        NSMutableString *s = [NSMutableString stringWithFormat:@"OpenTerminal %@\n%@\n\n",
            [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
            L(@"Free software, GPL-3.0-or-later, without any warranty.")];
        for (NSString *f in @[ @"LICENSE-libvterm", @"LICENSE-DejaVu", @"LICENSE" ]) {
            NSString *path = [[NSBundle mainBundle] pathForResource:f ofType:@"txt"];
            NSString *body = path ? [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] : nil;
            [s appendFormat:@"---- %@ ----\n%@\n", f, body ?: @""];
        }
        text.text = s;
        [about.view addSubview:text];
        [self.navigationController pushViewController:about animated:YES];
    } else if (p.section == 0 && p.row < (NSInteger)[[self choices] count]) {
        NSArray *r = [self choices][p.row];
        OTChoiceViewController *v = [[OTChoiceViewController alloc] initWithStyle:UITableViewStyleGrouped];
        v.title = r[0];
        v.key = r[1];
        v.titles = r[2];
        v.values = r[3];
        [self.navigationController pushViewController:v animated:YES];
    }
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskAll; }
@end
