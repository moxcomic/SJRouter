//
//  SJRouteInterceptor.swift
//  SJRouter
//
//  Created by 畅三江 on 2020/4/11.
//
//  https://github.com/changsanjiang/SJRouter
//
//  QQ群: 930508201
//
//  Email: changsanjiang@gmail.com
//

import Foundation

///
/// 路由拦截器.
///
/// 对应 ObjC `SJRouteInterceptor`. 在路由分发前对请求进行检查/修改/放行/取消.
/// 每个 path 最多一个拦截器(重复注册会被覆盖).
///
/// 线程模型: `@MainActor`, 与 `SJRouter` 一致.
///
@MainActor
@objc(SJRouteInterceptor)
public final class SJRouteInterceptor: NSObject {

    /// 监听的路径列表.
    ///
    /// 对应 ObjC: `@property (copy, nullable) NSArray<NSString *> *paths`. 通过下方 `@objc` 计算属性
    /// `paths` 对 ObjC 暴露(可读可写).
    public var paths: [String]?

    /// 拦截 handler.
    ///
    /// 对应 ObjC: `@property (copy, nullable) SJRouteInterceptHandler handler`. 通过下方 `@objc` 计算属性
    /// `handler` 对 ObjC 暴露(可读可写).
    public var handler: SJRouteInterceptHandler?

    // MARK: 初始化

    ///
    /// 多路径初始化.
    ///
    /// 对应 ObjC: `-initWithPaths:handler:`.
    ///
    public init(paths: [String], handler: @escaping SJRouteInterceptHandler) {
        self.paths = paths
        self.handler = handler
        super.init()
    }

    ///
    /// 单路径初始化.
    ///
    /// 对应 ObjC: `-initWithPath:handler:` —— 内部转换为 `[path]` 调用多路径版.
    /// ObjC 中 `path ?: @""`, 这里以非可选 String 入参, 等价处理.
    ///
    public convenience init(path: String, handler: @escaping SJRouteInterceptHandler) {
        self.init(paths: [path], handler: handler)
    }

    // MARK: 工厂方法(对齐 ObjC 类方法)

    /// 对应 ObjC: `+interceptorWithPaths:handler:`.
    public static func interceptor(paths: [String], handler: @escaping SJRouteInterceptHandler) -> SJRouteInterceptor {
        SJRouteInterceptor(paths: paths, handler: handler)
    }

    /// 对应 ObjC: `+interceptorWithPath:handler:`.
    public static func interceptor(path: String, handler: @escaping SJRouteInterceptHandler) -> SJRouteInterceptor {
        SJRouteInterceptor(path: path, handler: handler)
    }
}

// MARK: - @objc 兼容入口

extension SJRouteInterceptor {

    /// `@objc` 版 `paths` 属性(对齐 ObjC `@property (copy, nullable) NSArray<NSString *> *paths`).
    /// 支持点语法读写: `interceptor.paths` / `interceptor.paths = @[...]`.
    @objc(paths)
    public var pathsForObjC: [String]? {
        get { paths }
        set { paths = newValue }
    }

    /// `@objc` 版 `handler` 属性(对齐 ObjC `@property (copy, nullable) SJRouteInterceptHandler handler`).
    /// 支持点语法读写: `interceptor.handler` / `interceptor.handler = ^...`.
    @objc(handler)
    public var handlerForObjC: SJRouteInterceptHandler? {
        get { handler }
        set { handler = newValue }
    }

    /// `@objc` 版多路径初始化器.
    @objc(initWithPaths:handler:)
    public convenience init(objcPaths paths: [String], handler: @escaping SJRouteInterceptHandler) {
        self.init(paths: paths, handler: handler)
    }

    /// `@objc` 版单路径初始化器.
    @objc(initWithPath:handler:)
    public convenience init(objcPath path: String, handler: @escaping SJRouteInterceptHandler) {
        self.init(path: path, handler: handler)
    }

    /// `@objc` 版多路径工厂方法.
    @objc(interceptorWithPaths:handler:)
    public static func objc_interceptor(paths: [String], handler: @escaping SJRouteInterceptHandler) -> SJRouteInterceptor {
        interceptor(paths: paths, handler: handler)
    }

    /// `@objc` 版单路径工厂方法.
    @objc(interceptorWithPath:handler:)
    public static func objc_interceptor(path: String, handler: @escaping SJRouteInterceptHandler) -> SJRouteInterceptor {
        interceptor(path: path, handler: handler)
    }
}

