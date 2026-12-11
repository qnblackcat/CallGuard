#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "CGPolicy.h"

@interface UIDateLabel : UILabel
@property (nonatomic, readonly) NSDate *date;
@property (nonatomic, readonly) BOOL forceTimeOnly;
- (void)invalidate;
@end

@interface CGClassicRecentsCell : UITableViewCell
@property (nonatomic, readonly) UIDateLabel *callerDateLabel;
@end

@interface MPRecentsTableViewCell : UITableViewCell
@end

@interface CGRecentsViewHelper : NSObject
@property (nonatomic, readonly) UIDateLabel *dateLabel;
@end

static char sOriginalLineCountKey;

static void CGConfigureRecentsTime(UIDateLabel *label) {
	if (!label) return;

	NSNumber *originalLineCount = objc_getAssociatedObject(label, &sOriginalLineCountKey);
	if (CGPhoneShowsRecentsTime()) {
		if (originalLineCount) return;
		objc_setAssociatedObject(label, &sOriginalLineCountKey, @(label.numberOfLines), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		label.numberOfLines = 2;
	} else {
		if (!originalLineCount) return;
		objc_setAssociatedObject(label, &sOriginalLineCountKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
		label.numberOfLines = originalLineCount.integerValue;
	}
	[label invalidate];
}

%group RecentsDateLabel

%hook UIDateLabel

- (NSString *)_dateString {
	NSString *dateText = %orig;
	if (!objc_getAssociatedObject(self, &sOriginalLineCountKey) || !dateText.length) return dateText;

	NSDate *date = self.date;
	// UIDateLabel already renders the time for calls from today.
	if (!date || self.forceTimeOnly || [NSCalendar.autoupdatingCurrentCalendar isDateInToday:date]) return dateText;

	NSString *timeText = [NSDateFormatter localizedStringFromDate:date dateStyle:NSDateFormatterNoStyle
	                                                    timeStyle:NSDateFormatterShortStyle];
	return [NSString stringWithFormat:@"%@\n%@", timeText, dateText];
}

%end
%end

%group ClassicRecentsTime

%hook CGClassicRecentsCell

- (void)setItem:(id)item {
	%orig;
	CGClassicRecentsCell *cell = (CGClassicRecentsCell *)self;
	CGConfigureRecentsTime(cell.callerDateLabel);
}

%end
%end

%group ModernRecentsTime

%hook MPRecentsTableViewCell

- (void)configureWithRecentsItem:(id)item recentCall:(id)call messageIndicatorViewModel:(id)viewModel {
	%orig;
	// The Swift-backed cell stores its date label in a view helper.
	CGRecentsViewHelper *helper = MSHookIvar<__unsafe_unretained CGRecentsViewHelper *>(self, "listItemViewHelper");
	if (class_respondsToSelector(object_getClass(helper), @selector(dateLabel))) {
		CGConfigureRecentsTime(helper.dateLabel);
	}
}

%end
%end

%ctor {
	if (![NSProcessInfo.processInfo.processName isEqualToString:@"MobilePhone"]) return;
	NSInteger version = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
	if (version < 15 || version > 17) return;

	Class dateLabel = %c(UIDateLabel);
	if (![dateLabel instancesRespondToSelector:@selector(_dateString)] ||
	    ![dateLabel instancesRespondToSelector:@selector(invalidate)]) return;
	%init(RecentsDateLabel);

	Class classicCell = version == 17 ? %c(MPLegacyRecentsTableViewCell) : %c(MPRecentsTableViewCell);
	if ([classicCell instancesRespondToSelector:@selector(setItem:)] &&
	    [classicCell instancesRespondToSelector:@selector(callerDateLabel)]) {
		%init(ClassicRecentsTime, CGClassicRecentsCell = classicCell);
	}

	Class modernCell = %c(MPRecentsTableViewCell);
	if (version == 17 && class_getInstanceVariable(modernCell, "listItemViewHelper") &&
	    [modernCell instancesRespondToSelector:@selector(configureWithRecentsItem:recentCall:messageIndicatorViewModel:)]) {
		%init(ModernRecentsTime);
	}
}
