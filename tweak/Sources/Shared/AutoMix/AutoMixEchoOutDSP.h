#import <Foundation/Foundation.h>

void SGAutoMixEchoOutDSPRegister(void);
void SGAutoMixEchoOutDSPArm(double secondsUntilEnd, double beatSeconds);
void SGAutoMixEchoOutDSPOnTrackSwitch(void);
void SGAutoMixEchoOutDSPDisarm(void);
void SGAutoMixEchoOutDSPCancelPending(void);
BOOL SGAutoMixEchoOutDSPIsTailing(void);
BOOL SGAutoMixEchoOutDSPIsArmed(void);
NSString *SGAutoMixEchoOutDSPStatus(void);
