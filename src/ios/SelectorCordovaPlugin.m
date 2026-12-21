#import "SelectorCordovaPlugin.h"

#import <Cordova/CDVAvailability.h>

// Epicollect5 fork of jasonmamy/cordova-wheel-selector-plugin (MIT).
//
// iOS 26 changed the toolbar metrics and gave bar buttons Liquid Glass
// capsules: the upstream 44pt toolbar with a 180pt title item clipped the
// trailing "Confirm" button. On iOS 26+ this file draws the actions as plain
// capsule buttons on the sheet instead, with the title in the remaining
// space. The layout follows CogniFit's MIT-licensed fork; colours are
// Epicollect5's.
//
// The dimmed layer keeps swallowing taps on iPhone: only the buttons dismiss
// the picker, as before.

#define IS_IPAD ([UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad)

static const CGFloat kGlassHeaderHeight = 72.0f;
static const CGFloat kGlassButtonHeight = 48.0f;
static const CGFloat kGlassButtonMargin = 16.0f;
static const CGFloat kGlassSheetCornerRadius = 28.0f;
static const CGFloat kPickerHeight = 260.0f;

typedef NS_ENUM(NSInteger, SelectorResultType) {
  SelectorResultTypeCanceled = 0,
  SelectorResultTypeDone = 1
};

// The dimmed layer behind the picker on iPhone. It follows its superview's
// size and tells when that size changes (the interface rotated), so the picker
// is not left laid out for the old size.
@interface SelectorModalView : UIView

@property (nonatomic, copy) void (^onResize)(void);
@property (nonatomic, assign) CGSize laidOutSize;

@end

@implementation SelectorModalView

- (void)layoutSubviews {
  [super layoutSubviews];
  CGSize size = self.bounds.size;
  if (!CGSizeEqualToSize(self.laidOutSize, CGSizeZero) && !CGSizeEqualToSize(self.laidOutSize, size) && self.onResize) {
    dispatch_async(dispatch_get_main_queue(), self.onResize);
  }
  self.laidOutSize = size;
}

@end

// Watches the host view's size without drawing or intercepting touches. The
// iPad popover content is laid out for one window size; when that size
// changes (rotation, Split View, Slide Over) the picker is cancelled, as on
// iPhone rotation. Same size-change detection as SelectorModalView.
@interface SelectorResizeObserverView : UIView

@property (nonatomic, copy) void (^onResize)(void);
@property (nonatomic, assign) CGSize laidOutSize;

@end

@implementation SelectorResizeObserverView

- (void)layoutSubviews {
  [super layoutSubviews];
  CGSize size = self.bounds.size;
  if (!CGSizeEqualToSize(self.laidOutSize, CGSizeZero) && !CGSizeEqualToSize(self.laidOutSize, size) && self.onResize) {
    dispatch_async(dispatch_get_main_queue(), self.onResize);
  }
  self.laidOutSize = size;
}

@end

@interface SelectorCordovaPlugin () <UIPopoverPresentationControllerDelegate, UIPickerViewDelegate, UIPickerViewDataSource>

@property (nonatomic, copy) NSString* callbackId;
@property (nonatomic, strong) NSMutableDictionary *options;
@property (nonatomic, strong) UIPickerView *pickerView;
@property (nonatomic, strong) UIViewController *popoverViewController;
@property (nonatomic, strong) SelectorModalView *modalView;
@property (nonatomic, strong) SelectorResizeObserverView *resizeObserverView;
@property (nonatomic, strong) NSArray *items;
@property (nonatomic, strong) NSMutableDictionary *itemsSelectedIndexes;
@property (nonatomic, assign) UIUserInterfaceStyle forcedInterfaceStyle;

@end

@implementation SelectorCordovaPlugin

