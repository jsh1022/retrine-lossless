#import <Foundation/Foundation.h>

#define SGKeyLoadAhead @"spotifyglass.loadAhead"
@class SGModRow;
// Defined by Shared's settings composition, not Core.
SGModRow *SGLoadAheadRow(void);

typedef NS_ENUM(NSUInteger, SGOptionalWorkReason) {
    SGOptionalWorkAllowed,
    SGOptionalWorkLowPower,
    SGOptionalWorkHeat,
    SGOptionalWorkNoPath,
    SGOptionalWorkConstrained,
    SGOptionalWorkExpensive,
};

// Pure decision seam: callers/tests supply a coherent snapshot. Foreground lyrics allow expensive
// paths; background advance work and artwork do not. Unknown paths wait for the first update.
SGOptionalWorkReason SGOptionalWorkReasonForInputs(BOOL lowPower, NSProcessInfoThermalState thermal,
                                                  BOOL pathSatisfied, BOOL constrained, BOOL expensive,
                                                  BOOL allowsExpensive);

// Any queue. Only for advance work, never a current-track or visible-page request.
BOOL SGOptionalWorkMayRun(BOOL allowsExpensive);
<<<<<<< HEAD
=======
// Any queue. YES only after the path monitor has reported an unsatisfied path.
BOOL SGOptionalWorkPathKnownUnsatisfied(void);
extern NSNotificationName const SGOptionalWorkPathChanged;
>>>>>>> 85210b6fb039a6ea04e9445d83a56e1264d63ab3
