// BHGroupSelectViewController.h - 群聊选择列表

#import <UIKit/UIKit.h>

@protocol BHGroupSelectDelegate <NSObject>
- (void)didSelectGroupChats:(NSArray<NSString *> *)selectedGroupNames;
@end

@interface BHGroupSelectViewController : UITableViewController
@property (nonatomic, weak) id<BHGroupSelectDelegate> delegate;
@end