- (void)showSelector:(CDVInvokedUrlCommand *)command {
  _callbackId = command.callbackId;

  // NOTE: All default options are assumed to be set in JS code
  _options = [command.arguments objectAtIndex:0];
  _items = [_options objectForKey:@"displayItems"];
  _forcedInterfaceStyle = [self resolvedInterfaceStyle];

  UIView *view = [self createPickerView];
  if (@available(iOS 13.0, *)) {
    [view setOverrideUserInterfaceStyle:_forcedInterfaceStyle];
  }

  NSDictionary *defaultItems = [_options objectForKey:@"defaultItems"];
  _itemsSelectedIndexes = [@{} mutableCopy];

  for (NSUInteger columnIndex = 0; columnIndex < _items.count; columnIndex++) {
    NSString *columnIndexString = [NSString stringWithFormat:@"%lu", (unsigned long)columnIndex];
    NSInteger initialValueIndex = 0;

    if (defaultItems) {
      NSString *value = [defaultItems objectForKey:columnIndexString];
      NSUInteger index = [[_items objectAtIndex:columnIndex] indexOfObject:value];
      if (NSNotFound != index) {
        initialValueIndex = index;
      }
    }
    [_itemsSelectedIndexes setValue:@(initialValueIndex) forKey:columnIndexString];
    [_pickerView selectRow:initialValueIndex inComponent:columnIndex animated:NO];
  }

  if (IS_IPAD) {
    return [self presentPopoverForView:view];
  } else {
    return [self presentModalViewForView:view];
  }
}

- (void)hideSelector:(CDVInvokedUrlCommand *)command {
  if (_callbackId) {
    [self.commandDelegate sendPluginResult:[CDVPluginResult resultWithStatus:CDVCommandStatus_ERROR] callbackId:_callbackId];
    _callbackId = nil;
  }

  _callbackId = command.callbackId;
  [self didDismissWithCancelButton:self];
}

- (UIView *)createPickerView {
  BOOL liquidGlass = [self usesLiquidGlass];
  CGFloat pickerTop = liquidGlass ? kGlassHeaderHeight : 40.0f;
  CGFloat bottomPadding = [self getSafeBottomPadding];

  // Initialize container view. The picker keeps a 260pt area in total; the
  // bottom safe area is empty space below the wheel.
  UIView *view = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.viewSize.width, pickerTop + kPickerHeight)];
  [view setBackgroundColor:[self pickerBackgroundColor]];
  if (liquidGlass) {
    view.layer.cornerRadius = kGlassSheetCornerRadius;
    view.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    view.clipsToBounds = YES;
  }

  // Initialize picker
  _pickerView = [[UIPickerView alloc] initWithFrame:CGRectMake(0, pickerTop, self.viewSize.width, kPickerHeight - bottomPadding)];
  [_pickerView setDelegate:self];
  [_pickerView setBackgroundColor:[self pickerBackgroundColor]];
  if (@available(iOS 13.0, *)) {
    [_pickerView setOverrideUserInterfaceStyle:_forcedInterfaceStyle];
  }

  if (liquidGlass) {
    [view addSubview:self.pickerView];
    // Above the picker, so it does not cut the capsules' shadows.
    [self addGlassActionsToView:view];
    return view;
  }

  // Initialize toolbar
  UIToolbar *toolbar = [self createToolbar];
  [view addSubview:toolbar];

  // The picker draws a darkened alpha-only region on the first and last 8
  // pixels horizontally, but blurs the rest of its background. To make the
  // whole popup appear edge-to-edge, add blurring to the remaining edges.
  CGRect f = CGRectMake(0, toolbar.frame.origin.y, 8, view.frame.size.height - toolbar.frame.origin.y);

  UIToolbar *leftEdge = [[UIToolbar alloc] initWithFrame:f];
  leftEdge.barStyle = toolbar.barStyle;
  leftEdge.translucent = NO;
  leftEdge.barTintColor = toolbar.barTintColor;
  f.origin.x = view.frame.size.width - 8;

  UIToolbar *rightEdge = [[UIToolbar alloc] initWithFrame:f];
  rightEdge.barStyle = toolbar.barStyle;
  rightEdge.translucent = NO;
  rightEdge.barTintColor = toolbar.barTintColor;
  if (@available(iOS 13.0, *)) {
    [leftEdge setOverrideUserInterfaceStyle:_forcedInterfaceStyle];
    [rightEdge setOverrideUserInterfaceStyle:_forcedInterfaceStyle];
  }
  [view insertSubview:leftEdge atIndex:0];
  [view insertSubview:rightEdge atIndex:0];

  [view addSubview:self.pickerView];

  return view;
}

