#!/bin/sh
# Only the OS boundary is forced; every caller, including the launch-mode owner, sees it.
sed '/^BOOL SGRedesignAvailable(void) {$/a\
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"harness.below26"]) return NO;
' "$1/Core/SGUIMode.m"
