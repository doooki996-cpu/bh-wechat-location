// BHMiyouListViewController.h - 密友/密群列表管理页面 (1:1 还原原版 push 导航)

#import <UIKit/UIKit.h>

@interface BHMiyouListViewController : UITableViewController
@property (nonatomic, assign) BOOL isGroup; // NO: 密友列表, YES: 密群列表
@end