- (UIToolbar *)createToolbar {
  UIToolbar *toolbar = [[UIToolbar alloc] initWithFrame: CGRectMake(0, 0, self.viewSize.width, 44)];
  toolbar.barStyle = [self isDarkTheme] ? UIBarStyleBlack : UIBarStyleDefault;
  toolbar.translucent = NO;
  toolbar.barTintColor = [self toolbarBackgroundColor];
  toolbar.tintColor = [self toolbarActionColor];
  if (@available(iOS 13.0, *)) {
    [toolbar setOverrideUserInterfaceStyle:_forcedInterfaceStyle];
  }
  NSMutableArray *buttons = [[NSMutableArray alloc] init];

  // Create Cancel button
  UIBarButtonItem *cancelButton = [[UIBarButtonItem alloc] initWithTitle:[_options objectForKey:@"negativeButtonText"] style:UIBarButtonItemStylePlain target:self action:@selector(didDismissWithCancelButton:)];
  [buttons addObject:cancelButton];

  // Create title label aligned to center and appropriate spacers. The label
  // only takes the width of its text (up to 180pt) so it cannot push the Done
  // button off-screen.
  NSString *title = [_options objectForKey:@"title"];
  NSString *trimmed = [title stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  UIBarButtonItem *flexSpace = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil];

  if (trimmed != nil && trimmed.length > 0) {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    [label setTextAlignment:NSTextAlignmentCenter];
    [label setTextColor:[self toolbarTitleColor]];
    [label setFont:[UIFont boldSystemFontOfSize:[[_options objectForKey:@"fontSize"] floatValue]]];
    [label setBackgroundColor:[UIColor clearColor]];
    [label setText:trimmed];
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = 0.7;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    CGSize titleSize = [trimmed sizeWithAttributes:@{NSFontAttributeName: label.font}];
    label.frame = CGRectMake(0, 0, MIN(180.0, ceil(titleSize.width) + 8.0), 30);

    UIBarButtonItem *labelButton = [[UIBarButtonItem alloc] initWithCustomView:label];
    [buttons addObject:flexSpace];
    [buttons addObject:labelButton];
  }
  [buttons addObject:flexSpace];

  // Create Done button
  UIBarButtonItem *doneButton = [[UIBarButtonItem alloc] initWithTitle:[_options objectForKey:@"positiveButtonText"] style:UIBarButtonItemStyleDone target:self action:@selector(didDismissWithDoneButton:)];
  [buttons addObject:doneButton];
  [toolbar setItems:buttons animated:YES];

  return toolbar;
}

