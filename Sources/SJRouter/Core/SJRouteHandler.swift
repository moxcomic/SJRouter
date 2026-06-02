//
//  SJRouteHandler.swift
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

///
/// 路由处理者协议(注册能力).
///
/// 对齐 ObjC `<SJRouteHandler>`: 通过类型(而非实例)提供路由能力.
/// ObjC 版以 `+routePath` / `+multiRoutePath` / `+addRoutesToRouter:` 等可选类方法实现;
/// Swift 版以 `static` 方法 + 默认实现表达「可选」语义(默认实现表示「未提供」).
///
/// 去除了 ObjC 的 runtime 自动扫描(objc_copyImageNames 等私有 API),
/// 改为显式注册: 由调用方在启动时调用 `SJRouter.shared.register(handlerType:)`,
/// 或直接在 `addRoutesToRouter(_:)` 中调用 `router.addRoute(_:)` / `router.addInterceptor(_:)`.
///
/// 注意「可选能力」的表达方式(评审 high 修正):
///   - 注册期方法(routePath / multiRoutePath / addRoutesToRouter)给空默认实现, 缺省即「不提供」.
///   - **真正的处理能力**(handleRequest / instanceWithRequest)拆成无默认实现的独立子协议
///     `SJRouteHandling` / `SJInstanceProviding`. 是否响应由「类型是否遵循该子协议」真实决定,
///     用 `as? SJRouteHandling.Type` 探测, 等价 ObjC 的 `respondsToSelector:`,
///     消除了「忘记覆写布尔标记位 -> 已实现路由被静默跳过」的隐患.
///
@MainActor
public protocol SJRouteHandler {

    ///
    /// 方式一: 最灵活的注册方式. 注册期由 `SJRouter` 调用, 可在内部手动 addRoute / addInterceptor.
    ///
    /// 对应 ObjC: `+addRoutesToRouter:`.
    ///
    static func addRoutesToRouter(_ router: SJRouter)

    ///
    /// 方式二: 多路径注册. 返回的每个有效路径都会被映射到该类型.
    ///
    /// 对应 ObjC: `+multiRoutePath`.
    ///
    static func multiRoutePath() -> [String]

    ///
    /// 方式二: 单路径注册. 返回空串则忽略.
    ///
    /// 对应 ObjC: `+routePath`.
    ///
    static func routePath() -> String
}

// MARK: - 注册期方法的默认实现(表达 ObjC 的 @optional 语义)

public extension SJRouteHandler {

    static func addRoutesToRouter(_ router: SJRouter) {}

    static func multiRoutePath() -> [String] { [] }

    static func routePath() -> String { "" }
}

///
/// 「处理请求」能力(对应 ObjC `+handleRequest:topViewController:completionHandler:`).
///
/// 无默认实现: 类型遵循该协议即代表「真正实现了 handleRequest」.
/// `SJRouter` 通过 `handlerType as? SJRouteHandling.Type` 做真实能力探测,
/// 不再依赖手动布尔标记位, 因此不存在「忘记标记 -> 静默走 unhandled」的问题.
///
@MainActor
public protocol SJRouteHandling: SJRouteHandler {

    ///
    /// 处理某个请求(`SJRouter.handleRequest(_:completionHandler:)` 触发).
    ///
    /// 对应 ObjC: `+handleRequest:topViewController:completionHandler:`.
    ///
    static func handleRequest(_ request: SJRouteRequest, topViewController: SJViewController?, completionHandler: SJCompletionHandler?)
}

///
/// 「获取实例」能力(对应 ObjC `+instanceWithRequest:completionHandler:`).
///
/// 无默认实现: 类型遵循该协议即代表「真正实现了 instanceWithRequest」.
/// `SJRouter` 通过 `handlerType as? SJInstanceProviding.Type` 做真实能力探测.
///
@MainActor
public protocol SJInstanceProviding: SJRouteHandler {

    ///
    /// 获取某个实例(`SJRouter.instanceWithRequest(_:completionHandler:)` 触发).
    ///
    /// 对应 ObjC: `+instanceWithRequest:completionHandler:`.
    ///
    static func instanceWithRequest(_ request: SJRouteRequest, completionHandler: SJCompletionHandler?)
}

// MARK: - 内部统一分发抽象
//
// 取代 ObjC 中基于 SEL + respondsToSelector: 的动态分发.
// handlersM 的 value 在 ObjC 里既可能是「类对象」也可能是「SJRouteObject 实例」,
// 这里用 enum 统一, 由 SJRouter 在分发时按需调用.

/// 路由表中存储的处理者(取代 ObjC `id<SJRouteHandler>`, 可为类型或 SJRouteObject 实例).
enum SJStoredHandler {
    /// 由类型(遵守 SJRouteHandler 的类型)提供处理.
    case type(SJRouteHandler.Type)
    /// 由 SJRouteObject 实例提供处理.
    case object(SJRouteObject)
}

extension SJStoredHandler {

    /// 是否能响应 `handleRequest`(对齐 ObjC `respondsToSelector:sel_handler_v2`).
    ///
    /// 通过 `as? SJRouteHandling.Type` 做真实的协议遵循探测, 而非布尔标记位.
    @MainActor
    var respondsToHandleRequest: Bool {
        switch self {
        case .type(let t): return (t as? SJRouteHandling.Type) != nil
        case .object: return true // SJRouteObject 始终实现 handleRequest.
        }
    }

    /// 是否能响应 `instanceWithRequest`(对齐 ObjC `respondsToSelector:sel_instance`).
    ///
    /// 通过 `as? SJInstanceProviding.Type` 做真实的协议遵循探测, 而非布尔标记位.
    @MainActor
    var respondsToInstance: Bool {
        switch self {
        case .type(let t): return (t as? SJInstanceProviding.Type) != nil
        case .object: return true // SJRouteObject 始终实现 instanceWithRequest.
        }
    }

    @MainActor
    func handleRequest(_ request: SJRouteRequest, topViewController: SJViewController?, completionHandler: SJCompletionHandler?) {
        switch self {
        case .type(let t):
            // 只有遵循 SJRouteHandling 的类型才有 handleRequest 实现.
            (t as? SJRouteHandling.Type)?.handleRequest(request, topViewController: topViewController, completionHandler: completionHandler)
        case .object(let o):
            o.handleRequest(request, topViewController: topViewController, completionHandler: completionHandler)
        }
    }

    @MainActor
    func instanceWithRequest(_ request: SJRouteRequest, completionHandler: SJCompletionHandler?) {
        switch self {
        case .type(let t):
            (t as? SJInstanceProviding.Type)?.instanceWithRequest(request, completionHandler: completionHandler)
        case .object(let o):
            o.instanceWithRequest(request, completionHandler: completionHandler)
        }
    }
}

// MARK: - UIViewController 类型别名(Foundation-only 包在非 UIKit 平台仍可编译)

#if canImport(UIKit)
/// iOS 上即 `UIViewController`.
public typealias SJViewController = UIViewController
#else
/// 非 UIKit 平台的占位类型, 使源码在纯 Foundation 环境下仍可编译.
public typealias SJViewController = NSObject
#endif

