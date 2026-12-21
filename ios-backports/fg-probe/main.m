#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#include <math.h>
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
    UISegmentedControl *_mode, *_latency, *_path;
    NSMutableString *_trace;
    uint64_t _callback;
    NSUInteger _submittedReal, _submittedGenerated, _noTimestamp;
    CFTimeInterval _lastCallback, _slotOrigin;
    int64_t _lastRealCycle;
    CAMetalDisplayLink *_link;
    id<MTLDevice> _gpu;
    id<MTLCommandQueue> _predict, _display;
    id<MTLFXFrameInterpolator> _fx;
    id<MTLTexture> _frames[Count], _midpoints[Count], _motion[Count], _depth, _ready;
    id<MTLRenderPipelineState> _blitter;
    PTPacer _pacer;
    BOOL _busy, _fault;
    uint64_t _readyId, _epoch;
    NSUInteger _realShown, _generatedShown, _generatedDone, _modeRefresh, _displayInFlight;
    CFTimeInterval _start, _lastTarget, _rateAccumulator;
    NSUInteger _rateSamples;
}
- (id<MTLTexture>)texture:(MTLPixelFormat)format usage:(MTLTextureUsage)usage storage:(MTLStorageMode)storage {
    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format width:W height:H mipmapped:NO];
    d.usage=usage; d.storageMode=storage;
    return [_gpu newTextureWithDescriptor:d];
}
static int PTLeft(unsigned n) { return 30+4*(int)(n<=12?n:24-n); }
static BOOL PTBox(int x,int y,int left) { return x>=left && x<left+44 && y>=52 && y<128; }
- (id<MTLTexture>)colorAt:(int)left {
    uint8_t rgba[W*H*4];
    for(int y=0;y<H;++y) for(int x=0;x<W;++x) {
        unsigned i=(unsigned)(y*W+x)*4;
        BOOL box=PTBox(x,y,left);
        uint8_t c=(x/12+y/12)%2?42:65;
        rgba[i]=box ? 230 : c; rgba[i+1]=box ? 175 : c;
        rgba[i+2]=box ? 32 : c; rgba[i+3]=255;
    }
    id<MTLTexture> t=[self texture:MTLPixelFormatRGBA8Unorm usage:MTLTextureUsageShaderRead storage:MTLStorageModeShared];
    if(!t) return nil;
    [t replaceRegion:MTLRegionMake2D(0,0,W,H) mipmapLevel:0 withBytes:rgba bytesPerRow:W*4];
    return t;
}
- (BOOL)setupTextures {
    MTLRegion region=MTLRegionMake2D(0,0,W,H);
    for(unsigned n=0;n<Count;++n) {
        int current=PTLeft(n), previous=PTLeft((n+Count-1)%Count);
        _frames[n]=[self colorAt:current];
        _midpoints[n]=[self colorAt:(current+previous)/2];
        _motion[n]=[self texture:MTLPixelFormatRG16Float usage:MTLTextureUsageShaderRead storage:MTLStorageModeShared];
        if (!_frames[n] || !_midpoints[n] || !_motion[n]) return NO;
        uint16_t vectors[W*H*2]={0};
        for(int y=52;y<128;++y) for(int x=current;x<current+44;++x)
            vectors[(y*W+x)*2]=(previous>current ? 0x4400 : 0xc400); // current -> previous; background stays zero
        [_motion[n] replaceRegion:region mipmapLevel:0 withBytes:vectors bytesPerRow:W*4];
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
    _trace=[NSMutableString string];
    _mode=[[UISegmentedControl alloc] initWithItems:@[@"Off",@"Precomputed",@"MetalFX",@"Raw 60"]];
    _mode.frame=CGRectMake(20,168,344,36);
    _mode.backgroundColor=UIColor.systemGray5Color;
    _mode.selectedSegmentIndex=0;
    [self.view addSubview:_mode];
    [_mode setEnabled:NO forSegmentAtIndex:2];
    [_mode addTarget:self action:@selector(toggle) forControlEvents:UIControlEventValueChanged];
    UIButton *share=[UIButton buttonWithType:UIButtonTypeSystem];
    share.frame=CGRectMake(239,211,125,36);
    share.backgroundColor=UIColor.systemGray5Color;
    [share setTitle:@"Share trace" forState:UIControlStateNormal];
    [share addTarget:self action:@selector(shareTrace:) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:share];
    _latency=[[UISegmentedControl alloc] initWithItems:@[@"Latency 1",@"Latency 2"]];
    _latency.frame=CGRectMake(20,211,211,36);
    _latency.backgroundColor=UIColor.systemGray5Color;
    _latency.selectedSegmentIndex=0;
    [self.view addSubview:_latency];
    [_latency addTarget:self action:@selector(toggle) forControlEvents:UIControlEventValueChanged];
    _path=[[UISegmentedControl alloc] initWithItems:@[@"100%",@"83%",@"67%",@"50%",@"33%",@"17%"]];
    _path.frame=CGRectMake(20,254,344,36);
    _path.backgroundColor=UIColor.systemGray5Color;
    _path.selectedSegmentIndex=0;
    [self.view addSubview:_path];
    [_path addTarget:self action:@selector(toggle) forControlEvents:UIControlEventValueChanged];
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
    [_mode setEnabled:_fx!=nil forSegmentAtIndex:2];
    CAMetalLayer *layer=(CAMetalLayer *)_surface.layer;
    layer.device=_gpu; layer.pixelFormat=MTLPixelFormatBGRA8Unorm;
    layer.maximumDrawableCount=3;
    _link=[[CAMetalDisplayLink alloc] initWithMetalLayer:layer];
    _link.delegate=self; _link.preferredFrameLatency=1;
    NSInteger maxHz=self.view.window.windowScene.screen.maximumFramesPerSecond;
    if(maxHz==0) maxHz=UIScreen.mainScreen.maximumFramesPerSecond;
    _modeRefresh=(NSUInteger)maxHz;
    _link.preferredFrameRateRange=CAFrameRateRangeMake(30, 60, 60);
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(suspend) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resume) name:UIApplicationDidBecomeActiveNotification object:nil];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat scale=self.view.window.windowScene.screen.scale;
    if(scale<=0) scale=UIScreen.mainScreen.scale;
    // Fractions of native drawable size. Never change the internal test image.
    static const CGFloat ratios[]={1.,5./6.,2./3.,1./2.,1./3.,1./6.};
    NSInteger preset=_path.selectedSegmentIndex;
    if(preset>=0 && preset<(NSInteger)(sizeof(ratios)/sizeof(ratios[0]))) scale*=ratios[preset];
    CAMetalLayer *layer=(CAMetalLayer *)_surface.layer;
    CGSize px=CGSizeMake(ceil(_surface.bounds.size.width*scale),ceil(_surface.bounds.size.height*scale));
    if(px.width>0 && px.height>0 && !CGSizeEqualToSize(layer.drawableSize,px)) layer.drawableSize=px;
}
- (void)record:(NSString *)event frame:(uint64_t)frame at:(CFTimeInterval)time extra:(NSString *)extra {
    if (_trace.length>8000000) {
        NSRange newline=[_trace rangeOfString:@"\n" options:0 range:NSMakeRange(500000,_trace.length-500000)];
        if(newline.location!=NSNotFound) [_trace deleteCharactersInRange:NSMakeRange(0,NSMaxRange(newline))];
    }
    [_trace appendFormat:@"%.6f,%llu,%ld,%llu,%llu,%@,%@\n",time,(unsigned long long)_epoch,
        (long)_mode.selectedSegmentIndex,(unsigned long long)_callback,(unsigned long long)frame,event,extra?:@""];
}
- (void)shareTrace:(UIButton *)sender {
    NSString *csv=[@"time,epoch,mode,callback,frame,event,detail\n" stringByAppendingString:_trace];
    NSURL *url=[NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"PT-Frame-Trace.csv"]];
    if (![csv writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:NULL]) return;
    UIActivityViewController *vc=[[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    vc.popoverPresentationController.sourceView=sender;
    [self presentViewController:vc animated:YES completion:nil];
}
- (void)toggle {
    ++_epoch; _slotOrigin=0; _lastRealCycle=-1; _ready=nil; _readyId=0; _pacer=(PTPacer){0};
    _realShown=0; _generatedShown=0; _generatedDone=0; _start=0;
    _rateAccumulator=0; _lastTarget=0; _lastCallback=0; _rateSamples=0;
    _submittedReal=0; _submittedGenerated=0; _noTimestamp=0;
    _link.preferredFrameLatency=_latency.selectedSegmentIndex==1 ? 2 : 1;
    [self.view setNeedsLayout];
    [self.view layoutIfNeeded];
    CGSize px=((CAMetalLayer *)_surface.layer).drawableSize;
    [self record:@"reset" frame:0 at:CACurrentMediaTime() extra:
        [NSString stringWithFormat:@"latency=%.1f size_preset=%ld size=%.0fx%.0f",
        (double)_link.preferredFrameLatency,(long)_path.selectedSegmentIndex,px.width,px.height]];
}
- (void)suspend { _link.paused=YES; [self toggle]; }
- (void)resume { _link.paused=NO; }
- (void)generate:(uint64_t)next {
    if (_mode.selectedSegmentIndex!=2 || !_fx || _fault) return;
    if (_busy || _ready) {
        [self record:@"generation_skip" frame:next at:CACurrentMediaTime() extra:_busy?@"gpu_busy":@"ready_pending"];
        return;
    }
    if (@available(iOS 26.0,*)) {
        id<MTLTexture> out=[self texture:MTLPixelFormatRGBA8Unorm usage:MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite storage:MTLStorageModePrivate];
        id<MTLCommandBuffer> command=[_predict commandBuffer];
        if (!command || !out) {
            [self record:@"generation_skip" frame:next at:CACurrentMediaTime() extra:@"allocation"];
            return;
        }
        _busy=YES;
        unsigned n=(unsigned)(next%Count);
        _fx.prevColorTexture=_frames[(next-1)%Count];
        _fx.colorTexture=_frames[n]; _fx.outputTexture=out;
        _fx.depthTexture=_depth; _fx.motionTexture=_motion[n];
        _fx.motionVectorScaleX=1; _fx.motionVectorScaleY=1;
        _fx.deltaTime=1.f/30.f; _fx.nearPlane=0.05f; _fx.farPlane=100.f;
        _fx.aspectRatio=(float)W/H; _fx.fieldOfView=65;
        _fx.shouldResetHistory=(next==2 || n==0 || n==12);
        [_fx encodeToCommandBuffer:command];
        uint64_t epoch=_epoch;
        [command addCompletedHandler:^(id<MTLCommandBuffer> cb) {
            BOOL ok=cb.status==MTLCommandBufferStatusCompleted;
            CFTimeInterval done=cb.GPUEndTime;
            if(done<=0) done=CACurrentMediaTime();
            if(!ok) NSLog(@"Probe interpolation error %@",cb.error);
            dispatch_async(dispatch_get_main_queue(),^{
                self->_busy=NO;
                if(epoch!=self->_epoch) return;
                CFTimeInterval ready=CACurrentMediaTime();
                [self record:@"gpu_complete" frame:next at:done extra:ok?@"ok":@"error"];
                if(!ok) {
                    self->_fault=YES;
                    [self->_mode setEnabled:NO forSegmentAtIndex:2];
                } else {
                    ++self->_generatedDone;
                    BOOL usable=next>self->_pacer.real && next==self->_pacer.pending;
                    [self record:@"main_ready" frame:next at:ready extra:usable?@"queued":@"stale"];
                    if(usable) { self->_ready=out; self->_readyId=next; }
                }
            });
        }];
        [self record:@"gpu_submit" frame:next at:CACurrentMediaTime() extra:nil];
        [command commit];
    }
}
- (void)metalDisplayLink:(CAMetalDisplayLink *)link needsUpdate:(CAMetalDisplayLinkUpdate *)update {
    (void)link;
    CFTimeInterval now=CACurrentMediaTime(), target=update.targetPresentationTimestamp;
    ++_callback;
    [self record:@"callback" frame:_pacer.real+1 at:now extra:
        [NSString stringWithFormat:@"delta_ms=%.3f deadline=%.6f target=%.6f",
        _lastCallback?(now-_lastCallback)*1000:0.,update.targetTimestamp,target]];
    _lastCallback=now;
    if(!_start) _start=now;
    if(_lastTarget && target>_lastTarget && target-_lastTarget<0.1) {
        CFTimeInterval dt=target-_lastTarget;
        _rateAccumulator=_rateSamples?0.85*_rateAccumulator+0.15*dt:dt;
        ++_rateSamples;
    }
    _lastTarget=target;
    const BOOL raw=_mode.selectedSegmentIndex==3;
    const BOOL on=_mode.selectedSegmentIndex==1 || (_mode.selectedSegmentIndex==2 && !_fault);
    // Source frames are scheduled at 30 Hz independently of display callback rate.
    // The deadline for a cycle's optional midpoint never delays its next real frame.
    CFTimeInterval clock=target>0 ? target : now;
    if(_slotOrigin==0) { _slotOrigin=clock; _lastRealCycle=-1; }
    double elapsed=MAX(0.0,clock-_slotOrigin);
    int64_t slot=(int64_t)llround(elapsed*60.0);
    int64_t cycle=slot/2;
    BOOL dueReal=raw || cycle>_lastRealCycle;
    BOOL dueMid=!raw && !dueReal && (slot&1) && (_pacer.tick&1);
    uint64_t next=_pacer.real+1;
    if(!dueReal && !dueMid) {
        [self record:@"skip" frame:next at:now extra:@"between_slots"];
        return;
    }
    BOOL beforeDeadline=CACurrentMediaTime()<update.targetTimestamp;
    id<CAMetalDrawable> drawable=update.drawable;
    if(_displayInFlight>=2 || !drawable) {
        [self record:@"skip" frame:next at:now extra:drawable?@"display_busy":@"no_drawable"];
        return;
    }
    PTPacer proposed=_pacer;
    if(dueReal) proposed.tick&=~(uint64_t)1;
    uint64_t candidate=on && dueMid?(_mode.selectedSegmentIndex==1?next:_readyId):0;
    PTFrameKind kind=PTNext(&proposed,next,candidate,beforeDeadline);
    if(kind==PTSkip) {
        _pacer=proposed;
        [self record:@"skip" frame:next at:now extra:!on?@"off_slot":!beforeDeadline?@"deadline":@"not_ready"];
        return;
    }
    uint64_t rawIndex=proposed.real;
    id<MTLTexture> rawSource=(rawIndex&1)?_midpoints[((rawIndex+1)/2)%Count]:_frames[(rawIndex/2)%Count];
    id<MTLTexture> src=kind==PTReal?(raw?rawSource:_frames[proposed.real%Count]):
        (_mode.selectedSegmentIndex==1?_midpoints[next%Count]:_ready);
    if(src) {
        id<MTLCommandBuffer> command=[_display commandBuffer];
        MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture=drawable.texture;
        pass.colorAttachments[0].loadAction=MTLLoadActionDontCare;
        pass.colorAttachments[0].storeAction=MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc=[command renderCommandEncoderWithDescriptor:pass];
        if(!enc) {
            [self record:@"skip" frame:next at:CACurrentMediaTime() extra:@"encoder"];
            return;
        }
        [enc setRenderPipelineState:_blitter]; [enc setFragmentTexture:src atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3]; [enc endEncoding];
        if(kind==PTGenerated && CACurrentMediaTime()>=update.targetTimestamp) {
            _pacer=proposed;
            [self record:@"skip" frame:next at:CACurrentMediaTime() extra:@"deadline_after_encode"];
            return;
        }
        _pacer=proposed;
        if(kind==PTReal) {
            _lastRealCycle=cycle;
            ++_submittedReal;
            if(_readyId<=_pacer.real) { _ready=nil; _readyId=0; }
        } else if(kind==PTGenerated) {
            ++_submittedGenerated;
            _ready=nil; _readyId=0;
        }
        ++_displayInFlight;
        uint64_t epoch=_epoch, sequence=_callback, frame=next;
        NSString *type=kind==PTReal?@"real":@"midpoint";
        NSString *detail=[NSString stringWithFormat:@"%@ slot=%llu",type,(unsigned long long)sequence];
        [command addScheduledHandler:^(id<MTLCommandBuffer> cb) {
            (void)cb;
            CFTimeInterval t=CACurrentMediaTime();
            dispatch_async(dispatch_get_main_queue(),^{
                if(self->_epoch==epoch) [self record:@"draw_scheduled" frame:frame at:t extra:detail];
            });
        }];
        [command addCompletedHandler:^(id<MTLCommandBuffer> cb) {
            BOOL ok=cb.status==MTLCommandBufferStatusCompleted;
            CFTimeInterval t=CACurrentMediaTime();
            dispatch_async(dispatch_get_main_queue(),^{
                --self->_displayInFlight;
                if(self->_epoch==epoch) [self record:ok?@"draw_gpu_done":@"draw_gpu_error" frame:frame at:t extra:detail];
            });
        }];
        [drawable addPresentedHandler:^(id<MTLDrawable> d) {
            CFTimeInterval shown=d.presentedTime, callbackTime=CACurrentMediaTime();
            dispatch_async(dispatch_get_main_queue(), ^{
                if(self->_epoch!=epoch) return;
                [self record:@"presented_callback" frame:frame at:callbackTime extra:
                    [NSString stringWithFormat:@"%@ presented=%.6f",detail,shown]];
                if(shown<=0) { ++self->_noTimestamp; return; }
                if(kind==PTReal) ++self->_realShown; else if(kind==PTGenerated) ++self->_generatedShown;
            });
        }];
        CFTimeInterval submit=CACurrentMediaTime();
        [command commit];
        [drawable present]; // Untimed: the display link owns presentation time.
        [self record:@"drawable_submit" frame:frame at:submit extra:
            [NSString stringWithFormat:@"%@ deadline_slack_ms=%.3f present_return_ms=%.3f",
                detail,(update.targetTimestamp-submit)*1000,(CACurrentMediaTime()-submit)*1000]];
        if(kind==PTReal && on && !raw) [self generate:_pacer.real+1];
    }
    if(now-_start>=1) {
        double t=now-_start;
        NSString *mode=raw?@"Raw 60":_mode.selectedSegmentIndex==2?(_fault?@"MetalFX error":@"MetalFX"):
            _mode.selectedSegmentIndex==1?@"Precomputed":@"Off";
        _status.text=[NSString stringWithFormat:@"%@ | 30→60 test | callback ~%.0f Hz (max %lu)\nGPU generated %.0f/s | submitted %.0f real + %.0f mid/s\nActual present: %.0f real + %.0f mid/s | no timestamp %lu",mode,
            _rateAccumulator>0?1./_rateAccumulator:0.,(unsigned long)_modeRefresh,_generatedDone/t,
            _submittedReal/t,_submittedGenerated/t,_realShown/t,_generatedShown/t,(unsigned long)_noTimestamp];
        _start=now; _generatedDone=0; _realShown=0; _generatedShown=0;
        _submittedReal=0; _submittedGenerated=0; _noTimestamp=0;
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
