//
//  SJRouter.swift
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
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 回调类型(对齐 ObjC block typedef)

///
/// `instanceWithRequest(_:completionHandler:)` 无对应 handler 时的回调.
///
/// 对应 ObjC: `SJRouterUnableToGetAnInstanceCallback`.
///
public typealias SJRouterUnableToGetAnInstanceCallback = (_ request: SJRouteRequest, _ completionHandler: SJCompletionHandler?) -> Void

///
/// `handleRequest(_:completionHandler:)` 无对应 handler 时的回调.
///
/// 对应 ObjC: `SJRouterUnhandledCallback`.
///
public typealias SJRouterUnhandledCallback = (_ request: SJRouteRequest, _ topViewController: SJViewController?, _ completionHandler: SJCompletionHandler?) -> Void

///
/// 路由引擎核心(全局单例).
///
/// 对应 ObjC `SJRouter`. 管理路由注册、分发与拦截.
///
/// 与 ObjC 版的差异(按硬约束):
///   - 去除了 runtime 自动扫描(objc_copyImageNames / IMP 调用 / respondsToSelector),
///     改为显式注册 `register(handlerType:)`(以及 handler 内部的 addRoute / addInterceptor).
///   - `@MainActor` 隔离, 保证路由表读写无数据竞争(满足 Swift 6 严格并发).
///   - 拦截器决策回调 / 实例创建回调若在后台线程触发, 会被安全切回主线程执行,
///     不再像直接 `assumeIsolated` 那样崩溃(见 `sj_runOnMain`).
///
@MainActor
@objc(SJRouter)
public final class SJRouter: NSObject {

    /// 全局单例.
    ///
    /// 对应 ObjC: `+shared`.
    @objc public static let shared = SJRouter()

    // MARK: 路由表(受 @MainActor 保护)

    /// 路由表: path -> 处理者(类型或 SJRouteObject 实例).
    /// 对应 ObjC `handlersM`.
    private var handlers: [String: SJStoredHandler] = [:]

    /// 拦截器表: path -> 拦截器(每路径最多一个).
    /// 对应 ObjC `interceptors`.
    private var interceptors: [String: SJRouteInterceptor] = [:]

    // MARK: 回调

    /// `instanceWithRequest` 无 handler 时回调.
    /// 对应 ObjC: `unableToGetAnInstanceCallback`.
    public var unableToGetAnInstanceCallback: SJRouterUnableToGetAnInstanceCallback?

    /// `handleRequest` 无 handler 时回调.
    /// 对应 ObjC: `unhandledCallback`.
    public var unhandledCallback: SJRouterUnhandledCallback?

    private override init() {
        super.init()
    }

    // MARK: - 注册

    ///
    /// 注册一个遵守 `SJRouteHandler` 的类型(取代 ObjC 的 runtime 自动扫描).
    ///
    /// 注册时依次处理三种方式(与 ObjC 初始化扫描顺序一致):
    ///   1. `routePath()`: 非空则映射 path -> 类型.
    ///   2. 否则 `multiRoutePath()`: 逐个有效 path 映射 -> 类型.
    ///   3. 无论上面是否命中, `addRoutesToRouter(_:)` 都会被调用(对齐 ObjC: path/multiPath 与 addRoutes 是并行的两段 if).
    ///
    /// 注意: ObjC 中 routePath 与 multiRoutePath 是 `if / else if` 关系(routePath 优先);
    /// addRoutesToRouter 是独立的 `if`, 总会尝试调用.
    ///
    public func register(handlerType: SJRouteHandler.Type) {
        let single = handlerType.routePath()
        if !single.isEmpty {
            handlers[single] = .type(handlerType)
        } else {
            for path in handlerType.multiRoutePath() where !path.isEmpty {
                handlers[path] = .type(handlerType)
            }
        }
        // 对齐 ObjC: addRoutesToRouter 是独立 if, 与上面互不排斥.
        handlerType.addRoutesToRouter(self)
    }

    ///
    /// `@objc` 注册入口: 注册一个类(对齐 ObjC `<SJRouteHandler>` 类的迁移路径).
    ///
    /// 取代 ObjC 的 runtime 自动扫描. 内部用 `as? SJRouteHandler.Type` 做真实协议探测:
    ///   - 类(在 Swift 侧)遵循 `SJRouteHandler` 才会被注册, 否则忽略.
    ///
    /// 迁移说明(评审 high):
    ///   - 纯 ObjC 且仅遵守 ObjC `<SJRouteHandler>` 协议的类**无法**通过该入口注册
    ///     (Swift `SJRouteHandler` 是 `@MainActor` Swift 协议, ObjC 类无法遵循).
    ///     这类模块应改用命令式 `addRoute(_:)`, 或将注册逻辑迁移为 Swift 后用 `register(handlerType:)`.
    ///   - 该入口主要服务于混编工程中以 Swift 实现 `SJRouteHandler` 的类型.
    ///
    @objc(registerHandler:)
    public func registerHandler(_ cls: AnyClass) {
        guard let handlerType = cls as? SJRouteHandler.Type else {
            #if DEBUG
            print("\n(-_-) registerHandler: \(cls) 未遵循 Swift 协议 SJRouteHandler, 已忽略. 纯 ObjC <SJRouteHandler> 类请改用 addRoute: 注册.")
            #endif
            return
        }
        register(handlerType: handlerType)
    }

