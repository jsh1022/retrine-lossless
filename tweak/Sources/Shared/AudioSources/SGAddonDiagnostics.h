#import <Foundation/Foundation.h>

// In-memory, sanitized preparation diagnostics. Safe to call from any thread.
void SGAddonDiagnostic(NSString *sourceID, NSString *stage, NSString *event, NSDictionary *details);
NSArray<NSDictionary *> *SGAddonDiagnosticEvents(void);
void SGAddonDiagnosticsNameSource(NSString *sourceID, NSString *name);
NSString *SGAddonDiagnosticsSourceName(NSString *sourceID);
void SGAddonDiagnosticsBindFile(NSString *path, NSString *sourceID);
NSString *SGAddonDiagnosticSourceForFile(NSString *path);
NSString *SGAddonDiagnosticsSafeText(NSString *text);
NSString *SGAddonDiagnosticsSafeSourceID(NSString *sourceID);
void SGShowAddonPreparationDetails(void);

// Scoped to one preparation worker. Restore the returned track when the work ends.
NSString *SGAddonDiagnosticSetTrack(NSString *track);
void SGAddonTrackDiagnostic(NSString *track, NSString *sourceID, NSString *stage, NSString *event, NSDictionary *details);
NSArray<NSDictionary *> *SGAddonDiagnosticEventsForTrack(NSString *track);
void SGAddonFileDiagnostic(NSString *path, NSString *stage, NSString *event, NSDictionary *details);
void SGShowCurrentAddonPreparation(void);
