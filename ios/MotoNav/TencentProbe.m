// 腾讯骑行红绿灯验证：只读回调，不改任何现有导航/地图逻辑。
// 参考：iOS 导航 SDK 7.11.x —— TNKRideNavManager + TNKRideNavDelegate
//       rideNavManager:didUpdateTrafficLightCountdownInfo:（7.11.0 新增）
#import "TencentProbe.h"
#import <TencentNavKit/TencentNavKit.h>
#import <QMapKit/QMapKit.h>

@interface TencentProbe () <TNKRideNavDelegate>
@property (nonatomic, readwrite) BOOL running;
@property (nonatomic, assign) NSInteger lightCount;
@end

@implementation TencentProbe

+ (instancetype)shared {
    static TencentProbe *s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[TencentProbe alloc] init]; });
    return s;
}

- (void)emit:(NSString *)line {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.onLog) self.onLog(line);
    });
}

- (nullable NSString *)prepareWithKey:(NSString *)key {
    if (key.length == 0) return @"先填腾讯 Key";
    // 隐私合规必须在任何导航能力之前调（导航 SDK 与地图 SDK 都要）
    [[QMapServices sharedServices] setPrivacyAgreement:YES];
    [[TNKNavServices sharedServices] setPrivacyAgreement:YES];
    [QMapServices sharedServices].APIKey = key;
    [TNKNavServices sharedServices].key = key;
    [[TNKRideNavManager sharedInstance] registerNavDelegate:self];
    [self emit:[NSString stringWithFormat:@"SDK 版本 %@", [[TNKNavServices sharedServices] sdkVersion]]];
    return nil;
}

- (void)startFromLat:(double)fromLat
             fromLng:(double)fromLng
               toLat:(double)toLat
               toLng:(double)toLng {
    TNKRideNavManager *m = [TNKRideNavManager sharedInstance];
    [m registerNavDelegate:self];
    // 选“电动自行车”更接近两轮摩托的使用场景；默认是自行车
    m.vehicleType = TNKRideVehicleTypeEBike;

    TNKSearchNavPoint *from = [[TNKSearchNavPoint alloc] init];
    from.coordinate = CLLocationCoordinate2DMake(fromLat, fromLng);
    TNKSearchNavPoint *to = [[TNKSearchNavPoint alloc] init];
    to.coordinate = CLLocationCoordinate2DMake(toLat, toLng);
    TNKRouteRequest *req = [[TNKRouteRequest alloc] init];
    req.origin = from;
    req.destination = to;

    self.lightCount = 0;
    self.running = YES;
    [self emit:@"开始骑行算路…"];
    __weak TencentProbe *weakSelf = self;
    [m searchRoutesWithRequest:req completion:^(TNKRideRouteSearchResult * _Nullable result, NSError * _Nullable error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error) {
                weakSelf.running = NO;
                [weakSelf emit:[NSString stringWithFormat:@"算路失败 code=%ld %@", (long)error.code, error.localizedDescription]];
                return;
            }
            [weakSelf emit:@"算路成功，开模拟导航"];
            m.locationSimulator.enabled = YES;      // 必须在导航开启前设置
            m.locationSimulator.simulationSpeed = 60;
            BOOL ok = [m startNavWithIndex:0];
            [weakSelf emit:[NSString stringWithFormat:@"startNavWithIndex:0 -> %@", ok ? @"YES" : @"NO"]];
        });
    }];
}

- (void)stop {
    [[TNKRideNavManager sharedInstance] stopNav];
    [[TNKRideNavManager sharedInstance] unregisterNavDelegate:self];
    self.running = NO;
    [self emit:@"已停止"];
}

#pragma mark - TNKRideNavDelegate

- (void)rideNavManagerDidStart:(TNKRideNavManager *)manager {
    [self emit:@"导航开始（模拟）"];
}

- (void)rideNavManagerDidStop:(TNKRideNavManager *)manager {
    self.running = NO;
    [self emit:@"导航结束"];
}

// 7.11.0 新增：骑行红绿灯倒计时数据回调（约每秒一次，按路口给）
- (void)rideNavManager:(TNKRideNavManager *)manager didUpdateTrafficLightCountdownInfo:(TNKNonMotorTrafficLightCountdownInfo *)info {
    self.lightCount++;
    [self emit:[NSString stringWithFormat:@"红绿灯 #%ld state=%ld countdown=%lds distance=%ldm (%.5f,%.5f)",
                 (long)self.lightCount, (long)info.state, (long)info.countdown, (long)info.distance,
                 info.coordinate.latitude, info.coordinate.longitude]];
}

@end
