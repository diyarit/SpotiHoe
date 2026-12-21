#pragma once
#import <Foundation/Foundation.h>
__attribute__((visibility("default"))) void SAPRefreshDownloadCompatibility(void (^completion)(NSDictionary *));
NSDictionary *SAPDownloadCompatibilityReport(void);
// A fresh complete read permits an experiment, never guarantees downloading.
NSString *SAPModeChangeBlockReason(NSDictionary *report);
__attribute__((visibility("default"))) NSString *SAPDownloadCompatibilityText(NSDictionary *report);