// With Liquid Glass a UIToolbar recolours what it holds, so the actions are
// plain buttons: Cancel a glass capsule in the label colour, Done a solid
// capsule in the brand colour.
- (void)addGlassActionsToView:(UIView *)view {
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
  if (@available(iOS 26.0, *)) {
    CGFloat top = (kGlassHeaderHeight - kGlassButtonHeight) / 2;

    UIButtonConfiguration *cancel = [UIButtonConfiguration glassButtonConfiguration];
    cancel.baseForegroundColor = [self toolbarTitleColor];
    UIButton *cancelButton = [self glassButtonWithConfiguration:cancel
                                                          title:[_options objectForKey:@"negativeButtonText"]
                                                         weight:UIFontWeightRegular
                                                         action:@selector(didDismissWithCancelButton:)];
    cancelButton.frame = CGRectMake(kGlassButtonMargin, top, cancelButton.frame.size.width, kGlassButtonHeight);

    UIButtonConfiguration *done = [UIButtonConfiguration filledButtonConfiguration];
    done.baseBackgroundColor = [self toolbarActionColor];
    done.baseForegroundColor = [self doneButtonTitleColor];
    UIButton *doneButton = [self glassButtonWithConfiguration:done
                                                        title:[_options objectForKey:@"positiveButtonText"]
                                                       weight:UIFontWeightSemibold
                                                       action:@selector(didDismissWithDoneButton:)];
    CGFloat doneWidth = doneButton.frame.size.width;
    doneButton.frame = CGRectMake(view.frame.size.width - kGlassButtonMargin - doneWidth, top, doneWidth, kGlassButtonHeight);

    NSString *title = [[_options objectForKey:@"title"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (title.length > 0) {
      CGFloat left = CGRectGetMaxX(cancelButton.frame) + 8;
      CGFloat titleWidth = MAX(0, CGRectGetMinX(doneButton.frame) - 8 - left);
      if (titleWidth >= 24) {
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(left, top, titleWidth, kGlassButtonHeight)];
        label.textAlignment = NSTextAlignmentCenter;
        label.textColor = [self toolbarTitleColor];
        label.font = [UIFont boldSystemFontOfSize:[[_options objectForKey:@"fontSize"] floatValue]];
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.7;
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.numberOfLines = 1;
        label.userInteractionEnabled = NO;
        label.text = title;
        [view addSubview:label];
      }
    }

    [view addSubview:cancelButton];
    [view addSubview:doneButton];
  }
#endif
}

- (UIButton *)glassButtonWithConfiguration:(UIButtonConfiguration *)configuration title:(NSString *)title weight:(UIFontWeight)weight action:(SEL)action API_AVAILABLE(ios(15.0)) {
  configuration.cornerStyle = UIButtonConfigurationCornerStyleCapsule;
  configuration.contentInsets = NSDirectionalEdgeInsetsMake(0, 20, 0, 20);
  NSDictionary *attributes = @{ NSFontAttributeName: [UIFont systemFontOfSize:17 weight:weight] };
  configuration.attributedTitle = [[NSAttributedString alloc] initWithString:title ?: @"" attributes:attributes];

  UIButton *button = [UIButton buttonWithConfiguration:configuration primaryAction:nil];
  [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
  [button sizeToFit];
  return button;
}

- (void)sendResultsFromPickerView:(UIPickerView *)pickerView resultType:(SelectorResultType)resultType {
  // A programmatic dismissal can be followed by the presentation delegate;
  // the result must only be sent once.
  if (_callbackId == nil) {
    return;
  }

  CDVPluginResult *pluginResult;

  if (resultType == SelectorResultTypeDone) {
    NSMutableArray *arr = [[NSMutableArray alloc] init];
    NSArray *sortedKeys = [[_itemsSelectedIndexes allKeys] sortedArrayUsingSelector: @selector(compare:)];

    for (NSString *key in sortedKeys) {
      NSString *theKey = key;
      NSInteger indexInDict = [theKey integerValue];
      NSInteger index = [[_itemsSelectedIndexes objectForKey:key] integerValue];
      NSString *indexAsString = [@(index) stringValue];

      NSString *valueFound = _items[indexInDict][index];
      NSDictionary *tmpDictionary = [NSDictionary dictionaryWithObjectsAndKeys:
                                     indexAsString, @"index",
                                     valueFound, [_options objectForKey:@"displayKey"], nil];

      [arr addObject:tmpDictionary];
    }

    pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_OK messageAsArray:arr];
  }

  if (resultType == SelectorResultTypeCanceled) {
    pluginResult = [CDVPluginResult resultWithStatus:CDVCommandStatus_ERROR];
  }

  [self.commandDelegate sendPluginResult:pluginResult callbackId:_callbackId];
  _callbackId = nil;
}

#pragma mark - Show picker

- (void)presentModalViewForView:(UIView *)pickerView {
  CGRect viewFrame = CGRectMake(0, 0, self.viewSize.width, self.viewSize.height);
  CGRect pickerViewFrame = CGRectMake(0, viewFrame.size.height, pickerView.frame.size.width, pickerView.frame.size.height);
  pickerView.frame = pickerViewFrame;

  SelectorModalView *modalView = [[SelectorModalView alloc] initWithFrame:viewFrame];
  modalView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  __weak SelectorCordovaPlugin *weakSelf = self;
  __weak SelectorModalView *weakModalView = modalView;
  modalView.onResize = ^{
    [weakSelf didRotateModalView:weakModalView];
  };
  _modalView = modalView;
  [_modalView setBackgroundColor:[UIColor clearColor]];
  if (@available(iOS 13.0, *)) {
    [_modalView setOverrideUserInterfaceStyle:_forcedInterfaceStyle];
  }
  [_modalView addSubview:pickerView];

  // Add the modal view to the current controller view. Capacitor 9 sets the
  // controller's view to the WKWebView itself, so this stays the full-screen,
  // non-scrolling host.
  [self.viewController.view addSubview:self.modalView];
  [self.viewController.view bringSubviewToFront:self.modalView];

  // Present the view animated
  [UIView animateWithDuration:0.3
                        delay:0.0
                      options: 0
                   animations:^{
                     [pickerView setFrame: CGRectOffset(pickerViewFrame, 0, -pickerViewFrame.size.height)];
                     [modalView setBackgroundColor:[UIColor colorWithWhite:0.0 alpha:0.5]];
                   }
                   completion:nil];
}

- (void)presentPopoverForView:(UIView *)view {
  UIViewController *popoverContent = [[UIViewController alloc] initWithNibName:nil bundle:nil];
  popoverContent.view = view;
  popoverContent.preferredContentSize = view.frame.size;
  if (@available(iOS 13.0, *)) {
    [popoverContent setOverrideUserInterfaceStyle:_forcedInterfaceStyle];
  }

  popoverContent.modalPresentationStyle = UIModalPresentationPopover;

  // Display picker at the center of the view, without an arrow
  UIPopoverPresentationController *popover = popoverContent.popoverPresentationController;
  popover.delegate = self;
  popover.sourceView = self.viewController.view;
  popover.sourceRect = [self popoverSourceRectInView:self.viewController.view];
  popover.permittedArrowDirections = 0;

  self.popoverViewController = popoverContent;
  [self.viewController presentViewController:popoverContent animated:YES completion:nil];

  // Cancel the popover if the window changes size while it is open: the
  // content is laid out for the size it opened with.
  SelectorResizeObserverView *observer = [[SelectorResizeObserverView alloc] initWithFrame:self.viewController.view.bounds];
  observer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  observer.userInteractionEnabled = NO;
  __weak SelectorCordovaPlugin *weakSelf = self;
  __weak SelectorResizeObserverView *weakObserver = observer;
  observer.onResize = ^{
    [weakSelf didResizeHostView:weakObserver];
  };
  _resizeObserverView = observer;
  [self.viewController.view addSubview:observer];
}

- (CGRect)popoverSourceRectInView:(UIView *)view {
  return CGRectMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds), 1, 1);
}

