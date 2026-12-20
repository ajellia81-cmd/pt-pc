#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#import "pacing.h"

enum { W=320, H=180, Count=24 };
@interface PTView : UIView
@end
@implementation PTView
+ (Class)layerClass { return CAMetalLayer.class; }
@end

@interface PTProbe : UIViewController <CAMetalDisplayLinkDelegate>
@end
@implementation PTProbe {
    PTView *_surface;
    UILabel *_status;
    UISwitch *_switch;
    CAMetalDisplayLink *_link;
    id<MTLDevice> _gpu;
    id<MTLCommandQueue> _predict, _display;
    id<MTLFXFrameInterpolator> _fx;
    id<MTLTexture> _frames[Count], _motion[2], _depth, _ready;
    id<MTLRenderPipelineState> _blitter;
    PTPacer _pacer;
    BOOL _busy, _fault;
    uint64_t _readyId, _epoch;
    NSUInteger _realShown, _generatedShown, _renderInputs, _generatedDone, _modeRefresh, _displayInFlight;
    CFTimeInterval _start, _lastTarget, _rateAccumulator;
    NSUInteger _rateSamples;
}
- (id<MTLTexture>)texture:(MTLPixelFormat)format usage:(MTLTextureUsage)usage storage:(MTLStorageMode)storage {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:W height:H mipmapped:NO];
    d.usage=usage; d.storageMode=storage;
    return [_gpu newTextureWithDescriptor:d];
}
- (BOOL)setupTextures {
    MTLRegion region=MTLRegionMake2D(0,0,W,H);
    uint8_t rgba[W*H*4];
    for (unsigned n=0;n<Count;++n) {
        int left=30+4*(n<=12?n:24-n);
        for(int y=0;y<H;++y) for(int x=0;x<W;++x) {
            unsigned i=(unsigned)(y*W+x)*4;
            BOOL box=x>=left && x<left+44 && y>=52 && y<128;
            uint8_t c=(x/12+y/12)%2?42:65;
            rgba[i]=box ? 230 : c; rgba[i+1]=box ? 175 : c;
            rgba[i+2]=box ? 32 : c; rgba[i+3]=255;
        }
        _frames[n]=[self texture:MTLPixelFormatRGBA8Unorm usage:MTLTextureUsageShaderRead storage:MTLStorageModeShared];
        if (!_frames[n]) return NO;
        [_frames[n] replaceRegion:region mipmapLevel:0 withBytes:rgba bytesPerRow:W*4];
    }
    _depth=[self texture:MTLPixelFormatDepth32Float usage:MTLTextureUsageShaderRead|MTLTextureUsageRenderTarget storage:MTLStorageModePrivate];
    if (!_depth) return NO;
    MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
    pass.depthAttachment.texture=_depth;
    pass.depthAttachment.loadAction=MTLLoadActionClear;
    pass.depthAttachment.storeAction=MTLStoreActionStore;
    pass.depthAttachment.clearDepth=0.5;
    id<MTLCommandBuffer> initDepth=[_predict commandBuffer];
    if (!initDepth) return NO;
    id<MTLRenderCommandEncoder> clear=[initDepth renderCommandEncoderWithDescriptor:pass];
    if (!clear) return NO;
    [clear endEncoding]; [initDepth commit];
    for(unsigned dir=0;dir<2;++dir) {
        _motion[dir]=[self texture:MTLPixelFormatRG16Float usage:MTLTextureUsageShaderRead storage:MTLStorageModeShared];
        if (!_motion[dir]) return NO;
        uint16_t vectors[W*H*2];
        unsigned count=W*H*2;
        for(unsigned i=0;i<count;i+=2) {
            vectors[i]=dir?0x4400:0xc400; // +/-4 pixels (half float); synthetic uniform motion
            vectors[i+1]=0;
        }
        [_motion[dir] replaceRegion:region mipmapLevel:0 withBytes:vectors bytesPerRow:W*4];
    }
    return YES;
}
- (BOOL)setupBlit {
    NSString *code=@"#include <metal_stdlib>\nusing namespace metal;\nstruct V{ float4 p [[position]]; float2 uv; }; vertex V v(uint id [[vertex_id]]) { float2 uv=float2((id<<1)&2,id&2); V o; o.p=float4(2*uv.x-1,1-2*uv.y,0,1); o.uv=uv; return o; } fragment float4 f(V x [[stage_in]], texture2d<float> t [[texture(0)]]) { constexpr sampler s(filter::linear); return t.sample(s,x.uv); }";
    NSError *error=nil;
    id<MTLLibrary> lib=[_gpu newLibraryWithSource:code options:nil error:&error];
    if (!lib) { NSLog(@"Probe shaders: %@",error); return NO; }
    MTLRenderPipelineDescriptor *p=[MTLRenderPipelineDescriptor new];
    p.vertexFunction=[lib newFunctionWithName:@"v"]; p.fragmentFunction=[lib newFunctionWithName:@"f"];
    p.colorAttachments[0].pixelFormat=MTLPixelFormatBGRA8Unorm;
    _blitter=[_gpu newRenderPipelineStateWithDescriptor:p error:&error];
    if (!_blitter) NSLog(@"Probe pipeline: %@",error);
    return _blitter!=nil;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.blackColor;
    _surface=[PTView new]; _surface.frame=self.view.bounds;
    _surface.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_surface];
    _status=[[UILabel alloc] initWithFrame:CGRectMake(20,50,self.view.bounds.size.width-40,115)];
    _status.autoresizingMask=UIViewAutoresizingFlexibleWidth;
    _status.numberOfLines=0; _status.textColor=UIColor.whiteColor;
    _status.font=[UIFont monospacedSystemFontOfSize:13 weight:UIFontWeightMedium];
    _status.backgroundColor=[UIColor colorWithWhite:0 alpha:0.8];
    [self.view addSubview:_status];
    _switch=[[UISwitch alloc] initWithFrame:CGRectMake(20,168,60,40)];
    [self.view addSubview:_switch]; _switch.enabled=NO;
    [_switch addTarget:self action:@selector(toggle) forControlEvents:UIControlEventValueChanged];
    _gpu=MTLCreateSystemDefaultDevice();
    if (!_gpu) { _status.text=@"Metal device unavailable"; return; }
    _predict=[_gpu newCommandQueue]; _display=[_gpu newCommandQueue];
    if (!_predict || !_display || ![self setupTextures] || ![self setupBlit]) { _status.text=@"Metal probe setup failed"; return; }
    if (@available(iOS 26.0,*)) {
        if ([MTLFXFrameInterpolatorDescriptor supportsDevice:_gpu]) {
            MTLFXFrameInterpolatorDescriptor *d=[MTLFXFrameInterpolatorDescriptor new];
            d.inputWidth=W; d.inputHeight=H; d.outputWidth=W; d.outputHeight=H;
            d.colorTextureFormat=MTLPixelFormatRGBA8Unorm; d.outputTextureFormat=MTLPixelFormatRGBA8Unorm;
            d.depthTextureFormat=MTLPixelFormatDepth32Float; d.motionTextureFormat=MTLPixelFormatRG16Float;
            _fx=[d newFrameInterpolatorWithDevice:_gpu];
        }
    }
    _status.text=_fx ? @"Frame generation supported: off" : @"Frame generation unavailable on this GPU/configuration";
    _switch.enabled=_fx!=nil;
    CAMetalLayer *layer=(CAMetalLayer *)_surface.layer;
    layer.device=_gpu; layer.pixelFormat=MTLPixelFormatBGRA8Unorm;
    _link=[[CAMetalDisplayLink alloc] initWithMetalLayer:layer];
    _link.delegate=self; _link.preferredFrameLatency=1;
    NSInteger maxHz=self.view.window.windowScene.screen.maximumFramesPerSecond;
    if(maxHz==0) maxHz=UIScreen.mainScreen.maximumFramesPerSecond;
    _modeRefresh=(NSUInteger)maxHz;
    _link.preferredFrameRateRange=CAFrameRateRangeMake(60, (float)MAX(60,maxHz), (float)MAX(60,maxHz));
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(suspend) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resume) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat scale=self.view.window.windowScene.screen.scale;
    if(scale<=0) scale=UIScreen.mainScreen.scale;
    ((CAMetalLayer *)_surface.layer).drawableSize=CGSizeMake(_surface.bounds.size.width*scale,_surface.bounds.size.height*scale);
}
- (void)toggle {
    ++_epoch; _ready=nil; _readyId=0; _pacer=(PTPacer){0};
    _realShown=0; _generatedShown=0; _renderInputs=0; _generatedDone=0; _start=0;
    _rateAccumulator=0; _lastTarget=0; _rateSamples=0;
}
- (void)suspend { _link.paused=YES; [self toggle]; }
- (void)resume { _link.paused=NO; }
- (void)generate:(uint64_t)next {
    if (!_switch.on || !_fx || _busy || _ready || _fault || _modeRefresh<90) return;
    if (@available(iOS 26.0,*)) {
        id<MTLTexture> out=[self texture:MTLPixelFormatRGBA8Unorm usage:MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite storage:MTLStorageModePrivate];
        id<MTLCommandBuffer> command=[_predict commandBuffer];
        if (!command || !out) return;
        _busy=YES;
        unsigned n=(unsigned)(next%Count);
        _fx.prevColorTexture=_frames[(next-1)%Count];
        _fx.colorTexture=_frames[n]; _fx.outputTexture=out;
        _fx.depthTexture=_depth; _fx.motionTexture=_motion[n>12 || n==0];
        _fx.motionVectorScaleX=1; _fx.motionVectorScaleY=1;
        _fx.deltaTime=1.f/60.f; _fx.nearPlane=0.05f; _fx.farPlane=100.f;
        _fx.aspectRatio=(float)W/H; _fx.fieldOfView=65;
        _fx.shouldResetHistory=(next==2 || n==0 || n==12);
        [_fx encodeToCommandBuffer:command];
        uint64_t epoch=_epoch;
        [command addCompletedHandler:^(id<MTLCommandBuffer> cb) {
            BOOL ok=cb.status==MTLCommandBufferStatusCompleted;
            if(!ok) NSLog(@"Probe interpolation error %@",cb.error);
            dispatch_async(dispatch_get_main_queue(),^{
                self->_busy=NO;
                if(!ok) {
                    self->_fault=YES; [self->_switch setOn:NO animated:NO]; self->_switch.enabled=NO;
                } else if(epoch==self->_epoch) {
                    ++self->_generatedDone;
                    if(next>self->_pacer.real) { self->_ready=out; self->_readyId=next; }
                }
            });
        }];
        [command commit];
    }
}
- (void)metalDisplayLink:(CAMetalDisplayLink *)link needsUpdate:(CAMetalDisplayLinkUpdate *)update {
    (void)link;
    CFTimeInterval now=CACurrentMediaTime(), target=update.targetPresentationTimestamp;
    if(!_start) _start=now;
    if(_lastTarget && target>_lastTarget && target-_lastTarget<0.1) {
        _rateAccumulator+=target-_lastTarget; ++_rateSamples;
    }
    _lastTarget=target;
    BOOL on=_switch.on && !_fault && _modeRefresh>=90;
    const BOOL highCadence=_modeRefresh>=90 && (_rateSamples<10 || _rateAccumulator/_rateSamples<=0.0125);
    const BOOL cadenceOk=on && highCadence;
    // At 120 Hz, reserve alternate slots even with interpolation off. At 60 Hz,
    // every slot is a real frame. Precomputed inputs test timing, not game speed.
    uint64_t next=_pacer.real+1;
    if (!highCadence) _pacer.tick&=~(uint64_t)1;
    const BOOL beforeDeadline=update.targetTimestamp>now+0.001;
    if (_displayInFlight>=2 || !update.drawable) return;
    PTFrameKind kind=PTNext(&_pacer,next,cadenceOk?_readyId:0,beforeDeadline);
    id<MTLTexture> src=nil;
    if(kind==PTReal) {
        src=_frames[_pacer.real%Count]; ++_renderInputs;
        if(_readyId<=_pacer.real) { _ready=nil; _readyId=0; }
        if(cadenceOk) [self generate:_pacer.real+1];
    } else if(kind==PTGenerated) {
        src=_ready; _ready=nil; _readyId=0;
    }
    if(!src) return;
    id<CAMetalDrawable> drawable=update.drawable;
    id<MTLCommandBuffer> command=[_display commandBuffer];
    if (!command) return;
    MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture=drawable.texture;
    pass.colorAttachments[0].loadAction=MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction=MTLStoreActionStore;
    id<MTLRenderCommandEncoder> enc=[command renderCommandEncoderWithDescriptor:pass];
    if (!enc) return;
    [enc setRenderPipelineState:_blitter]; [enc setFragmentTexture:src atIndex:0];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3]; [enc endEncoding];
    ++_displayInFlight; uint64_t epoch=_epoch;
    [command addCompletedHandler:^(id<MTLCommandBuffer> cb) {
        (void)cb; dispatch_async(dispatch_get_main_queue(),^{ --self->_displayInFlight; });
    }];
    [drawable addPresentedHandler:^(id<MTLDrawable> d) {
        if (d.presentedTime<=0) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if(self->_epoch!=epoch) return;
            if(kind==PTReal) ++self->_realShown; else ++self->_generatedShown;
        });
    }];
    // The display link owns the presentation timestamp. Explicitly timing its
    // drawable raises an assertion; use the command buffer's untimed present.
    [command presentDrawable:drawable];
    [command commit];
    if(now-_start>=1) {
        double t=now-_start;
        NSString *mode=_fault ? @"MetalFX error" : !_fx ? @"MetalFX unavailable" : !_switch.on ? @"MetalFX off" : !cadenceOk ? @"MetalFX paused: refresh too low" : @"MetalFX on";
        _status.text=[NSString stringWithFormat:@"%@ · screen max %lu Hz\nInput %.0f/s · generated GPU %.0f/s\nActual present: real %.0f/s · generated %.0f/s",mode,(unsigned long)_modeRefresh,_renderInputs/t,_generatedDone/t,_realShown/t,_generatedShown/t];
        _start=now; _renderInputs=0; _generatedDone=0; _realShown=0; _generatedShown=0;
        _rateAccumulator=0; _rateSamples=0;
    }
}
@end

@interface PTApp : UIResponder <UIApplicationDelegate>
@property(nonatomic,strong) UIWindow *window;
@end
@implementation PTApp
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    (void)application; (void)options;
    self.window=[[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController=[PTProbe new]; [self.window makeKeyAndVisible]; return YES;
}
@end
int main(int argc,char **argv) { @autoreleasepool { return UIApplicationMain(argc,argv,nil,NSStringFromClass(PTApp.class)); } }
