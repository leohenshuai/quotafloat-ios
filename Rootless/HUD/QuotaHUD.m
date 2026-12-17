#import <UIKit/UIKit.h>
#import <notify.h>
#import <os/log.h>
#import "QuotaWire.h"
#define CHANNEL "com.leohenshuai.quota.hud.v1"
@interface QHWindow:UIWindow
@end
@implementation QHWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    if(!CGRectContainsPoint(self.bounds,p))return nil;
    return [super hitTest:p withEvent:e];
}
@end
@interface QHPanel:NSObject
@property(nonatomic,strong) QHWindow *win;
@property(nonatomic,strong) UILabel *label;
@property(nonatomic,strong) UIProgressView *bar;
@property(nonatomic,strong) NSTimer *tick;
@property(nonatomic) int token,lockToken,styleToken;
@property(nonatomic) BOOL compact,hiddenByUser;
@property(nonatomic) NSUInteger step;
@end
@implementation QHPanel
- (void)clamp {
    CGRect box=self.win.windowScene.coordinateSpace.bounds;
    if(CGRectIsEmpty(box))box=UIScreen.mainScreen.bounds;
    CGRect f=self.win.frame;
    f.origin.x=MAX(3,MIN(f.origin.x,CGRectGetWidth(box)-CGRectGetWidth(f)-3));
    f.origin.y=MAX(48,MIN(f.origin.y,CGRectGetHeight(box)-CGRectGetHeight(f)-34));
    self.win.frame=f;
}
- (void)pan:(UIPanGestureRecognizer *)g {
    CGPoint p=[g translationInView:nil]; self.win.center=CGPointMake(self.win.center.x+p.x,self.win.center.y+p.y);
    [g setTranslation:CGPointZero inView:nil];[self clamp];
    if(g.state==UIGestureRecognizerStateEnded) {
        [[NSUserDefaults standardUserDefaults] setObject:NSStringFromCGPoint(self.win.frame.origin) forKey:@"QH17Origin"];
    }
}
- (void)tap:(UITapGestureRecognizer *)g { self.compact=!self.compact;[self render]; }
- (void)close:(UILongPressGestureRecognizer *)g {
    if(g.state!=UIGestureRecognizerStateBegan)return;
    self.hiddenByUser=YES;self.win.hidden=YES;notify_post(CHANNEL ".close");
}
- (void)makeWindow {
    for(UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if(![scene isKindOfClass:UIWindowScene.class] || ((UIWindowScene *)scene).screen != UIScreen.mainScreen)continue;
        self.win=[[QHWindow alloc] initWithWindowScene:(UIWindowScene *)scene];break;
    }
    if(!self.win)self.win=[[QHWindow alloc] initWithFrame:CGRectMake(14,88,186,48)];
    self.win.windowLevel=UIWindowLevelStatusBar+1;
    self.win.rootViewController=[UIViewController new];
    NSString *old=[[NSUserDefaults standardUserDefaults] stringForKey:@"QH17Origin"];
    CGPoint p=old?CGPointFromString(old):CGPointMake(14,88);
    self.win.frame=CGRectMake(p.x,p.y,186,48);
    UIView *v=self.win.rootViewController.view;
    v.backgroundColor=[UIColor colorWithRed:.035 green:.065 blue:.11 alpha:.91];
    self.win.backgroundColor=UIColor.clearColor;self.win.layer.cornerRadius=13;self.win.clipsToBounds=YES;
    self.label=[UILabel new];self.label.textColor=UIColor.whiteColor;
    self.label.font=[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
    self.label.adjustsFontSizeToFitWidth=YES;self.label.minimumScaleFactor=.68;
    [v addSubview:self.label];self.bar=[UIProgressView new];self.bar.trackTintColor=[UIColor colorWithWhite:1 alpha:.18];[v addSubview:self.bar];
    [v addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    [v addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]];
    [v addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(close:)]];
    os_log(OS_LOG_DEFAULT,"QuotaHUD: window created");
}
- (void)render {
    uint64_t locked=1,word=0;
    if(self.hiddenByUser || notify_get_state(self.lockToken,&locked)!=0 || locked || notify_get_state(self.token,&word)!=0 || !word || UIScreen.mainScreen.isCaptured){self.win.hidden=YES;return;}
    uint64_t style=0;
    if(self.styleToken>=0)notify_get_state(self.styleToken,&style);
    int size=style&255,alpha=(style>>8)&255,color=(style>>16)&3,interval=(style>>24)&255,threshold=(style>>32)&255;
    if(size<75||size>135)size=100;
    if(alpha<40||alpha>100)alpha=90;
    if(interval<3||interval>30)interval=5;
    if(!style||threshold>50)threshold=10;
    int i=(int)(NSDate.date.timeIntervalSince1970/interval)%2,eta;
    uint64_t now=(uint64_t)(NSDate.date.timeIntervalSince1970/60);
    int p=QHValue(word,now,i,&eta);
    if(p<0){i=1-i;p=QHValue(word,now,i,&eta);}
    if(p<0){self.win.hidden=YES;return;}
    if(!self.win)[self makeWindow];
    if(!self.win)return;
    CGFloat scale=size/100.0;
    CGFloat width=(self.compact?100:186)*scale, height=(self.compact?33:48)*scale;
    self.win.alpha=alpha/100.0;
    self.label.font=[UIFont monospacedDigitSystemFontOfSize:13*scale weight:UIFontWeightSemibold];
    CGRect frame=self.win.frame;frame.size=CGSizeMake(width,height);self.win.frame=frame;[self clamp];
    self.label.frame=CGRectMake(10,4,width-20,height-14);
    self.bar.frame=CGRectMake(10,height-10,width-20,4);
    NSString *suffix=@"";
    if(!self.compact && eta>=0)suffix=eta>=1440?[NSString stringWithFormat:@"  ·  %d天%d时后",eta/1440,eta%1440/60]:[NSString stringWithFormat:@"  ·  %d时%d分后",eta/60,eta%60];
    self.label.text=[NSString stringWithFormat:@"%@  %d%%%@",i?@"周余量":@"5h余量",p,suffix];
    self.bar.progressTintColor=p<=threshold?UIColor.systemOrangeColor:@[UIColor.systemMintColor,UIColor.systemBlueColor,UIColor.systemPurpleColor,UIColor.systemPinkColor][color];
    self.bar.progress=p/100.f;self.win.hidden=NO;
}
- (void)start {
    int t=-1,l=-1;
    if(notify_register_dispatch("com.apple.springboard.lockstate",&l,dispatch_get_main_queue(),^(int n){[self render];})!=0)return;
    self.lockToken=l;
    if(notify_register_dispatch(CHANNEL,&t,dispatch_get_main_queue(),^(int n){self.hiddenByUser=NO;[self render];})!=0){notify_cancel(l);return;}
    self.token=t;
    int style=-1;
    self.styleToken=-1;
    if(notify_register_dispatch(CHANNEL ".style",&style,dispatch_get_main_queue(),^(int n){[self render];})==0)self.styleToken=style;
    self.tick=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){if(!self.win.hidden)[self render];}];
    [NSNotificationCenter.defaultCenter addObserverForName:UIScreenCapturedDidChangeNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){[self render];}];
    os_log(OS_LOG_DEFAULT,"QuotaHUD: listener ready");[self render];
}
@end
__attribute__((constructor)) static void QHInit(void){
    dispatch_async(dispatch_get_main_queue(),^{
        if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"])return;
        static QHPanel *panel;panel=[QHPanel new];[panel start];
    });
}