# pragma mark - Dismiss picker

// The interface rotated while the picker was showing: cancel it, as it was
// laid out for the old size.
- (void)didRotateModalView:(SelectorModalView *)modalView {
  if (modalView == nil || modalView != _modalView || _callbackId == nil) {
    return;
  }

  [self dismissModalView:modalView animated:YES];
  [self sendResultsFromPickerView:_pickerView resultType:SelectorResultTypeCanceled];
}

// The window changed size (rotation, Split View, Slide Over) while the
// popover was showing: cancel it, as it is laid out for the old size.
- (void)didResizeHostView:(SelectorResizeObserverView *)observerView {
  if (observerView == nil || observerView != _resizeObserverView || _callbackId == nil) {
    return;
  }

  // Dismiss instantly: the content is laid out for the old window size, so
  // an animated dismissal would show it clipped while fading out.
  [self dismissPopoverViewController:_popoverViewController animated:NO];
  [self sendResultsFromPickerView:_pickerView resultType:SelectorResultTypeCanceled];
}

- (IBAction)didDismissWithDoneButton:(id)sender {
  if (IS_IPAD) {
    [self dismissPopoverViewController:_popoverViewController animated:YES];
  } else {
    [self dismissModalView:_modalView animated:YES];
  }

  [self sendResultsFromPickerView:_pickerView resultType:SelectorResultTypeDone];
}