    ///
    /// 手动添加路由.
    ///
    /// 对应 ObjC: `-addRoute:`. 遍历 object.paths, 全部映射到该 object.
    /// 注意: 为线程安全应总是在 `addRoutesToRouter(_:)` 中或主线程调用.
    ///
    @objc(addRoute:)
    public func addRoute(_ object: SJRouteObject?) {
        guard let object else { return }
        for path in object.paths {
            handlers[path] = .object(object)
        }
    }

    ///
    /// 添加拦截器.
    ///
    /// 对应 ObjC: `-addInterceptor:`. 每个 path 只能有一个拦截器, 重复设置会被替换.
    ///
    @objc(addInterceptor:)
    public func addInterceptor(_ interceptor: SJRouteInterceptor?) {
        guard let interceptor, let paths = interceptor.paths else { return }
        for path in paths {
            #if DEBUG
            if let oldValue = interceptors[path] {
                // 对齐 ObjC: 打印旧/新拦截器指针地址, 便于调试定位被替换的拦截器.
                let oldAddr = Unmanaged.passUnretained(oldValue).toOpaque()
                let newAddr = Unmanaged.passUnretained(interceptor).toOpaque()
                print("\n(-_-) The interceptor was replaced: \"\(path)\" => ([\(oldAddr)] to [\(newAddr)])")
            }
            #endif
            interceptors[path] = interceptor
        }
    }

    // MARK: - 分发: 获取实例

    ///
    /// 获取某个实例.
    ///
    /// 对应 ObjC: `-instanceWithRequest:completionHandler:`.
    /// 流程: 先查拦截器, policy 为 allow 才继续; 否则取消(不调用 handler).
    ///
    /// 回调时机(评审 critical 修正):
    ///   拦截器 decisionHandler 可能在后台线程触发(如异步登录校验), 这里用 `sj_runOnMain`
    ///   而非 `assumeIsolated`: 已在主线程则同步继续分发(保持 ObjC 同步时序),
    ///   否则切回主线程异步执行, 避免后台线程触发 decisionHandler 时崩溃.
    ///
    @objc(instanceWithRequest:completionHandler:)
    public func instanceWithRequest(_ request: SJRouteRequest?, completionHandler: SJCompletionHandler?) {
        guard let request else { return }
        if let interceptor = interceptor(forRoutePath: request.requestPath), let handler = interceptor.handler {
            handler(request) { [weak self] policy in
                sj_runOnMain {
                    if policy == .allow {
                        self?._instanceWithRequest(request, completionHandler: completionHandler)
                    }
                }
            }
        } else {
            _instanceWithRequest(request, completionHandler: completionHandler)
        }
    }

    // MARK: - 分发: 处理请求

    ///
    /// 处理某个请求(创建实例 + 转场).
    ///
    /// 对应 ObjC: `-handleRequest:completionHandler:`.
    /// 流程同上, 拦截器放行后走 `_handleRequest`.
    ///
    @objc(handleRequest:completionHandler:)
    public func handleRequest(_ request: SJRouteRequest?, completionHandler: SJCompletionHandler?) {
        guard let request else { return }
        if let interceptor = interceptor(forRoutePath: request.requestPath), let handler = interceptor.handler {
            handler(request) { [weak self] policy in
                sj_runOnMain {
                    if policy == .allow {
                        self?._handleRequest(request, completionHandler: completionHandler)
                    }
                }
            }
        } else {
            _handleRequest(request, completionHandler: completionHandler)
        }
    }

    // MARK: - 可达性

    ///
    /// 是否可以处理某个路径.
    ///
    /// 对应 ObjC: `-canHandleRoutePath:`.
    ///
    @objc(canHandleRoutePath:)
    public func canHandleRoutePath(_ routePath: String) -> Bool {
        handler(forRoutePath: routePath) != nil
    }

    // MARK: - 私有

    /// 对应 ObjC: `-_handlerForRoutePath:`. path 为空字符串/nil 返回 nil.
    private func handler(forRoutePath path: String?) -> SJStoredHandler? {
        guard let path, !path.isEmpty else { return nil }
        return handlers[path]
    }

    /// 对应 ObjC: `-_interceptorForRoutePath:`. path 为空字符串/nil 返回 nil.
    private func interceptor(forRoutePath path: String?) -> SJRouteInterceptor? {
        guard let path, !path.isEmpty else { return nil }
        return interceptors[path]
    }

