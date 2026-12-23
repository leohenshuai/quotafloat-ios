#import <UIKit/UIKit.h>
#import <notify.h>
#import <os/log.h>
#import "QuotaWire.h"
enum { QHClaudeSlot=1, QHRowCapacity=9 }; // Eight vendors plus a second Claude window.
#define CHANNEL "com.leohenshuai.quota.hud.v2"
@interface QHWindow:UIWindow
@property(nonatomic) BOOL touchLocked;
@end
@implementation QHWindow
- (BOOL)canBecomeKeyWindow { return NO; }
- (UIView *)hitTest:(CGPoint)p withEvent:(UIEvent *)e {
    if(self.touchLocked || !CGRectContainsPoint(self.bounds,p))return nil;
    return [super hitTest:p withEvent:e];
}
@end
static NSString *QHName(int slot){
    return @[@"OpenAI",@"Claude",@"Kimi Code",@"DeepSeek",@"Moonshot",@"硅基流动",@"OpenRouter",@"智谱 AI"][slot];
}
@interface QHPanel:NSObject
{ int _slots[8]; BOOL _old[8]; }
@property(nonatomic,strong) UIView *stack;
@property(nonatomic,strong) NSMutableArray<UILabel *> *lines;
@property(nonatomic,strong) NSMutableArray<UIView *> *meters;
@property(nonatomic,strong) QHWindow *win;
@property(nonatomic,strong) UILabel *label;
@property(nonatomic,strong) UIView *track,*fill,*dot;
@property(nonatomic,strong) UILabel *period,*resetText,*used,*caption;
@property(nonatomic,strong) NSTimer *tick;
@property(nonatomic) int token,lockToken,styleToken;
@property(nonatomic) BOOL compact,hiddenByUser,resumePending;
@property(nonatomic) NSUInteger wakeCycle;
@property(nonatomic,strong) UILabel *heading;
@property(nonatomic) BOOL dragging,rightEdge,manualDock,fixed;
@property(nonatomic) CGPoint expandedOrigin;
@property(nonatomic) CGRect previousBox;
@property(nonatomic) BOOL geometryKnown;
// Persist semantic left/right, independent of orientation-dependent coordinates.
@property(nonatomic) NSTimeInterval lastTouch;
@property(nonatomic) int edge,idle,expandedAnchor; // 0 free, 1 left, 2 right
@end
@implementation QHPanel
- (CGRect)screenBox {
    CGRect b=self.win.windowScene.coordinateSpace.bounds;
    return CGRectIsEmpty(b)?UIScreen.mainScreen.bounds:b;
}
- (void)rememberSide {
    [NSUserDefaults.standardUserDefaults setInteger:self.rightEdge?2:1 forKey:@"QH17DockSide"];
}
- (void)clamp {
    CGRect box=[self screenBox],f=self.win.frame;
    CGFloat inset=self.compact?0:3;
    f.origin.x=MAX(CGRectGetMinX(box)+inset,MIN(f.origin.x,CGRectGetMaxX(box)-CGRectGetWidth(f)-inset));
    f.origin.y=MAX(CGRectGetMinY(box)+48,MIN(f.origin.y,CGRectGetMaxY(box)-CGRectGetHeight(f)-34));
    self.win.frame=f;
}
- (void)remember {
    self.expandedOrigin=self.win.frame.origin;
    [NSUserDefaults.standardUserDefaults setObject:NSStringFromCGPoint(self.expandedOrigin) forKey:@"QH17Origin"];
}
- (void)dock:(BOOL)manual {
    if(self.compact||self.dragging)return;
    self.expandedOrigin=self.win.frame.origin;
    self.rightEdge=self.edge==2||(self.edge!=1&&(self.expandedAnchor!=0?self.expandedAnchor==2:CGRectGetMidX(self.win.frame)>=CGRectGetMidX([self screenBox])));
    [self rememberSide];
    self.manualDock=manual;self.compact=YES;
}
- (void)pan:(UIPanGestureRecognizer *)g {
    if(self.fixed)return;
    self.lastTouch=NSProcessInfo.processInfo.systemUptime;
    self.dragging=YES;
    CGPoint p=[g translationInView:nil]; self.win.center=CGPointMake(self.win.center.x+p.x,self.win.center.y+p.y);
    [g setTranslation:CGPointZero inView:nil];[self clamp];
    if(g.state==UIGestureRecognizerStateEnded||g.state==UIGestureRecognizerStateCancelled||g.state==UIGestureRecognizerStateFailed){
        self.dragging=NO;
        if(self.compact){
            self.rightEdge=self.edge==2||(self.edge!=1&&CGRectGetMidX(self.win.frame)>=CGRectGetMidX([self screenBox]));
            [self rememberSide];
            self.expandedOrigin=CGPointMake(self.expandedOrigin.x,self.win.frame.origin.y);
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
        self.expandedOrigin=self.win.frame.origin;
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
    self.win.rootViewController=[UIViewController new];
    NSString *old=[[NSUserDefaults standardUserDefaults] stringForKey:@"QH17Origin"];
    CGPoint p=old?CGPointFromString(old):CGPointMake(14,88);
    NSInteger savedSide=[NSUserDefaults.standardUserDefaults integerForKey:@"QH17DockSide"];
    self.rightEdge=savedSide==2;
    self.expandedAnchor=(int)[NSUserDefaults.standardUserDefaults integerForKey:@"QH17ExpandedAnchor"];
    if(self.expandedAnchor<0||self.expandedAnchor>2)self.expandedAnchor=0;
    self.expandedOrigin=p;self.win.frame=CGRectMake(p.x,p.y,230,72);
    self.lastTouch=NSProcessInfo.processInfo.systemUptime;
    UIView *v=self.win.rootViewController.view;
    v.backgroundColor=[UIColor colorWithRed:.078 green:.11 blue:.157 alpha:1];
    self.win.backgroundColor=UIColor.clearColor;self.win.layer.cornerRadius=13;self.win.clipsToBounds=YES;
    self.heading=[UILabel new];self.heading.textColor=UIColor.systemMintColor;
    self.heading.adjustsFontSizeToFitWidth=YES;self.heading.minimumScaleFactor=.65;[v addSubview:self.heading];
    self.label=[UILabel new];self.label.textColor=UIColor.whiteColor;
    self.label.font=[UIFont monospacedDigitSystemFontOfSize:13 weight:UIFontWeightSemibold];
    self.label.adjustsFontSizeToFitWidth=YES;self.label.minimumScaleFactor=.68;
    [v addSubview:self.label];
    self.period=[UILabel new]; self.resetText=[UILabel new]; self.used=[UILabel new]; self.caption=[UILabel new];
    for(UILabel *field in @[self.period,self.resetText,self.used,self.caption]) {
        field.adjustsFontSizeToFitWidth=YES;field.minimumScaleFactor=.68;
        field.textColor=[UIColor colorWithRed:.71 green:.75 blue:.81 alpha:1];[v addSubview:field];
    }
    self.resetText.textAlignment=self.used.textAlignment=NSTextAlignmentRight;
    self.dot=[UIView new];self.track=[UIView new];self.fill=[UIView new];
    self.track.backgroundColor=[UIColor colorWithWhite:1 alpha:.15];
    [v addSubview:self.dot];[v addSubview:self.track];[self.track addSubview:self.fill];
    self.stack=[UIView new];self.stack.userInteractionEnabled=NO;[v addSubview:self.stack];
    self.lines=[NSMutableArray array];self.meters=[NSMutableArray array];
    for(int row=0;row<QHRowCapacity;row++){
        for(int col=0;col<4;col++){
            UILabel *l=[UILabel new];l.adjustsFontSizeToFitWidth=YES;l.minimumScaleFactor=.55;
            l.textAlignment=(col%2)?NSTextAlignmentRight:NSTextAlignmentLeft;
            [self.stack addSubview:l];[self.lines addObject:l];
        }
        UIView *track=[UIView new];track.backgroundColor=[UIColor colorWithWhite:1 alpha:.15];
        [track addSubview:[UIView new]];[self.stack addSubview:track];[self.meters addObject:track];
    }
    self.win.layer.cornerCurve=kCACornerCurveContinuous;
    [v addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(pan:)]];
    [v addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]];
    [v addGestureRecognizer:[[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(close:)]];
    os_log(OS_LOG_DEFAULT,"QuotaHUD: window created");
}
- (void)rows:(int)count slots:(int *)slots values:(int *)values periods:(int *)periods times:(int *)times balances:(NSString * __strong *)money color:(int)color threshold:(int)threshold width:(CGFloat)width height:(CGFloat)height {
    self.stack.frame=CGRectMake(0,0,width,height);
    CGFloat x=width/242.0,y=height/(12+61*count),k=MIN(x,y);
    self.win.layer.cornerRadius=18*x;
    UIColor *base=@[[UIColor colorWithRed:.39 green:.89 blue:.77 alpha:1],UIColor.systemBlueColor,UIColor.systemPurpleColor,UIColor.systemPinkColor][color];
    UIColor *muted=[UIColor colorWithWhite:.78 alpha:1];
    for(int r=0;r<QHRowCapacity;r++){
        UILabel *name=self.lines[r*4],*detail=self.lines[r*4+1],*spent=self.lines[r*4+2],*remain=self.lines[r*4+3];
        UIView *track=self.meters[r];
        name.hidden=detail.hidden=spent.hidden=remain.hidden=track.hidden=r>=count;
        if(r>=count)continue;
        remain.accessibilityLabel=nil;
        CGFloat top=(6+61*r)*y;
        int p=values[r],eta=times[r];
        UIColor *tint=_old[slots[r]]?UIColor.systemGrayColor:(p>=0&&p<=threshold?UIColor.systemOrangeColor:base);
        name.textAlignment=NSTextAlignmentLeft;remain.textAlignment=NSTextAlignmentRight;
        name.frame=CGRectMake(14*x,top+3*y,91*x,20*y);
        detail.frame=CGRectMake(106*x,top+3*y,122*x,20*y);
        spent.frame=CGRectMake(14*x,top+23*y,84*x,21*y);
        remain.frame=CGRectMake(99*x,top+22*y,129*x,22*y);
        name.font=[UIFont systemFontOfSize:14*k weight:UIFontWeightBold];
        detail.font=[UIFont systemFontOfSize:11*k];spent.font=[UIFont monospacedDigitSystemFontOfSize:12*k weight:UIFontWeightRegular];
        remain.font=[UIFont monospacedDigitSystemFontOfSize:15*k weight:UIFontWeightBold];
        name.textColor=UIColor.whiteColor;detail.textColor=spent.textColor=muted;remain.textColor=tint;
        name.text=_old[slots[r]]?[QHName(slots[r]) stringByAppendingString:@" · 旧"]:QHName(slots[r]);
        NSString *reset=eta<0?@"":(eta>=1440?[NSString stringWithFormat:@" · %d天%d时后重置",eta/1440,eta%1440/60]:[NSString stringWithFormat:@" · %d时%d分后重置",eta/60,eta%60]);
        detail.text=money[r]?@"账户余额":[(periods[r]?@"每周":@"5h") stringByAppendingString:reset];
        spent.text=money[r]?@"可用余额":[NSString stringWithFormat:@"已用 %d%%",100-p];
        remain.text=money[r]?:[NSString stringWithFormat:@"剩余 %d%%",p];
        track.hidden=money[r]!=nil;track.frame=CGRectMake(14*x,top+49*y,214*x,4*y);track.layer.cornerRadius=2*y;
        UIView *fill=track.subviews.firstObject;fill.backgroundColor=tint;fill.frame=CGRectMake(0,0,214*x*MAX(0,p)/100.0,4*y);fill.layer.cornerRadius=2*y;
    }
}
- (void)dockRows:(int)count slots:(int *)slots values:(int *)values periods:(int *)periods balances:(NSString * __strong *)money color:(int)color threshold:(int)threshold width:(CGFloat)width height:(CGFloat)height {
    self.stack.frame=CGRectMake(0,0,width,height);
    CGFloat rowH=height/count,k=MIN(width/86.0,rowH/42.0);
    UIColor *base=@[[UIColor colorWithRed:.39 green:.89 blue:.77 alpha:1],UIColor.systemBlueColor,UIColor.systemPurpleColor,UIColor.systemPinkColor][color];
    self.win.layer.cornerRadius=14*k;
    for(int r=0;r<QHRowCapacity;r++){
        UILabel *name=self.lines[r*4],*detail=self.lines[r*4+1],*spent=self.lines[r*4+2],*remain=self.lines[r*4+3];
        UIView *track=self.meters[r];
        detail.hidden=spent.hidden=YES;name.hidden=remain.hidden=track.hidden=r>=count;
        if(r>=count)continue;
        remain.accessibilityLabel=nil;
        CGFloat top=r*rowH,pad=7*k;
        int p=values[r];UIColor *tint=_old[slots[r]]?UIColor.systemGrayColor:(p>=0&&p<=threshold?UIColor.systemOrangeColor:base);
        name.textAlignment=remain.textAlignment=NSTextAlignmentCenter;
        name.font=[UIFont systemFontOfSize:11*k weight:UIFontWeightSemibold];name.textColor=[UIColor colorWithWhite:.85 alpha:1];
        remain.font=[UIFont monospacedDigitSystemFontOfSize:13*k weight:UIFontWeightBold];remain.textColor=tint;
        name.frame=CGRectMake(pad,top+2*k,width-2*pad,16*k);
        remain.frame=CGRectMake(pad,top+17*k,width-2*pad,18*k);
        name.text=_old[slots[r]]?[QHName(slots[r]) stringByAppendingString:@" · 旧"]:QHName(slots[r]);
        remain.text=p==-2?@"待更新":(money[r]?:[NSString stringWithFormat:@"%@ %d%%",periods[r]?@"周":@"5h",p]);
        if(p==-2)remain.textColor=UIColor.systemGrayColor;
        track.hidden=money[r]!=nil||p==-2;track.frame=CGRectMake(pad,top+36*k,width-2*pad,3*k);track.layer.cornerRadius=1.5*k;
        UIView *fill=track.subviews.firstObject;fill.backgroundColor=tint;fill.frame=CGRectMake(0,0,(width-2*pad)*MAX(0,p)/100.0,3*k);fill.layer.cornerRadius=1.5*k;
    }
}
- (void)narrowRows:(int)count slots:(int *)slots values:(int *)values periods:(int *)periods balances:(NSString * __strong *)money color:(int)color threshold:(int)threshold width:(CGFloat)width height:(CGFloat)height {
    self.stack.frame=CGRectMake(0,0,width,height);
    NSArray *shortNames=@[@"OA",@"CL",@"Kimi",@"DS",@"月之",@"硅基",@"OR",@"GLM"];
    CGFloat rowH=height/count,k=MIN(width/42.0,rowH/34.0),pad=3*k;
    UIColor *base=@[[UIColor colorWithRed:.39 green:.89 blue:.77 alpha:1],UIColor.systemBlueColor,UIColor.systemPurpleColor,UIColor.systemPinkColor][color];
    self.win.layer.cornerRadius=10*k;
    for(int r=0;r<QHRowCapacity;r++){
        UILabel *name=self.lines[r*4],*detail=self.lines[r*4+1],*spent=self.lines[r*4+2],*remain=self.lines[r*4+3];
        UIView *track=self.meters[r];
        detail.hidden=spent.hidden=YES;name.hidden=remain.hidden=track.hidden=r>=count;
        if(r>=count)continue;
        remain.accessibilityLabel=nil;
        CGFloat top=r*rowH;
        int p=values[r]; UIColor *tint=_old[slots[r]]||p==-2?UIColor.systemGrayColor:(p>=0&&p<=threshold?UIColor.systemOrangeColor:base);
        name.textAlignment=remain.textAlignment=NSTextAlignmentCenter;
        name.font=[UIFont systemFontOfSize:9*k weight:UIFontWeightSemibold];name.textColor=UIColor.whiteColor;
        remain.font=[UIFont monospacedDigitSystemFontOfSize:11*k weight:UIFontWeightBold];remain.textColor=tint;
        name.frame=CGRectMake(pad,top+2*k,width-2*pad,12*k);remain.frame=CGRectMake(pad,top+14*k,width-2*pad,15*k);
        NSString *tag=shortNames[slots[r]];
        if(slots[r]==QHClaudeSlot && p>=0)tag=periods[r]?@"CL·周":@"CL·5h";
        name.text=[tag stringByAppendingString:_old[slots[r]]?@"·旧":@""];
        NSString *balance=money[r];if(balance){balance=[[balance stringByReplacingOccurrencesOfString:@"CNY " withString:@"¥"] stringByReplacingOccurrencesOfString:@"USD " withString:@"$"];}
        remain.text=p==-2?@"待更新":(balance?:[NSString stringWithFormat:@"%d%%",p]);
        remain.accessibilityLabel=[NSString stringWithFormat:@"%@ %@ %@",QHName(slots[r]),p<0?@"":(periods[r]?@"每周":@"五小时"),balance?:remain.text];
        track.hidden=balance!=nil||p==-2;track.frame=CGRectMake(pad,top+30*k,width-2*pad,2*k);track.layer.cornerRadius=k;
        UIView *fill=track.subviews.firstObject;fill.backgroundColor=tint;fill.frame=CGRectMake(0,0,(width-2*pad)*MAX(0,p)/100.0,2*k);fill.layer.cornerRadius=k;
    }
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
    int slots[QHRowCapacity],pct[QHRowCapacity],periods[QHRowCapacity],times[QHRowCapacity],count=0;
    int week=-1,weekETA=-1;
    NSString *money[QHRowCapacity]={nil};
    for(int slot=0;slot<8;slot++) {
        uint64_t data=0;
        if(!(word&(1ULL<<slot))||_slots[slot]<0||notify_get_state(_slots[slot],&data)!=0||!data)continue;
        uint64_t age=(now-(data>>42))&0x3fffffULL;
        uint64_t maxAge=(style&(1ULL<<54))?60:15;
        if(age>=maxAge)continue;
        _old[slot]=age>=15;
        int period=turn%2,minutes=-1,val=-1;
        if(slot<3){
            if(slot==QHClaudeSlot){
                period=0;
                val=QHValue(data,now,0,&minutes);
                week=QHValue(data,now,1,&weekETA);
                if(val<0){period=1;val=week;minutes=weekETA;week=-1;}
            }else{
                val=QHValue(data,now,period,&minutes);
                if(val<0){period=1-period;val=QHValue(data,now,period,&minutes);}
            }
            if(val<0)continue;
        }else{
            int unit=(data>>40)&3;
            if(unit!=1&&unit!=2)continue;
            int64_t cents=(int64_t)(data&0xffffffffffULL);
            if(cents&(1LL<<39))cents-=1LL<<40;
            money[count]=[NSString stringWithFormat:@"%@ %.2f",unit==1?@"USD":@"CNY",cents/100.0];
        }
        slots[count]=slot;pct[count]=val;periods[count]=period;times[count]=minutes;count++;
    }
    if(!count){
        if(self.resumePending)os_log(OS_LOG_DEFAULT,"QuotaHUD: waiting for fresh data");
        self.resumePending=NO;self.win.hidden=YES;return;
    }
    if(self.resumePending){
        os_log(OS_LOG_DEFAULT,"QuotaHUD: unlocked, restoring valid rows");
        self.resumePending=NO; self.dragging=NO;
    }
    int idx=(turn/2)%count,i=periods[idx],eta=times[idx],p=pct[idx];
    if(!self.win)[self makeWindow];
    if(!self.win)return;
    NSTimeInterval uptime=NSProcessInfo.processInfo.systemUptime;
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
    CGRect geometry=[self screenBox];
    if(self.geometryKnown && !CGRectEqualToRect(geometry,self.previousBox)) {
        // Preserve the side; only remap vertical position to the new screen.
        CGFloat oldTravel=MAX(1,CGRectGetHeight(self.previousBox)-82-CGRectGetHeight(self.win.frame));
        CGFloat fraction=MAX(0,MIN(1,(self.expandedOrigin.y-CGRectGetMinY(self.previousBox)-48)/oldTravel));
        CGFloat newTravel=MAX(0,CGRectGetHeight(geometry)-82-CGRectGetHeight(self.win.frame));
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
    CGFloat width=self.compact?MAX(44,52*scale):MIN(CGRectGetWidth(box)-6,224*scale);
    CGFloat height=self.compact?MAX(48,56*scale):90*scale;
    BOOL stacked=!self.compact && count>1;
    int pin=(int)((style>>57)&15)-1;
    unsigned subset=(style&(1ULL<<52)) ? (unsigned)(((style>>57)&127)|(((style>>51)&1)<<7)) : ((pin>=0&&pin<8)?1U<<pin:0);
    BOOL pinned=self.compact&&subset!=0;
    BOOL missing=NO;
    if(pinned){
        int ns[8],np[8],nper[8],nt[8],n=0;
        NSString * __strong nm[8]={nil};
        for(int vendor=0;vendor<8;vendor++)if(subset&(1U<<vendor)){
            ns[n]=vendor;np[n]=-2;nper[n]=0;nt[n]=-1;
            for(int row=0;row<count;row++)if(slots[row]==vendor){
                np[n]=pct[row];nper[n]=periods[row];nt[n]=times[row];nm[n]=money[row];break;
            }
            if(np[n]==-2)_old[vendor]=NO;
            n++;
        }
        for(int row=0;row<n;row++){slots[row]=ns[row];pct[row]=np[row];periods[row]=nper[row];times[row]=nt[row];money[row]=nm[row];}
        count=n;idx=0;pin=slots[0];i=periods[0];eta=times[0];p=pct[0];missing=p==-2;
    }
    BOOL narrow=self.compact&&(style&(1ULL<<53));
    BOOL dockAll=self.compact&&count>1&&(pinned||(style&(1ULL<<55)));
    // Choose vendors first. Fan out Claude only after pinning and rotation,
    // so the two windows always stay together without extra rotation slots.
    if(self.compact&&!dockAll){
        slots[0]=slots[idx];pct[0]=missing?-2:p;periods[0]=i;times[0]=eta;
        money[0]=missing?nil:money[idx];count=1;idx=0;
    }
    if(week>=0&&count<QHRowCapacity){
        for(int r=0;r<count;r++)if(slots[r]==QHClaudeSlot&&pct[r]>=0&&periods[r]==0){
            for(int j=count;j>r+1;j--){
                slots[j]=slots[j-1];pct[j]=pct[j-1];periods[j]=periods[j-1];
                times[j]=times[j-1];money[j]=money[j-1];
            }
            slots[r+1]=QHClaudeSlot;pct[r+1]=week;periods[r+1]=1;
            times[r+1]=weekETA;money[r+1]=nil;count++;break;
        }
    }
    stacked=!self.compact&&count>1;
    dockAll=self.compact&&count>1;
    BOOL narrowRows=narrow;
    if(dockAll){width=MAX(66,86*scale);height=MIN(CGRectGetHeight(box)-84,count*42*scale);}
    if(narrowRows){width=MAX(34,42*scale);height=MIN(MAX(1,CGRectGetHeight(box)-82),count*MAX(28,34*scale));}
    if(stacked){width=MIN(CGRectGetWidth(box)-6,242*scale);height=MIN(CGRectGetHeight(box)-84,scale*(12+count*61));}
    self.win.alpha=alpha/100.0;
    CGRect frame=CGRectMake(self.expandedOrigin.x,self.expandedOrigin.y,width,height);
    if(self.compact)frame.origin.x=right?CGRectGetMaxX(box)-width:CGRectGetMinX(box);
    else if(self.expandedAnchor==1)frame.origin.x=CGRectGetMinX(box)+3;
    else if(self.expandedAnchor==2)frame.origin.x=CGRectGetMaxX(box)-width-3;
    self.win.frame=frame;[self clamp];
    self.win.layer.maskedCorners=!self.compact? (kCALayerMinXMinYCorner|kCALayerMaxXMinYCorner|kCALayerMinXMaxYCorner|kCALayerMaxXMaxYCorner) : (right?(kCALayerMinXMinYCorner|kCALayerMinXMaxYCorner):(kCALayerMaxXMinYCorner|kCALayerMaxXMaxYCorner));
    BOOL mini=self.compact;
    for(UIView *field in @[self.heading,self.label,self.dot,self.period,self.resetText,self.caption,self.used,self.track])field.hidden=stacked||dockAll||narrowRows;
    self.stack.hidden=!(stacked||dockAll||narrowRows);
    if(narrowRows){[self narrowRows:count slots:slots values:pct periods:periods balances:money color:color threshold:threshold width:width height:height];self.win.hidden=NO;return;}
    if(dockAll){[self dockRows:count slots:slots values:pct periods:periods balances:money color:color threshold:threshold width:width height:height];self.win.hidden=NO;return;}
    if(stacked){
        [self rows:count slots:slots values:pct periods:periods times:times balances:money color:color threshold:threshold width:width height:height];
        self.win.hidden=NO;return;
    }
    CGFloat k=width/(mini?52:224);
    if(missing){
        self.win.layer.cornerRadius=15*k;
        self.dot.hidden=self.period.hidden=self.resetText.hidden=self.used.hidden=self.caption.hidden=self.track.hidden=YES;
        self.heading.text=QHName(pin);self.heading.textColor=UIColor.systemGrayColor;
        self.heading.font=[UIFont systemFontOfSize:10*k weight:UIFontWeightBold];self.heading.textAlignment=NSTextAlignmentCenter;
        self.heading.frame=CGRectMake(3,4*k,width-6,18*k);
        self.label.text=@"待更新";self.label.textColor=UIColor.whiteColor;self.label.font=[UIFont systemFontOfSize:11*k];self.label.textAlignment=NSTextAlignmentCenter;
        self.label.frame=CGRectMake(3,20*k,width-6,21*k);self.label.accessibilityLabel=[QHName(pin) stringByAppendingString:@" 额度待更新"];
        self.win.hidden=NO;return;
    }
    UIColor *accent=p>=0&&p<=threshold?UIColor.systemOrangeColor:@[[UIColor colorWithRed:.39 green:.89 blue:.77 alpha:1],UIColor.systemBlueColor,UIColor.systemPurpleColor,UIColor.systemPinkColor][color];
    if(_old[slots[idx]])accent=UIColor.systemGrayColor;
    self.win.layer.cornerRadius=(mini?15:19)*k;
    self.dot.hidden=self.period.hidden=self.resetText.hidden=self.used.hidden=self.caption.hidden=mini;
    self.dot.backgroundColor=self.fill.backgroundColor=self.caption.textColor=accent;
    self.dot.frame=CGRectMake(14*k,15*k,6*k,6*k);self.dot.layer.cornerRadius=3*k;
    self.heading.text=_old[slots[idx]]?[QHName(slots[idx]) stringByAppendingString:@" · 旧"]:QHName(slots[idx]);
    self.heading.textColor=mini?self.period.textColor:UIColor.whiteColor;
    self.heading.font=[UIFont systemFontOfSize:(mini?10:12)*k weight:UIFontWeightBold];
    self.heading.frame=mini?CGRectMake(3,4*k,width-6,18*k):CGRectMake(26*k,6*k,54*k,24*k);
    self.heading.textAlignment=self.label.textAlignment=mini?NSTextAlignmentCenter:NSTextAlignmentLeft;
    self.period.text=i?@"每周":@"5 小时";
    self.period.font=self.resetText.font=[UIFont systemFontOfSize:11*k];
    self.period.frame=CGRectMake(83*k,6*k,34*k,24*k);
    self.resetText.frame=CGRectMake(118*k,6*k,92*k,24*k);
    self.resetText.text=eta<0?@"":(eta>=1440?[NSString stringWithFormat:@"%d天%d时后重置",eta/1440,eta%1440/60]:[NSString stringWithFormat:@"%d时%d分后重置",eta/60,eta%60]);
    self.label.font=[UIFont monospacedDigitSystemFontOfSize:(mini?12:27)*k weight:UIFontWeightBold];
    self.label.text=mini?[NSString stringWithFormat:@"%@ %d%%",i?@"周":@"5h",p]:[NSString stringWithFormat:@"%d%%",p];
    CGFloat num=MIN(88*k,ceil([self.label sizeThatFits:CGSizeMake(CGFLOAT_MAX,40*k)].width)+1);
    self.label.frame=mini?CGRectMake(3,20*k,width-6,21*k):CGRectMake(13*k,30*k,num,39*k);
    self.caption.text=@"剩余";self.caption.font=[UIFont systemFontOfSize:12*k weight:UIFontWeightSemibold];self.caption.frame=CGRectMake(20*k+num,42*k,28*k,23*k);
    self.used.font=[UIFont monospacedDigitSystemFontOfSize:13*k weight:UIFontWeightMedium];
    self.used.text=[NSString stringWithFormat:@"已用 %d%%",100-p];self.used.frame=CGRectMake(138*k,41*k,72*k,24*k);
    CGFloat pad=(mini?7:14)*k,h=(mini?3:5)*k;
    self.track.frame=CGRectMake(pad,height-(mini?11:16)*k,width-2*pad,h);self.track.layer.cornerRadius=h/2;
    CGFloat filled=(width-2*pad)*MAX(0,p)/100.0;
    self.fill.frame=CGRectMake(0,0,filled,h);self.fill.layer.cornerRadius=MIN(h,filled)/2;
    self.label.accessibilityLabel=[NSString stringWithFormat:@"%@，%@，已用百分之%d，剩余百分之%d",self.heading.text,self.period.text,100-p,p];
    if(money[idx]){
        self.period.text=@"余额";self.caption.hidden=self.used.hidden=self.track.hidden=YES;
        self.label.text=money[idx];self.label.accessibilityLabel=[NSString stringWithFormat:@"%@ 余额 %@",self.heading.text,money[idx]];
        if(!mini)self.label.frame=CGRectMake(13*k,30*k,width-26*k,45*k);
    }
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
        if(self.resumePending || (self.win && !self.win.hidden))[self render];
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