- (IBAction)didDismissWithCancelButton:(id)sender {
  if (IS_IPAD) {
    [self dismissPopoverViewController:_popoverViewController animated:YES];
  } else {
    [self dismissModalView:_modalView animated:YES];
  }

  [self sendResultsFromPickerView:_pickerView resultType:SelectorResultTypeCanceled];
}

#pragma mark - UIPopoverPresentationControllerDelegate

// Tapped outside the popover. The iPhone dimmed backdrop is deliberately not
// dismissible and has no gesture.
- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
  _popoverViewController = nil;
  [self stopWatchingHostViewResize];
  [self sendResultsFromPickerView:_pickerView resultType:SelectorResultTypeCanceled];
}

// Keep the popover in a compact width (Split View, Slide Over) instead of
// turning it into a sheet.
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(UIPresentationController *)controller traitCollection:(UITraitCollection *)traitCollection {
  return UIModalPresentationNone;
}

// Keep the popover centred when the interface rotates.
- (void)popoverPresentationController:(UIPopoverPresentationController *)popoverPresentationController willRepositionPopoverToRect:(inout CGRect *)rect inView:(inout UIView *__autoreleasing *)view {
  *rect = [self popoverSourceRectInView:*view];
}

- (void)dismissPopoverViewController:(UIViewController *)popoverViewController animated:(BOOL)animated {
  [popoverViewController dismissViewControllerAnimated:animated completion:nil];
  if (popoverViewController == _popoverViewController) {
    _popoverViewController = nil;
    [self stopWatchingHostViewResize];
  }
}

- (void)stopWatchingHostViewResize {
  [_resizeObserverView removeFromSuperview];
  _resizeObserverView = nil;
}

- (void)dismissModalView:(UIView *)modalView animated:(BOOL)animated {
  if ([modalView isKindOfClass:[SelectorModalView class]]) {
    ((SelectorModalView *)modalView).onResize = nil;
  }

  // Hide the view animated
  [UIView animateWithDuration:0.3
                        delay:0.0
                      options: 0
                   animations:^{
                     CGRect viewFrame = CGRectMake(0, 0, self.viewSize.width, self.viewSize.height);
                     [modalView.subviews.firstObject setFrame: CGRectOffset(viewFrame, 0, viewFrame.size.height)];
                     [modalView setBackgroundColor:[UIColor clearColor]];
                   }
                   completion:^(BOOL finished) {
                     [modalView removeFromSuperview];
                   }];
}

#pragma mark - UIPickerViewDelegate

- (void)pickerView:(UIPickerView *)pickerView didSelectRow:(NSInteger)row inComponent:(NSInteger)component {
  NSString* key = [NSString stringWithFormat:@"%li", (long)component];
  [_itemsSelectedIndexes setValue:@(row) forKey:key];
}

- (UIView *)pickerView:(UIPickerView *)pickerView viewForRow:(NSInteger)row forComponent:(NSInteger)component reusingView:(UIView *)view {
  UILabel* pickerLabel = (UILabel*)view;
  if (!pickerLabel) {
    pickerLabel = [[UILabel alloc] init];
    pickerLabel.font = [UIFont fontWithName:@"SourceSansPro-Semibold" size:[[_options objectForKey:@"fontSize"] floatValue]];
    pickerLabel.textAlignment = NSTextAlignmentCenter;
    pickerLabel.backgroundColor = [UIColor clearColor];
  }
  pickerLabel.textColor = [self pickerTextColor];
  [pickerLabel setText:_items[component][row]];
  return pickerLabel;
}

- (NSInteger)pickerView:(UIPickerView *)pickerView numberOfRowsInComponent:(NSInteger)component {
  return [_items[component] count];
}

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)pickerView {
  return _items.count;
}

