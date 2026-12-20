// Run on the iPhone, on the same MTLDevice exported by MoltenVK.
// These checks establish capabilities only, not successful game presentation.
#import <TargetConditionals.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#import <QuartzCore/CAMetalLayer.h>
#import <UIKit/UIKit.h>
struct GraphicsCapabilities {
    bool temporal = false;
    bool edr = false;
    bool interpolation = false;
    float headroom = 1;
    long maximum_refresh = 0;
};
GraphicsCapabilities CheckGraphics(id<MTLDevice> device, UIScreen* screen,
                                  CAMetalLayer* layer, bool fp16LinearSwapchain) {
    GraphicsCapabilities c{};
    if (!device || !screen || !layer) return c;
    if (@available(iOS 16.0, *)) {
        c.temporal = [MTLFXTemporalScalerDescriptor supportsDevice:device];
        c.edr = fp16LinearSwapchain && screen.potentialEDRHeadroom > 1;
        c.headroom = screen.currentEDRHeadroom;
        c.maximum_refresh = screen.maximumFramesPerSecond;
    }
#if defined(__IPHONE_OS_VERSION_MAX_ALLOWED) && __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
    if (@available(iOS 26.0, *))
        c.interpolation = [MTLFXFrameInterpolatorDescriptor supportsDevice:device];
#endif
    return c;
}
