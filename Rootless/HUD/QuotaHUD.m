#import <objc/message.h>
#import <UIKit/UIKit.h>
#import <notify.h>
#import <os/log.h>
#import "QuotaWire.h"
#define CHANNEL "com.leohenshuai.quota.hud.v2"
static NSString *QHName(int slot){
    return @[@"OpenAI",@"Claude",@"Kimi Code",@"DeepSeek",@"Moonshot",@"硅基流动",@"OpenRouter",@"智谱 AI"][slot];
}
@interface QHItem : NSObject
@property(nonatomic) int slot,a,b,etaA,etaB; // a: 5h, b: weekly, -1 when absent
@property(nonatomic) BOOL old;
@property(nonatomic,copy) NSString *money;
@property(nonatomic) int left; // wallet: percent of the balance after the last top-up
@end
@implementation QHItem
@end
// A balance that rises is a top-up: that amount becomes the full ring.
static int QHWalletLeft(int slot,int unit,long long cents,BOOL old){
    NSString *key=[NSString stringWithFormat:@"QH25Wallet-%d-%d",slot,unit];
    NSArray *saved=[NSUserDefaults.standardUserDefaults arrayForKey:key];
    long long full=saved.count==2?[saved[0] longLongValue]:0,last=saved.count==2?[saved[1] longLongValue]:0;
    if(cents>=0 && (!saved || (!old && cents!=last))){
        if(!saved || cents>last || cents>full)full=cents;
        [NSUserDefaults.standardUserDefaults setObject:@[@(full),@(cents)] forKey:key];
    }
    if(cents<=0 || full<=0)return 0;
    return (int)MAX(1,MIN(100,llround(cents*100.0/full)));
}
static UIColor *QHHex(int v){return [UIColor colorWithRed:((v>>16)&255)/255.0 green:((v>>8)&255)/255.0 blue:(v&255)/255.0 alpha:1];}
static void QHText(NSString *s,CGRect r,CGFloat size,BOOL bold,UIColor *c,NSTextAlignment align){
    if(!s.length)return;
    UIFont *f=[UIFont monospacedDigitSystemFontOfSize:size weight:bold?UIFontWeightBold:UIFontWeightMedium];
    CGFloat w=[s sizeWithAttributes:@{NSFontAttributeName:f}].width;
    if(w>r.size.width && w>0)f=[f fontWithSize:size*r.size.width/w];
    CGSize z=[s sizeWithAttributes:@{NSFontAttributeName:f}];
    CGFloat x=r.origin.x;
    if(align==NSTextAlignmentRight)x=CGRectGetMaxX(r)-z.width;
    else if(align==NSTextAlignmentCenter)x=CGRectGetMidX(r)-z.width/2;
    [s drawAtPoint:CGPointMake(x,CGRectGetMidY(r)-z.height/2) withAttributes:@{NSFontAttributeName:f,NSForegroundColorAttributeName:c}];
}
static void QHBar(CGRect r,int pct,UIColor *c){
    [QHHex(0x2b3442) setFill];
    [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:r.size.height/2] fill];
    if(pct<=0)return;
    r.size.width=MAX(r.size.height,r.size.width*MIN(pct,100)/100.0);
    [c setFill];
    [[UIBezierPath bezierPathWithRoundedRect:r cornerRadius:r.size.height/2] fill];
}
static void QHRing(CGPoint p,CGFloat radius,CGFloat line,int pct,UIColor *c){
    UIBezierPath *bg=[UIBezierPath bezierPathWithArcCenter:p radius:radius startAngle:0 endAngle:2*M_PI clockwise:YES];
    bg.lineWidth=line;[QHHex(0x2b3442) setStroke];[bg stroke];
    if(pct<=0)return;
    UIBezierPath *arc=[UIBezierPath bezierPathWithArcCenter:p radius:radius startAngle:-M_PI_2 endAngle:-M_PI_2+2*M_PI*MIN(pct,100)/100.0 clockwise:YES];
    arc.lineWidth=line;arc.lineCapStyle=kCGLineCapRound;[c setStroke];[arc stroke];
}
static NSString *QHReset(int eta){
    if(eta<0)return @"";
    return eta>=1440?[NSString stringWithFormat:@" · %d天%d时后重置",eta/1440,eta%1440/60]:[NSString stringWithFormat:@" · %d时%d分后重置",eta/60,eta%60];
}
@interface QHCardView : UIView
@property(nonatomic,copy) NSArray<QHItem *> *items;
@property(nonatomic) BOOL mini,narrow;
@property(nonatomic) int color,threshold;
@property(nonatomic) CGFloat k;
- (CGFloat)unitHeight;
@end
@implementation QHCardView
- (CGFloat)tileHeight:(QHItem *)it {
    if(it.money)return self.narrow?46:60;
    if(it.a<0&&it.b<0)return self.narrow?32:40;
    return self.narrow?46:60;
}
- (CGFloat)groupHeight:(QHItem *)it {
    if(it.money)return 40;
    if(it.a<0&&it.b<0)return 30;
    return 22+30*((it.a>=0)+(it.b>=0));
}
- (CGFloat)unitHeight {
    // Docked: keep the last value clear of the rounded bottom corner.
    CGFloat h=self.mini?8:16+9*MAX(0,(int)self.items.count-1);
    for(QHItem *it in self.items)h+=self.mini?[self tileHeight:it]:[self groupHeight:it];
    return h;
}
- (UIColor *)tint:(int)pct second:(BOOL)second old:(BOOL)old { // second: short (5h) window
    if(old)return UIColor.systemGrayColor;
    if(pct<=self.threshold)return UIColor.systemOrangeColor;
    NSArray *first=@[QHHex(0x5fe0c0),QHHex(0x7aa8ff),QHHex(0xb99cff),QHHex(0xff8fc0)];
    if(second)return self.color==1?first[0]:first[1];
    return first[self.color&3];
}
- (void)drawRect:(CGRect)rect {
    if(self.mini)[self drawTiles];else [self drawGroups];
}
- (void)drawGroups {
    CGFloat k=self.k,y=8*k;
    UIColor *white=QHHex(0xf5f7fa),*gray=QHHex(0x8d99ab);
    for(NSUInteger n=0;n<self.items.count;n++){
        QHItem *it=self.items[n];
        if(n){[QHHex(0x2b3442) setFill];UIRectFill(CGRectMake(14*k,y+4*k,214*k,MAX(.5,k*.7)));y+=9*k;}
        NSString *name=it.old?[QHName(it.slot) stringByAppendingString:@" · 旧"]:QHName(it.slot);
        BOOL single=it.money || (it.a<0&&it.b<0);
        CGFloat head=single?30:22;
        QHText(name,CGRectMake(14*k,y,120*k,head*k),13*k,YES,white,NSTextAlignmentLeft);
        CGRect right=CGRectMake(138*k,y,90*k,head*k);
        if(it.money)QHText(it.money,right,15*k,YES,it.old?gray:white,NSTextAlignmentRight);
        else QHText(single?@"待更新":@"剩余",right,10*k,NO,gray,NSTextAlignmentRight);
        y+=head*k;
        if(it.money){
            QHBar(CGRectMake(14*k,y,214*k,4*k),it.left,[self tint:it.left second:NO old:it.old]);
            y+=10*k;
        }
        if(single)continue;
        for(int w=0;w<2;w++){
            int pct=w?it.b:it.a,eta=w?it.etaB:it.etaA;
            if(pct<0)continue;
            QHText(w?@"本周":@"5 时",CGRectMake(14*k,y,34*k,18*k),11*k,NO,gray,NSTextAlignmentLeft);
            QHBar(CGRectMake(52*k,y+7*k,126*k,4*k),pct,[self tint:pct second:(w==0) old:it.old]);
            QHText([NSString stringWithFormat:@"%d%%",pct],CGRectMake(182*k,y,46*k,18*k),14*k,YES,white,NSTextAlignmentRight);
            NSString *sub=[NSString stringWithFormat:@"已用 %d%%%@",100-pct,QHReset(eta)];
            QHText(sub,CGRectMake(52*k,y+15*k,176*k,13*k),9.5*k,NO,gray,NSTextAlignmentLeft);
            y+=30*k;
        }
    }
}
- (void)drawTiles {
    CGFloat k=self.k,W=self.bounds.size.width,y=0;
    NSArray *tags=@[@"OA",@"CL",@"KM",@"DS",@"MS",@"硅基",@"OR",@"GLM"];
    UIColor *white=QHHex(0xf5f7fa),*gray=QHHex(0x8d99ab);
    for(QHItem *it in self.items){
        CGFloat h=[self tileHeight:it]*k;
        NSString *tag=tags[it.slot];
        CGRect line=CGRectMake(2*k,0,W-4*k,12*k);
        if(it.money){
            CGFloat radius=(self.narrow?12.5:16)*k,lw=(self.narrow?2.6:3.2)*k;
            CGPoint c=CGPointMake(W/2,y+radius+6*k);
            QHRing(c,radius,lw,it.left,[self tint:it.left second:NO old:it.old]);
            QHText(tag,CGRectMake(c.x-8*k,c.y-5*k,16*k,10*k),7*k,YES,white,NSTextAlignmentCenter);
            CGFloat pad=(self.narrow?2:5)*k; // money strings are the widest text
            line=CGRectMake(pad,line.origin.y,W-2*pad,12*k);
            NSString *v=[[it.money stringByReplacingOccurrencesOfString:@"CNY " withString:@"¥"] stringByReplacingOccurrencesOfString:@"USD " withString:@"$"];
            line.origin.y=c.y+radius+4*k;
            QHText(v,line,10*k,YES,it.old?gray:white,NSTextAlignmentCenter);
        }else if(it.a<0&&it.b<0){
            line.origin.y=y+h*.16;QHText(tag,line,8.5*k,YES,gray,NSTextAlignmentCenter);
            line.origin.y=y+h*.52;QHText(@"待更新",line,10*k,YES,gray,NSTextAlignmentCenter);
        }else{
            CGFloat radius=(self.narrow?12.5:16)*k,lw=(self.narrow?2.6:3.2)*k;
            CGPoint c=CGPointMake(W/2,y+radius+6*k);
            // Outer ring is the 5h quota; the weekly quota sits inside it.
            BOOL two=it.a>=0&&it.b>=0;
            int first=it.a>=0?it.a:it.b;
            UIColor *ca=[self tint:first second:(it.a>=0) old:it.old];
            QHRing(c,radius,lw,first,ca);
            UIColor *cb=two?[self tint:it.b second:NO old:it.old]:nil;
            if(two)QHRing(c,radius-(self.narrow?4:5)*k,lw,it.b,cb);
            QHText(tag,CGRectMake(c.x-6*k,c.y-5*k,12*k,10*k),7*k,YES,white,NSTextAlignmentCenter);
            line.origin.y=CGRectGetMaxY(CGRectMake(0,c.y,0,radius))+4*k;
            if(two){
                CGRect l=line,r=line;l.size.width=W/2-3*k;r.origin.x=W/2+2*k;r.size.width=W/2-3*k;
                QHText([NSString stringWithFormat:@"%d",it.a],l,10*k,YES,ca,NSTextAlignmentRight);
                QHText(@"·",CGRectMake(W/2-2*k,line.origin.y,4*k,12*k),9*k,NO,gray,NSTextAlignmentCenter);
                QHText([NSString stringWithFormat:@"%d",it.b],r,10*k,YES,cb,NSTextAlignmentLeft);
            }else QHText([NSString stringWithFormat:@"%d%%",first],line,10*k,YES,ca,NSTextAlignmentCenter);
        }
        y+=h;
    }
}
@end
// Autorotation is disabled; the panel applies the front app's orientation itself.
@interface QHRootController:UIViewController
@end
@implementation QHRootController
- (BOOL)shouldAutorotate { return NO; }
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }
@end
@interface QHWindow:UIWindow
@property(nonatomic) BOOL touchLocked;
@end
@implementation QHWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)_shouldAutorotateToInterfaceOrientation:(long long)o { return NO; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    if(self.touchLocked || !CGRectContainsPoint(self.bounds,p))return nil;
    return [super hitTest:p withEvent:e];
}
@end
@interface QHPanel:NSObject
{ int _slots[8]; }
@property(nonatomic,strong) QHWindow *win;
@property(nonatomic,strong) QHCardView *card;
@property(nonatomic,strong) NSTimer *tick;
@property(nonatomic) int token,lockToken,styleToken;
@property(nonatomic) BOOL compact,hiddenByUser,resumePending;
@property(nonatomic) NSUInteger wakeCycle;
@property(nonatomic) BOOL dragging,rightEdge,manualDock,fixed;
@property(nonatomic) CGPoint expandedOrigin;
@property(nonatomic) CGRect previousBox;
@property(nonatomic) CGRect place; // window frame in the front app's orientation
@property(nonatomic) long orientation;
@property(nonatomic) BOOL landscapeHidden;
@property(nonatomic) BOOL geometryKnown;
// Persist semantic left/right, independent of orientation-dependent coordinates.
@property(nonatomic) NSTimeInterval lastTouch;
@property(nonatomic) int edge,idle,expandedAnchor; // 0 free, 1 left, 2 right
@end
@implementation QHPanel
- (long)frontOrientation {
    // SpringBoard private API: orientation of the app currently on screen.
    SEL sel=NSSelectorFromString(@"_frontMostAppOrientation");
    UIApplication *app=UIApplication.sharedApplication;
    if(![app respondsToSelector:sel])return 1;
    long o=((long (*)(id,SEL))objc_msgSend)(app,sel);
    return (o>=1&&o<=4)?o:1;
}
- (CGRect)screenBox {
    CGRect b=UIScreen.mainScreen.fixedCoordinateSpace.bounds;
    if(self.orientation<3)return b;
    // Landscape: clear the notch side, and offset y so the portrait margins
    // (48 top / 34 bottom) become 8 / 21.
    CGFloat w=CGRectGetWidth(b),h=CGRectGetHeight(b),notch=h>=812?47:0;
    CGFloat left=self.orientation==3?notch:0,right=self.orientation==4?notch:0;
    return CGRectMake(left,-40,h-left-right,w+53);
}
- (void)apply:(CGRect)f {
    self.place=f;
    CGRect b=UIScreen.mainScreen.fixedCoordinateSpace.bounds;
    CGFloat W=CGRectGetWidth(b),H=CGRectGetHeight(b),x=CGRectGetMidX(f),y=CGRectGetMidY(f),angle=0;
    CGPoint c=CGPointMake(x,y);
    if(self.orientation==2){c=CGPointMake(W-x,H-y);angle=M_PI;}
    else if(self.orientation==3){c=CGPointMake(W-y,x);angle=M_PI_2;}
    else if(self.orientation==4){c=CGPointMake(y,H-x);angle=-M_PI_2;}
    self.win.transform=CGAffineTransformIdentity;
    self.win.bounds=CGRectMake(0,0,CGRectGetWidth(f),CGRectGetHeight(f));
    self.win.center=[self.win.windowScene.coordinateSpace convertPoint:c fromCoordinateSpace:UIScreen.mainScreen.fixedCoordinateSpace];
    self.win.transform=CGAffineTransformMakeRotation(angle);
}
- (void)rememberSide {
    [NSUserDefaults.standardUserDefaults setInteger:self.rightEdge?2:1 forKey:@"QH17DockSide"];
}
- (void)clamp {
    CGRect box=[self screenBox],f=self.place;
    CGFloat inset=self.compact?0:3;
    f.origin.x=MAX(CGRectGetMinX(box)+inset,MIN(f.origin.x,CGRectGetMaxX(box)-CGRectGetWidth(f)-inset));
    f.origin.y=MAX(CGRectGetMinY(box)+48,MIN(f.origin.y,CGRectGetMaxY(box)-CGRectGetHeight(f)-34));
    [self apply:f];
}
- (void)remember {
    self.expandedOrigin=self.place.origin;
    [NSUserDefaults.standardUserDefaults setObject:NSStringFromCGPoint(self.expandedOrigin) forKey:@"QH17Origin"];
}
- (void)dock:(BOOL)manual {
    if(self.compact||self.dragging)return;
    self.expandedOrigin=self.place.origin;
    self.rightEdge=self.edge==2||(self.edge!=1&&(self.expandedAnchor!=0?self.expandedAnchor==2:CGRectGetMidX(self.place)>=CGRectGetMidX([self screenBox])));
    [self rememberSide];
    self.manualDock=manual;self.compact=YES;
}
- (void)pan:(UIPanGestureRecognizer *)g {
    if(self.fixed)return;
    self.lastTouch=NSProcessInfo.processInfo.systemUptime;
    self.dragging=YES;
    // Translation inside the rotated window is already in logical axes.
    UIView *root=self.win.rootViewController.view;
    CGPoint p=[g translationInView:root]; [self apply:CGRectOffset(self.place,p.x,p.y)];
    [g setTranslation:CGPointZero inView:root];[self clamp];
    if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed){
        self.dragging=NO;
        if(self.compact){
            self.rightEdge=self.edge==2||(self.edge!=1&&CGRectGetMidX(self.place)>=CGRectGetMidX([self screenBox]));
            [self rememberSide];
            self.expandedOrigin=CGPointMake(self.expandedOrigin.x,self.place.origin.y);
            [NSUserDefaults.standardUserDefaults setObject:NSStringFromCGPoint(self.expandedOrigin) forKey:@"QH17Origin"];
        }else { self.expandedAnchor=0; [NSUserDefaults.standardUserDefaults setInteger:0 forKey:@"QH17ExpandedAnchor"]; [self remember]; }
        [self render];
    }
}
- (void)tap:(UITapGestureRecognizer *)g {
    if(self.fixed)return;
    self.lastTouch=NSProcessInfo.processInfo.systemUptime;
    if(self.compact){
        // The visible compact window, not the old saved expanded origin,
        // determines which edge to expand inward from.
        self.rightEdge=self.edge==2||(self.edge!=1&&self.rightEdge);
        [self rememberSide];
        self.expandedAnchor=self.rightEdge?2:1;
        [NSUserDefaults.standardUserDefaults setInteger:self.expandedAnchor forKey:@"QH17ExpandedAnchor"];
        self.expandedOrigin=self.place.origin;
        self.compact=NO;self.manualDock=NO;
    }else [self dock:YES];
    [self render];
}
- (void)close:(UILongPressGestureRecognizer *)g {
    if(self.fixed)return;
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
    self.win.rootViewController=[QHRootController new];
    NSString *old=[[NSUserDefaults standardUserDefaults] stringForKey:@"QH17Origin"];
    CGPoint p=old?CGPointFromString(old):CGPointMake(14,88);
    NSInteger savedSide=[NSUserDefaults.standardUserDefaults integerForKey:@"QH17DockSide"];
    self.rightEdge=savedSide==2;
    self.expandedAnchor=(int)[NSUserDefaults.standardUserDefaults integerForKey:@"QH17ExpandedAnchor"];
    if(self.expandedAnchor<0||self.expandedAnchor>2)self.expandedAnchor=0;
    self.expandedOrigin=p;self.orientation=1;[self apply:CGRectMake(p.x,p.y,230,72)];
    self.lastTouch=NSProcessInfo.processInfo.systemUptime;
    UIView *v=self.win.rootViewController.view;
    v.backgroundColor=[UIColor colorWithRed:.078 green:.11 blue:.157 alpha:1];
    self.win.backgroundColor=UIColor.clearColor;self.win.layer.cornerRadius=13;self.win.clipsToBounds=YES;
    self.card=[[QHCardView alloc] initWithFrame:v.bounds];
    self.card.opaque=NO;self.card.backgroundColor=UIColor.clearColor;self.card.userInteractionEnabled=NO;
    self.card.isAccessibilityElement=YES;[v addSubview:self.card];
    self.win.layer.cornerCurve=kCACornerCurveContinuous;
    [v addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    [v addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]];
    [v addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(close:)]];
    os_log(OS_LOG_DEFAULT,"QuotaHUD: window created");
}
- (void)wakeCheck {
    NSUInteger cycle=++self.wakeCycle;
    [self render];
    if(!self.resumePending || self.hiddenByUser)return;
    for(NSNumber *delay in @[@250,@900,@2000]){
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,delay.longLongValue*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            if(self.wakeCycle==cycle && self.resumePending && !self.hiddenByUser)[self render];
        });
    }
}
- (void)render {
    uint64_t locked=1,word=0;
    if(self.hiddenByUser){self.resumePending=NO;self.win.hidden=YES;return;}
    if(notify_get_state(self.lockToken,&locked)!=0 || locked || UIScreen.mainScreen.isCaptured){
        if(self.win && !self.win.hidden && !self.resumePending)os_log(OS_LOG_DEFAULT,"QuotaHUD: privacy hide");
        uint64_t selected=0;
        self.resumePending=self.resumePending || (self.win && !self.win.hidden) || (notify_get_state(self.token,&selected)==0 && selected!=0);
        self.dragging=NO; self.win.hidden=YES; return;
    }
    if(notify_get_state(self.token,&word)!=0){self.resumePending=self.win!=nil;self.win.hidden=YES;return;}
    if(!word){self.resumePending=NO;self.win.hidden=YES;return;}
    uint64_t style=0;
    if(self.styleToken>=0)notify_get_state(self.styleToken,&style);
    int size=style&255,alpha=(style>>8)&255,color=(style>>16)&3,interval=(style>>24)&255,threshold=(style>>32)&255;
    if(size<75||size>135)size=100;
    if(alpha<40||alpha>100)alpha=90;
    if(interval<3||interval>30)interval=5;
    if(!style||threshold>50)threshold=10;
    int turn=(int)(NSDate.date.timeIntervalSince1970/interval);
    uint64_t now=(uint64_t)(NSDate.date.timeIntervalSince1970/60);
    NSMutableArray<QHItem *> *items=[NSMutableArray array];
    for(int slot=0;slot<8;slot++) {
        uint64_t data=0;
        if(!(word&(1ULL<<slot))||_slots[slot]<0||notify_get_state(_slots[slot],&data)!=0||!data)continue;
        uint64_t age=(now-(data>>42))&0x3fffffULL;
        uint64_t maxAge=1440; // stale rows stay visible, greyed after 15 min
        if(age>=maxAge)continue;
        QHItem *it=[QHItem new];it.slot=slot;it.old=age>=15;it.a=it.b=it.etaA=it.etaB=-1;
        if(slot<3){
            int ea=-1,eb=-1;
            it.a=QHValue(data,now,0,&ea);it.b=QHValue(data,now,1,&eb);it.etaA=ea;it.etaB=eb;
            if(it.a<0&&it.b<0)continue;
        }else{
            int unit=(data>>40)&3;
            if(unit!=1&&unit!=2)continue;
            int64_t cents=(int64_t)(data&0xffffffffffULL);
            if(cents&(1LL<<39))cents-=1LL<<40;
            it.money=[NSString stringWithFormat:@"%@ %.2f",unit==1?@"USD":@"CNY",cents/100.0];
            it.left=QHWalletLeft(slot,(int)unit,(long long)cents,it.old);
        }
        [items addObject:it];
    }
    int count=(int)items.count;
    if(!count){
        if(self.resumePending)os_log(OS_LOG_DEFAULT,"QuotaHUD: waiting for fresh data");
        self.resumePending=NO;self.win.hidden=YES;return;
    }
    if(self.resumePending){
        os_log(OS_LOG_DEFAULT,"QuotaHUD: unlocked, restoring valid rows");
        self.resumePending=NO; self.dragging=NO;
    }
    if(!self.win)[self makeWindow];
    if(!self.win)return;
    NSTimeInterval uptime=NSProcessInfo.processInfo.systemUptime;
    // Bit 18: hide while the front app is landscape.
    if((style&(1ULL<<18)) && [self frontOrientation]>=3){
        self.landscapeHidden=YES;self.dragging=NO;self.win.hidden=YES;return;
    }
    // Unhide first so returning to portrait keeps the docked/expanded state.
    if(self.landscapeHidden){self.landscapeHidden=NO;self.win.hidden=NO;}
    int idle=(style&(1ULL<<50))?((style>>40)&255):10;
    int edge=(style>>48)&3;
    if(idle>60)idle=10;
    BOOL fixed=(style&(1ULL<<56))!=0;
    if(self.fixed!=fixed){
        self.dragging=NO;self.lastTouch=uptime;
        self.fixed=fixed;
    }
    self.win.touchLocked=fixed;
    self.win.userInteractionEnabled=!fixed;
    if(!fixed&&(self.idle!=idle||self.win.hidden)){
        self.lastTouch=uptime;
        if(!self.manualDock)self.compact=NO;
    }
    self.orientation=[self frontOrientation];
    CGRect geometry=[self screenBox];
    if(self.geometryKnown && !CGRectEqualToRect(geometry,self.previousBox)) {
        // Preserve the side; only remap vertical position to the new screen.
        CGFloat oldTravel=MAX(1,CGRectGetHeight(self.previousBox)-82-CGRectGetHeight(self.place));
        CGFloat fraction=MAX(0,MIN(1,(self.expandedOrigin.y-CGRectGetMinY(self.previousBox)-48)/oldTravel));
        CGFloat newTravel=MAX(0,CGRectGetHeight(geometry)-82-CGRectGetHeight(self.place));
        self.expandedOrigin=CGPointMake(self.expandedOrigin.x,CGRectGetMinY(geometry)+48+fraction*newTravel);
        self.dragging=NO;
        os_log(OS_LOG_DEFAULT,"QuotaHUD: geometry changed, retaining side");
    }
    self.previousBox=geometry;self.geometryKnown=YES;
    if(self.compact && edge!=0 && self.edge!=edge){self.rightEdge=edge==2;[self rememberSide];}
    self.edge=edge;self.idle=idle;
    if(self.dragging)return;
    if(!fixed&&idle>0&&uptime-self.lastTouch>=idle)[self dock:NO];
    BOOL right=edge==2||(edge!=1&&self.rightEdge);
    CGFloat scale=size/100.0;
    CGRect box=[self screenBox];
    int pin=(int)((style>>57)&15)-1;
    unsigned subset=(style&(1ULL<<52)) ? (unsigned)(((style>>57)&127)|(((style>>51)&1)<<7)) : ((pin>=0&&pin<8)?1U<<pin:0);
    NSArray<QHItem *> *shown=items;
    if(self.compact&&subset){
        NSMutableArray<QHItem *> *chosen=[NSMutableArray array];
        for(int vendor=0;vendor<8;vendor++)if(subset&(1U<<vendor)){
            QHItem *found=nil;
            for(QHItem *it in items)if(it.slot==vendor){found=it;break;}
            if(!found){found=[QHItem new];found.slot=vendor;found.a=found.b=found.etaA=found.etaB=-1;}
            [chosen addObject:found];
        }
        shown=chosen;
    }else if(self.compact&&!(style&(1ULL<<55))){
        shown=@[items[turn%count]];
    }
    QHCardView *card=self.card;
    card.items=shown;card.mini=self.compact;card.narrow=self.compact&&(style&(1ULL<<53));
    card.color=color;card.threshold=threshold;
    CGFloat baseWidth=self.compact?(card.narrow?34:46):242;
    CGFloat units=[card unitHeight];
    CGFloat k=self.compact?scale:MIN(scale,(CGRectGetWidth(box)-6)/baseWidth);
    k=MIN(k,MAX(1,CGRectGetHeight(box)-84)/MAX(1,units));
    CGFloat width=baseWidth*k,height=units*k;
    card.k=k;
    self.win.alpha=alpha/100.0;
    CGRect frame=CGRectMake(self.expandedOrigin.x,self.expandedOrigin.y,width,height);
    if(self.compact)frame.origin.x=right?CGRectGetMaxX(box)-width:CGRectGetMinX(box);
    else if(self.expandedAnchor==1)frame.origin.x=CGRectGetMinX(box)+3;
    else if(self.expandedAnchor==2)frame.origin.x=CGRectGetMaxX(box)-width-3;
    [self apply:frame];[self clamp];
    self.win.layer.cornerRadius=(self.compact?13:18)*k;
    self.win.layer.maskedCorners=!self.compact? (kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner|kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner) : (right?(kCALayerMinXMinYCorner|kCALayerMinXMaxYCorner):(kCALayerMaxXMinYCorner|kCALayerMaxXMaxYCorner));
    card.frame=CGRectMake(0,0,width,height);
    NSMutableString *spoken=[NSMutableString string];
    for(QHItem *it in shown){
        [spoken appendFormat:@"%@ ",QHName(it.slot)];
        if(it.money)[spoken appendFormat:@"余额 %@。",it.money];
        if(it.a>=0)[spoken appendFormat:@"五小时剩余百分之%d。",it.a];
        if(it.b>=0)[spoken appendFormat:@"每周剩余百分之%d。",it.b];
    }
    card.accessibilityLabel=spoken;
    [card setNeedsDisplay];
    self.win.hidden=NO;
}
- (void)start {
    int t=-1,l=-1;
    if(notify_register_dispatch("com.apple.springboard.lockstate",&l,dispatch_get_main_queue(),^(int n){[self wakeCheck];})!=0)return;
    self.lockToken=l;
    if(notify_register_dispatch(CHANNEL,&t,dispatch_get_main_queue(),^(int n){self.hiddenByUser=NO;[self render];})!=0){notify_cancel(l);return;}
    self.token=t;
    for(int i=0;i<8;i++){
        NSString *name=[NSString stringWithFormat:@"%s.row.%d",CHANNEL,i];
        if(notify_register_check(name.UTF8String,&_slots[i])!=0)_slots[i]=-1;
    }
    int style=-1;
    self.styleToken=-1;
    if(notify_register_dispatch(CHANNEL ".style",&style,dispatch_get_main_queue(),^(int n){[self render];})==0)self.styleToken=style;
    self.tick=[NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer){
        if(self.hiddenByUser)return;
        if(self.resumePending || self.landscapeHidden || (self.win && !self.win.hidden))[self render];
    }];
    for(NSNotificationName event in @[UIScreenCapturedDidChangeNotification,UIApplicationDidBecomeActiveNotification,UISceneDidActivateNotification,UIDeviceOrientationDidChangeNotification]){
        [NSNotificationCenter.defaultCenter addObserverForName:event object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){[self wakeCheck];}];
    }
    os_log(OS_LOG_DEFAULT,"QuotaHUD: listener ready");[self render];
}
@end
__attribute__((constructor)) static void QHInit(void){
    dispatch_async(dispatch_get_main_queue(),^{
        if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.springboard"])return;
        static QHPanel *panel;panel=[QHPanel new];[panel start];
    });
}