- (NSString *)pickerView:(UIPickerView *)pickerView titleForRow:(NSInteger)row forComponent:(NSInteger)component {
  return _items[component][row];
}

- (CGFloat)pickerView:(UIPickerView *)pickerView widthForComponent:(NSInteger)component {
  if (_items.count >= 2) {
    return (pickerView.frame.size.width) / _items.count;
  } else {
    return pickerView.frame.size.width - 20;
  }
}

#pragma mark - Utilities

- (CGSize)viewSize {
  // The controller's view fills the app's window, including Split View and
  // Slide Over. Capacitor 9 sets it to the WKWebView itself.
  CGSize size = self.viewController.view.bounds.size;
  if (size.width <= 0 || size.height <= 0) {
    UIWindow *window = self.viewController.view.window;
    if (window) {
      size = window.bounds.size;
    }
  }
  if (size.width <= 0 || size.height <= 0) {
    size = [[UIScreen mainScreen] bounds].size;
  }
  if (IS_IPAD) {
    // Cap the popover at its usual 500x320 on full-screen iPads, but follow
    // the window on narrow Split View / Slide Over screens (minus a margin)
    // instead of opening a clipped 500pt content.
    return CGSizeMake(MIN(500, size.width - 32), MIN(320, size.height));
  }
  return size;
}

- (CGFloat) getSafeBottomPadding {
  UIWindow *window = self.viewController.view.window;
  if (window) {
    return window.safeAreaInsets.bottom;
  }
  return self.viewController.view.safeAreaInsets.bottom;
}

- (BOOL)usesLiquidGlass {
#if __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
  if (@available(iOS 26.0, *)) {
    // An app that opts out of the new design (UIDesignRequiresCompatibility)
    // keeps the old toolbar.
    return ![[[NSBundle mainBundle] objectForInfoDictionaryKey:@"UIDesignRequiresCompatibility"] boolValue];
  }
#endif
  return NO;
}

- (BOOL)isDarkTheme {
  NSString *theme = (NSString *)[_options objectForKey:@"theme"];
  if ([theme isEqualToString:@"light"]) {
    return NO;
  }
  if ([theme isEqualToString:@"dark"]) {
    return YES;
  }
  if (_forcedInterfaceStyle == UIUserInterfaceStyleDark) {
    return YES;
  }
  if (_forcedInterfaceStyle == UIUserInterfaceStyleLight) {
    return NO;
  }
  return self.viewController.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark;
}

- (UIUserInterfaceStyle)resolvedInterfaceStyle {
  NSString *theme = (NSString *)[_options objectForKey:@"theme"];
  if ([theme isEqualToString:@"dark"]) {
    return UIUserInterfaceStyleDark;
  }
  if ([theme isEqualToString:@"light"]) {
    return UIUserInterfaceStyleLight;
  }
  return UIUserInterfaceStyleUnspecified;
}

- (UIColor *)pickerBackgroundColor {
  return [UIColor systemBackgroundColor];
}

- (UIColor *)pickerTextColor {
  return [UIColor labelColor];
}

- (UIColor *)toolbarBackgroundColor {
  return [UIColor systemBackgroundColor];
}

- (UIColor *)toolbarTitleColor {
  return [UIColor labelColor];
}

- (UIColor *)toolbarActionColor {
  if ([self isDarkTheme]) {
    // Lighter brand purple for dark surfaces (same hue family).
    return [UIColor colorWithRed:179/255.0 green:157/255.0 blue:219/255.0 alpha:1.0];
  }

  return [UIColor colorWithRed:103/255.0 green:60/255.0 blue:144/255.0 alpha:1.0];
}

- (UIColor *)doneButtonTitleColor {
  if ([self isDarkTheme]) {
    // Light purple capsule: ink text keeps the contrast readable.
    return [UIColor colorWithRed:28/255.0 green:28/255.0 blue:30/255.0 alpha:1.0];
  }

  return [UIColor whiteColor];
}

@end