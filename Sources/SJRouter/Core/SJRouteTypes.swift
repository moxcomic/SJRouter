//
//  SJRouteTypes.swift
//  SJRouter
//
//  Created by 畅三江 on 2018/9/14.
//
//  https://github.com/changsanjiang/SJRouter
//
//  QQ群: 930508201
//
//  Email: changsanjiang@gmail.com
//

import Foundation

// MARK: - 闭包类型别名(对齐 ObjC 的 block typedef)

/// 路由参数类型.
///
/// ObjC 版本中 `SJParameters` 定义为 `id`(通常是 `NSDictionary<NSString *, id>`).
/// Swift 版本统一为字符串键的字典, 以匹配真实使用方式(URL 查询串 / 手动参数字典).
public typealias SJParameters = [String: Any]

/// 完成回调.
///
/// 对应 ObjC: `typedef void(^SJCompletionHandler)(id result, NSError *error);`
/// `result` 通常是创建出来的 `UIViewController` 实例; `error` 为错误信息.
public typealias SJCompletionHandler = (_ result: Any?, _ error: Error?) -> Void

/// 创建实例的 block.
///
/// 对应 ObjC: `typedef void(^SJCreateInstanceBlock)(SJRouteRequest *request, SJCompletionHandler completionHandler);`
/// 负责创建目标对象, 并通过 `completionHandler(instance, error)` 回传(支持异步).
///
/// 注意: 该 block 内部调用的 `completionHandler` 最终会切回主线程执行
/// (由 `SJRouteObject` 内部保证), 与 ObjC 版「completionHandler 可在网络回调的后台线程触发」兼容.
public typealias SJCreateInstanceBlock = (_ request: SJRouteRequest, _ completionHandler: SJCompletionHandler?) -> Void

/// 拦截器决策回调.
///
/// 对应 ObjC: `typedef void(^SJRouterInterceptionPolicyDecisionHandler)(SJRouterInterceptionPolicy policy);`
///
/// 注意: 该回调可在任意线程被调用(例如异步登录校验的后台回调),
/// `SJRouter` 内部会负责切回主线程继续分发, 与 ObjC 版行为一致.
public typealias SJRouterInterceptionPolicyDecisionHandler = (_ policy: SJRouterInterceptionPolicy) -> Void

/// 拦截器 handler.
///
/// 对应 ObjC: `typedef void(^SJRouteInterceptHandler)(SJRouteRequest *request, SJRouterInterceptionPolicyDecisionHandler decisionHandler);`
public typealias SJRouteInterceptHandler = (_ request: SJRouteRequest, _ decisionHandler: @escaping SJRouterInterceptionPolicyDecisionHandler) -> Void

// MARK: - 枚举(对齐 ObjC NS_ENUM)

/// 拦截策略.
///
/// 对应 ObjC: `SJRouterInterceptionPolicy`.
/// 原始值与 ObjC 保持一致(Cancel = 0, Allow = 1), 以兼容 `@objc` 调用方.
@objc(SJRouterInterceptionPolicy)
public enum SJRouterInterceptionPolicy: UInt, Sendable {
    /// 取消此次路由.
    case cancel = 0
    /// 允许此次路由.
    case allow = 1
}

/// 转场模式.
///
/// 对应 ObjC: `SJViewControllerTransitionMode`.
/// 原始值与 ObjC 保持一致(Navigation = 0, Modal = 1).
@objc(SJViewControllerTransitionMode)
public enum SJViewControllerTransitionMode: UInt, Sendable {
    /// push
    case navigation = 0
    /// present
    case modal = 1
}

// MARK: - 主线程调度辅助

///
/// 在主线程执行闭包.
///
/// 用于桥接「ObjC 版无线程约束的回调」与「Swift 主线程隔离的后续逻辑」:
///   - 若当前已在主线程, 直接同步执行(保持 ObjC 版「在主线程调用时同步分发」的时序).
///   - 否则切回主线程异步执行(避免 `MainActor.assumeIsolated` 在后台线程 trap 崩溃).
///
/// 这样既消除了后台线程触发回调时的确定性崩溃, 又在主线程路径上保持同步语义.
@inline(__always)
func sj_runOnMain(_ work: @escaping @MainActor () -> Void) {
    if Thread.isMainThread {
        // 已在主线程: 安全断言并同步执行(等价 ObjC 同步分发时序).
        MainActor.assumeIsolated {
            work()
        }
    } else {
        // 后台线程: 切回主线程异步执行(对齐「回调最终在主线程」的文档约定).
        DispatchQueue.main.async {
            work()
        }
    }
}

