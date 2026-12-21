#import <UIKit/UIKit.h>
#import "Settings/SGModPage.h"

// The Mod Settings home dashboard rows: a brand row, a hero card with the live counts and quick switches,
// a Quick access heading and two-column grids of up to two page cards per row. The rows carry no title or
// key, so search leaves them alone.
NSArray<SGModRow *> *SGModDashboardRows(NSArray<SGModRow *> *cards,
                                        SGModRow *lookRow,
                                        NSArray<SGModRow *> *(^allPages)(void),
                                        void (^openPage)(UIViewController *page));
