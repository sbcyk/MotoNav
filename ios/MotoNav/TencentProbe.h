// 腾讯骑行红绿灯验证：独立探针，不参与现有高德导航链路。
// 只做一件事：用 TencentNavKit 起一条骑行模拟导航，把红绿灯倒计时回调转成日志给界面看。
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface TencentProbe : NSObject

+ (instancetype)shared NS_SWIFT_NAME(shared());

/// 模拟导航是否在跑
@property (nonatomic, readonly) BOOL running;

/// 日志回调（主线程）
@property (nonatomic, copy, nullable) void (^onLog)(NSString *line);

/// 设置 key + 隐私合规。返回非 nil 表示出错（直接把这句话显示出来）
- (nullable NSString *)prepareWithKey:(NSString *)key NS_SWIFT_NAME(prepare(key:));

/// 起一条从 (fromLat, fromLng) 到 (toLat, toLng) 的骑行路线并开模拟导航
- (void)startFromLat:(double)fromLat
             fromLng:(double)fromLng
               toLat:(double)toLat
               toLng:(double)toLng NS_SWIFT_NAME(start(fromLat:fromLng:toLat:toLng:));

/// 停止并注销回调
- (void)stop;

@end

NS_ASSUME_NONNULL_END
