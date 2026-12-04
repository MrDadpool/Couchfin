// Couchfin patch (see COUCHFIN-PATCHES.md).

#import "MPVMirroringDisplayLayer.h"

@class MPVMirroringDisplayLayer;

/// Stands in for the layer's video renderer. mpv (`vo=avfoundation`) sends frames through
/// `sampleBufferRenderer`; this passes every message on to the real renderer and copies frames and
/// flushes to the mirror layer's renderer.
@interface MPVMirroringRendererProxy : NSProxy

- (instancetype)initWithRenderer:(AVSampleBufferVideoRenderer *)renderer owner:(MPVMirroringDisplayLayer *)owner;

@end

@implementation MPVMirroringDisplayLayer {
    MPVMirroringRendererProxy *_rendererProxy;
}

@synthesize mirror = _mirror;

- (void)setMirror:(AVSampleBufferDisplayLayer *)mirror {
    @synchronized (self) {
        _mirror = mirror;
    }
    mirror.controlTimebase = self.controlTimebase;
}

- (AVSampleBufferDisplayLayer *)mirror {
    @synchronized (self) {
        return _mirror;
    }
}

- (void)setControlTimebase:(CMTimebaseRef)controlTimebase {
    [super setControlTimebase:controlTimebase];
    self.mirror.controlTimebase = controlTimebase;
}

- (AVSampleBufferVideoRenderer *)sampleBufferRenderer {
    @synchronized (self) {
        if (!_rendererProxy) {
            _rendererProxy = [[MPVMirroringRendererProxy alloc] initWithRenderer:[super sampleBufferRenderer] owner:self];
        }
        return (AVSampleBufferVideoRenderer *)_rendererProxy;
    }
}

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// The older layer-level calls, in case an mpv build uses them.

- (void)enqueueSampleBuffer:(CMSampleBufferRef)sampleBuffer {
    [super enqueueSampleBuffer:sampleBuffer];
    [self.mirror.sampleBufferRenderer enqueueSampleBuffer:sampleBuffer];
}

- (void)flush {
    [super flush];
    [self.mirror.sampleBufferRenderer flush];
}

- (void)flushAndRemoveImage {
    [super flushAndRemoveImage];
    [self.mirror.sampleBufferRenderer flushWithRemovalOfDisplayedImage:YES completionHandler:nil];
}

#pragma clang diagnostic pop

@end

@implementation MPVMirroringRendererProxy {
    AVSampleBufferVideoRenderer *_renderer;
    __weak MPVMirroringDisplayLayer *_owner;
}

- (instancetype)initWithRenderer:(AVSampleBufferVideoRenderer *)renderer owner:(MPVMirroringDisplayLayer *)owner {
    _renderer = renderer;
    _owner = owner;
    return self;
}

- (AVSampleBufferVideoRenderer *)mirrorRenderer {
    return _owner.mirror.sampleBufferRenderer;
}

- (void)enqueueSampleBuffer:(CMSampleBufferRef)sampleBuffer {
    [_renderer enqueueSampleBuffer:sampleBuffer];
    [[self mirrorRenderer] enqueueSampleBuffer:sampleBuffer];
}

- (void)flush {
    [_renderer flush];
    [[self mirrorRenderer] flush];
}

- (void)flushWithRemovalOfDisplayedImage:(BOOL)removeDisplayedImage completionHandler:(void (^)(void))handler {
    [_renderer flushWithRemovalOfDisplayedImage:removeDisplayedImage completionHandler:handler];
    [[self mirrorRenderer] flushWithRemovalOfDisplayedImage:removeDisplayedImage completionHandler:nil];
}

// Everything else goes to the real renderer.

- (id)forwardingTargetForSelector:(SEL)selector {
    return _renderer;
}

- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    return [_renderer methodSignatureForSelector:selector];
}

- (void)forwardInvocation:(NSInvocation *)invocation {
    [invocation invokeWithTarget:_renderer];
}

- (BOOL)respondsToSelector:(SEL)selector {
    return [_renderer respondsToSelector:selector];
}

- (BOOL)isKindOfClass:(Class)aClass {
    return [_renderer isKindOfClass:aClass];
}

- (BOOL)conformsToProtocol:(Protocol *)aProtocol {
    return [_renderer conformsToProtocol:aProtocol];
}

@end
