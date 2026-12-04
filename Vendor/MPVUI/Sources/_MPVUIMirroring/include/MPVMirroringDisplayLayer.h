// Couchfin patch (see COUCHFIN-PATCHES.md).

#import <AVFoundation/AVFoundation.h>

NS_ASSUME_NONNULL_BEGIN

/// The display layer handed to mpv (`vo=avfoundation`). Every frame mpv enqueues, and every timebase
/// and flush it sets, is passed on to an optional mirror layer, so a second copy of the picture stays
/// frame-locked with the original and is composited by the hardware like it.
///
/// Objective-C because mpv calls the layer from its own video thread, which AVFoundation allows.
@interface MPVMirroringDisplayLayer : AVSampleBufferDisplayLayer

/// Set from any thread. Picks up the current timebase; shows frames from the next one mpv sends.
@property (atomic, strong, nullable) AVSampleBufferDisplayLayer *mirror;

@end

NS_ASSUME_NONNULL_END
