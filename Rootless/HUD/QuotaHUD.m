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
@property(nonatomic,strong) UILabel *heading;
@property(nonatomic) BOOL dragging,rightEdge,manualDock;
@property(nonatomic) CGPoint expandedOrigin;
@property(nonatomic) NSTimeInterval lastTouch;
@property(nonatomic) int edge,idle;
@end
@implementation QHPanel
- (CGRect)screenBox {
    CGRect b=self.win.windowScene.coordinateSpace.bounds;
    return CGRectIsEmpty(b)?UIScreen.mainScreen.bounds:b;
}
- (void)clamp {
    CGRect box=[self screenBox],f=self.win.frame;
    CGFloat inset=self.compact?0:3;
    f.origin.x=MAX(inset,MIN(f.origin.x,CGRectGetWidth(box)-CGRectGetWidth(f)-inset));
    f.origin.y=MAX(48,MIN(f.origin.y,CGRectGetHeight(box)-CGRectGetHeight(f)-34));
    self.win.frame=f;
}
- (void)remember {
    self.expandedOrigin=self.win.frame.origin;
    [NSUserDefaults.standardUserDefaults setObject:NSStringFromCGPoint(self.expandedOrigin) forKey:@"QH17Origin"];
}
- (void)dock:(BOOL)manual {
    if(self.compact||self.dragging)return;
    self.expandedOrigin=self.win.frame.origin;
    self.rightEdge=CGRectGetMidX(self.win.frame)>=CGRectGetMidX([self screenBox]);
    self.manualDock=manual;self.compact=YES;
}
- (void)pan:(UIPanGestureRecognizer *)g {
    self.lastTouch=NSProcessInfo.processInfo.systemUptime;
    self.dragging=YES;
    CGPoint p=[g translationInView:nil]; self.win.center=CGPointMake(self.win.center.x+p.x,self.win.center.y+p.y);
    [g setTranslation:CGPointZero inView:nil];[self clamp];
    if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed){
        self.dragging=NO;
        if(self.compact){
            self.rightEdge=CGRectGetMidX(self.win.frame)>=CGRectGetMidX([self screenBox]);
            self.expandedOrigin=CGPointMake(self.expandedOrigin.x,self.win.frame.origin.y);
            [NSUserDefaults.standardUserDefaults setObject:NSStringFromCGPoint(self.expandedOrigin) forKey:@"QH17Origin"];
        }else [self remember];
        [self render];
    }
}
- (void)tap:(UITapGestureRecognizer *)g {
    self.lastTouch=NSProcessInfo.processInfo.systemUptime;
    if(self.compact){self.compact=NO;self.manualDock=NO;}else [self dock:YES];
    [self render];
}
- (void)close:(UILongPressGestureRecognizer *)g {
    if(g.state!=UIGestureRecognizerStateBegan)return;
    self.compact=NO;self.manualDock=NO;self.hiddenByUser=YES;self.win.hidden=YES;notify_post(CHANNEL ".close");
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
    self.expandedOrigin=p;self.win.frame=CGRectMake(p.x,p.y,230,72);
    self.lastTouch=NSProcessInfo.processInfo.systemUptime;
    UIView *v=self.win.rootViewController.view;
    v.backgroundColor=[UIColor colorWithRed:.035 green:.065 blue:.11 alpha:.91];
    self.win.backgroundColor=UIColor.clearColor;self.win.layer.cornerRadius=13;self.win.clipsToBounds=YES;
    self.heading=[UILabel new];self.heading.textColor=UIColor.systemMintColor;
    self.heading.adjustsFontSizeToFitWidth=YES;self.heading.minimumScaleFactor=.65;[v addSubview:self.heading];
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
    NSTimeInterval uptime=NSProcessInfo.processInfo.systemUptime;
    int idle=(style&(1ULL<<50))?((style>>40)&255):10;
    int edge=(style>>48)&3;
    if(idle>60)idle=10;
    if(self.idle!=idle||self.win.hidden){
        self.lastTouch=uptime;
        if(!self.manualDock)self.compact=NO;
    }
    self.edge=edge;self.idle=idle;
    if(self.dragging)return;
    if(idle>0&&uptime-self.lastTouch>=idle)[self dock:NO];
    BOOL right=edge==2||(edge!=1&&self.rightEdge);
    CGFloat scale=size/100.0;
    CGRect box=[self screenBox];
    CGFloat width=self.compact?MAX(44,50*scale):MIN(CGRectGetWidth(box)-6,230*scale);
    CGFloat height=self.compact?MAX(48,54*scale):72*scale;
    self.win.alpha=alpha/100.0;
    CGRect frame=CGRectMake(self.expandedOrigin.x,self.expandedOrigin.y,width,height);
    if(self.compact)frame.origin.x=right?CGRectGetWidth(box)-width:0;
    self.win.frame=frame;[self clamp];
    self.win.layer.maskedCorners=!self.compact? (kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner|kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner) : (right?(kCALayerMinXMinYCorner|kCALayerMinXMaxYCorner):(kCALayerMaxXMinYCorner|kCALayerMaxXMaxYCorner));
    CGFloat pad=self.compact?4:12*scale;
    self.heading.frame=CGRectMake(pad,3*scale,width-2*pad,height*.34);
    self.label.frame=CGRectMake(pad,height*.37,width-2*pad,height*.37);
    self.heading.font=[UIFont systemFontOfSize:(self.compact?11:12)*scale weight:UIFontWeightSemibold];
    self.label.font=[UIFont monospacedDigitSystemFontOfSize:(self.compact?14:16)*scale weight:UIFontWeightSemibold];
    self.heading.textAlignment=self.label.textAlignment=self.compact?NSTextAlignmentCenter:NSTextAlignmentLeft;
    self.bar.frame=CGRectMake(pad,height-10*scale,width-2*pad,4);
    NSString *suffix=@"";
    if(eta>=0)suffix=eta>=1440?[NSString stringWithFormat:@" · %d天%d时后重置",eta/1440,eta%1440/60]:[NSString stringWithFormat:@" · %d时%d分后重置",eta/60,eta%60];
    NSString *vendor=((style>>51)&31)==1?@"OpenAI":@"ChatGPT";
    self.heading.text=self.compact?vendor:[NSString stringWithFormat:@"%@ · %@%@",vendor,i?@"每周":@"5 小时",suffix];
    self.label.text=self.compact?[NSString stringWithFormat:@"%@ %d%%",i?@"周":@"5h",p]:[NSString stringWithFormat:@"已用 %d%%     剩余 %d%%",100-p,p];
    self.label.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，已用百分之%d，剩余百分之%d",vendor,i?@"每周":@"五小时",100-p,p];
    self.bar.progressTintColor=p<=threshold?UIColor.systemOrangeColor:@[UIColor.systemMintColor,UIColor.systemBlueColor,UIColor.systemPurpleColor,UIColor.systemPinkColor][color];
    self.heading.textColor=self.bar.progressTintColor;self.bar.progress=p/100.f;self.win.hidden=NO;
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
