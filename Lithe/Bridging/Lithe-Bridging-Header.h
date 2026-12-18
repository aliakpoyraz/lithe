//
//  Lithe-Bridging-Header.h
//
//  Private/undocumented C declarations Lithe relies on.
//
//  Three groups:
//    1. IOAVService  — the Apple Silicon path for DDC/CI I2C traffic. There is no
//       public replacement; IOFramebuffer's I2C interface only exists on Intel.
//    2. CGSConfigureDisplayMode — SkyLight's mode setter, used only as a fallback
//       when CGConfigureDisplayWithDisplayMode refuses a mode that clearly exists.
//    3. CGVirtualDisplay — virtual displays, for HiDPI on panels macOS gives
//       none (VirtualDisplayService).
//
//  Everything else in Lithe uses public CoreGraphics / IOKit API.
//

#ifndef Lithe_Bridging_Header_h
#define Lithe_Bridging_Header_h

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <IOKit/IOKitLib.h>

#pragma mark - IOAVService (Apple Silicon DDC/CI)

typedef void *IOAVServiceRef;

/// Wraps a DCPAVServiceProxy IORegistry node so I2C can be spoken over it.
extern IOAVServiceRef IOAVServiceCreateWithService(CFAllocatorRef allocator,
                                                   io_service_t service);

extern IOReturn IOAVServiceReadI2C(IOAVServiceRef service,
                                   uint32_t chipAddress,
                                   uint32_t offset,
                                   void *outputBuffer,
                                   uint32_t outputBufferSize);

extern IOReturn IOAVServiceWriteI2C(IOAVServiceRef service,
                                    uint32_t chipAddress,
                                    uint32_t dataAddress,
                                    void *inputBuffer,
                                    uint32_t inputBufferSize);

#pragma mark - SkyLight display modes

/// Sets a display mode by raw IODisplayModeID — the only way to select a mode
/// CoreGraphics refuses to list.
///
/// The first parameter is a live `CGDisplayConfigRef` from
/// `CGBeginDisplayConfiguration`, NOT a CGS connection ID. Passing a connection
/// ID here segfaults inside SkyLight, which dereferences it as the config object.
extern CGError CGSConfigureDisplayMode(CGDisplayConfigRef config,
                                       CGDirectDisplayID display,
                                       int32_t modeNumber);

/// Number of modes in SkyLight's own list, which is a superset of the one
/// CGDisplayCopyAllDisplayModes returns. On a clamshell MacBook the difference
/// includes the HiDPI modes, so this is not an optimisation — it is the only
/// route to a Retina desktop with the lid shut.
extern CGError CGSGetNumberOfDisplayModes(CGDirectDisplayID display,
                                          int32_t *count);

/// Fills a CGSDisplayModeDescription for one mode. `length` must be the exact
/// struct size (0xD4 on macOS 11 through 26) or the call fails.
extern CGError CGSGetDisplayModeDescriptionOfLength(CGDirectDisplayID display,
                                                    int32_t index,
                                                    void *description,
                                                    int32_t length);

#pragma mark - CGVirtualDisplay (virtual HiDPI display)

// The private CoreGraphics classes behind AirPlay and Sidecar displays. They
// are exported (the SDK's CoreGraphics.tbd lists them under objc-classes).
// Weakly imported: if a future macOS drops them the app still launches and
// `VirtualDisplayService.isAvailable` turns the feature off, instead of dyld
// refusing to load Lithe at all. Declared from the runtime's own method list;
// the shape has held since macOS 11. Only what Lithe uses is declared.

NS_ASSUME_NONNULL_BEGIN

@class CGVirtualDisplay;

__attribute__((weak_import))
@interface CGVirtualDisplayDescriptor : NSObject
@property (nonatomic, strong, nullable) NSString *name;
/// Upper bound for every mode's pixel size, the HiDPI backing store included.
@property (nonatomic) uint32_t maxPixelsWide;
@property (nonatomic) uint32_t maxPixelsHigh;
/// Physical size; decides the DPI macOS believes the display has.
@property (nonatomic) CGSize sizeInMillimeters;
/// Together these make the display's UUID, so keeping them stable keeps the
/// arrangement macOS remembers for it.
@property (nonatomic) uint32_t vendorID;
@property (nonatomic) uint32_t productID;
@property (nonatomic) uint32_t serialNum;
/// CIE xy chromaticities for the synthesised colour profile.
@property (nonatomic) CGPoint redPrimary;
@property (nonatomic) CGPoint greenPrimary;
@property (nonatomic) CGPoint bluePrimary;
@property (nonatomic) CGPoint whitePoint;
/// Called on the dispatch queue when the window server ends the display.
@property (nonatomic, copy, nullable) void (^terminationHandler)(id _Nullable reason, CGVirtualDisplay *display);
- (void)setDispatchQueue:(dispatch_queue_t)queue;
@end

__attribute__((weak_import))
@interface CGVirtualDisplayMode : NSObject
@property (nonatomic, readonly) uint32_t width;
@property (nonatomic, readonly) uint32_t height;
@property (nonatomic, readonly) double refreshRate;
- (instancetype)initWithWidth:(uint32_t)width
                       height:(uint32_t)height
                  refreshRate:(double)refreshRate;
@end

__attribute__((weak_import))
@interface CGVirtualDisplaySettings : NSObject
@property (nonatomic, strong) NSArray<CGVirtualDisplayMode *> *modes;
/// 1 makes every mode also available as a 2× scaled mode.
@property (nonatomic) uint32_t hiDPI;
@end

/// The display exists for exactly as long as this object does.
__attribute__((weak_import))
@interface CGVirtualDisplay : NSObject
@property (nonatomic, readonly) CGDirectDisplayID displayID;
- (nullable instancetype)initWithDescriptor:(CGVirtualDisplayDescriptor *)descriptor;
- (BOOL)applySettings:(CGVirtualDisplaySettings *)settings NS_SWIFT_NAME(applySettings(_:));
@end

NS_ASSUME_NONNULL_END

#endif /* Lithe_Bridging_Header_h */
