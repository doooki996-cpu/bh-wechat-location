// BHFriendSelectViewController.h - plugin-owned contact picker

#import <UIKit/UIKit.h>

@protocol BHFriendSelectDelegate <NSObject>
- (void)didSelectContacts:(NSArray<NSString *> *)selectedUserNames isGroup:(BOOL)isGroup;
@end

@interface BHFriendSelectViewController : UIViewController
@property (nonatomic, weak) id<BHFriendSelectDelegate> delegate;
@property (nonatomic, assign) BOOL isGroup;
@property (nonatomic, strong) NSDictionary *selectedContacts;

- (NSString *)displayNameForContact:(id)contact;
- (UIImage *)avatarForUserName:(NSString *)u;
- (void)updateDoneTitle;
- (void)refreshSelectedBar;
- (id)contactForUserName:(NSString *)u;
- (void)removeSelectedUserName:(NSString *)u;
@end