    #if DEBUG
    /// 评审 high 修正: 自动扫描注册被移除后, 路由表为空但发生 route 请求是最隐蔽的漏注册回归.
    /// 在 DEBUG 期对此告警, 帮助尽早发现「忘记调用 register / addRoute」的问题.
    private func warnIfRoutesEmpty(for request: SJRouteRequest) {
        if handlers.isEmpty {
            print("\n(-_-) 路由表为空, 但收到 route 请求: [\(request.description)]. 是否忘记在启动时调用 SJRouter.shared.register(handlerType:) / addRoute(_:)?")
        }
    }
    #endif

    /// 对应 ObjC: `-_instanceWithRequest:completionHandler:`.
    private func _instanceWithRequest(_ request: SJRouteRequest, completionHandler: SJCompletionHandler?) {
        #if DEBUG
        warnIfRoutesEmpty(for: request)
        #endif
        if let handler = handler(forRoutePath: request.requestPath), handler.respondsToInstance {
            handler.instanceWithRequest(request, completionHandler: completionHandler)
        } else {
            #if DEBUG
            print("\n(-_-) unable to get an instance: [\(request.description)]")
            #endif
            unableToGetAnInstanceCallback?(request, completionHandler)
        }
    }

    /// 对应 ObjC: `-_handleRequest:completionHandler:`.
    /// 优先 v2(handleRequest:topViewController:completionHandler:); SJRouteObject 始终响应 v2.
    /// (ObjC 的 v1 deprecated fallback 仅针对老式 handler 类, Swift 协议无此 deprecated 形态, 因此不再保留.)
    private func _handleRequest(_ request: SJRouteRequest, completionHandler: SJCompletionHandler?) {
        #if DEBUG
        warnIfRoutesEmpty(for: request)
        #endif
        if let handler = handler(forRoutePath: request.requestPath), handler.respondsToHandleRequest {
            handler.handleRequest(request, topViewController: SJRouter.topViewController(), completionHandler: completionHandler)
        } else {
            #if DEBUG
            print("\n(-_-) Unhandled request: [\(request.description)]")
            #endif
            unhandledCallback?(request, SJRouter.topViewController(), completionHandler)
        }
    }

    // MARK: - 顶层 ViewController

    ///
    /// 获取当前栈顶的 ViewController.
    ///
    /// 对应 ObjC 静态函数 `_sj_get_top_view_controller()`: 递归遍历
    /// keyWindow.rootViewController(Navigation -> top, TabBar -> selected, presented -> presented).
    ///
    public static func topViewController() -> SJViewController? {
        #if canImport(UIKit)
        var vc = keyWindow()?.rootViewController
        while vc is UINavigationController
                || vc is UITabBarController
                || vc?.presentedViewController != nil {
            if let nav = vc as? UINavigationController {
                vc = nav.topViewController
            }
            if let tab = vc as? UITabBarController {
                vc = tab.selectedViewController
            }
            if let presented = vc?.presentedViewController {
                vc = presented
            }
        }
        return vc
        #else
        return nil
        #endif
    }

    #if canImport(UIKit)
    /// 获取 keyWindow(iOS 15 下用 connectedScenes 取代废弃的 `UIApplication.keyWindow`).
    private static func keyWindow() -> UIWindow? {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            if let key = windowScene.windows.first(where: { $0.isKeyWindow }) {
                return key
            }
        }
        // 退化处理: 取第一个 windowScene 的第一个 window.
        return UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first
    }
    #endif
}

// MARK: - @objc 回调兼容入口
//
// 改用 @objc 计算属性(评审 medium 修正), 让桥接头生成真正的 @property,
// 从而 ObjC 调用方可用点语法读写: router.unhandledCallback = ^{} / router.unableToGetAnInstanceCallback.

extension SJRouter {

    /// `@objc` 版 `unableToGetAnInstanceCallback` 属性.
    /// 对齐 ObjC `@property (copy, nullable) SJRouterUnableToGetAnInstanceCallback unableToGetAnInstanceCallback`.
    @objc(unableToGetAnInstanceCallback)
    public var unableToGetAnInstanceCallbackForObjC: ((SJRouteRequest, SJCompletionHandler?) -> Void)? {
        get { unableToGetAnInstanceCallback }
        set { unableToGetAnInstanceCallback = newValue }
    }

    /// `@objc` 版 `unhandledCallback` 属性.
    /// 对齐 ObjC `@property (copy, nullable) SJRouterUnhandledCallback unhandledCallback`.
    @objc(unhandledCallback)
    public var unhandledCallbackForObjC: ((SJRouteRequest, SJViewController?, SJCompletionHandler?) -> Void)? {
        get { unhandledCallback }
        set { unhandledCallback = newValue }
    }
}

