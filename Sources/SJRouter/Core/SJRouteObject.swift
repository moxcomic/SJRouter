//
//  SJRouteObject.swift
//  SJRouter
//
//  Created by BlueDancer on 2019/12/25.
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
/// 封装单个(或多个)路由的实例创建逻辑与转场配置.
///
/// 对应 ObjC `SJRouteObject`. 作为路由表的 value 时, 自身充当 handler,
/// 实现 `handleRequest(...)` 与 `instanceWithRequest(...)`.
///
/// 线程模型: `@MainActor`. 转场需访问 UIKit, 且与 `SJRouter` 的访问一致.
///
@MainActor
@objc(SJRouteObject)
public final class SJRouteObject: NSObject {

    /// 转场模式: navigation(push) / modal(present).
    @objc public var mode: SJViewControllerTransitionMode

    /// 转场是否使用动画.
    @objc public var animated: Bool

    /// 该路由对象可处理的所有路径(深拷贝, 与 ObjC `paths.copy` 一致).
    let paths: [String]

    /// 创建实例的 block. 必须最终调用 `completionHandler(instance, error)`.
    private let createInstanceBlock: SJCreateInstanceBlock

    // MARK: 初始化

    ///
    /// 单路径初始化, 等价于多路径版且 `animated = true`.
    ///
    /// 对应 ObjC: `-initWithPath:transitionMode:createInstanceBlock:`.
    /// path 为 nil 时返回 nil(可失败).
    ///
    public convenience init?(path: String?,
                             transitionMode mode: SJViewControllerTransitionMode,
                             createInstanceBlock: @escaping SJCreateInstanceBlock) {
        guard let path else { return nil }
        self.init(paths: [path], transitionMode: mode, createInstanceBlock: createInstanceBlock, transitionAnimated: true)
    }

    ///
    /// 多路径初始化.
    ///
    /// 对应 ObjC: `-initWithPaths:transitionMode:createInstanceBlock:transitionAnimated:`.
    /// paths 为空时返回 nil(可失败).
    ///
    public init?(paths: [String],
                 transitionMode mode: SJViewControllerTransitionMode,
                 createInstanceBlock: @escaping SJCreateInstanceBlock,
                 transitionAnimated animated: Bool) {
        guard !paths.isEmpty else { return nil }
        self.paths = paths
        self.mode = mode
        self.createInstanceBlock = createInstanceBlock
        self.animated = animated
        super.init()
    }

    // MARK: 作为 handler 的处理逻辑

    ///
    /// 处理路由请求(创建实例并按 mode 转场).
    ///
    /// 对应 ObjC: `-handleRequest:topViewController:completionHandler:`.
    /// 流程:
    ///   1. 调用 createInstanceBlock.
    ///   2. error != nil -> completionHandler(nil, error) 并返回.
    ///   3. 否则按 mode push 或 present, 再 completionHandler(result, nil).
    ///
    /// 回调时机(评审 critical 修正):
    ///   ObjC 版头注释明确 createInstanceBlock 的 completionHandler 支持「发起网络请求, 处理完毕后再跳转」,
    ///   即可能在后台线程触发. 这里**不再用 `MainActor.assumeIsolated` 断言已在主线程**
    ///   (那会在后台线程触发时 SIGTRAP 崩溃), 改用 `sj_runOnMain`:
    ///   已在主线程则同步执行(保持时序), 否则切回主线程异步执行. 转场与回调最终都在主线程进行.
    ///
    func handleRequest(_ request: SJRouteRequest, topViewController: SJViewController?, completionHandler: SJCompletionHandler?) {
        createInstanceBlock(request) { result, error in
            // completionHandler 可能在后台线程被调用(异步网络场景), 统一切回主线程.
            sj_runOnMain {
                if let error {
                    completionHandler?(nil, error)
                    return
                }

                #if canImport(UIKit)
                let resultVC = result as? UIViewController
                switch self.mode {
                case .navigation:
                    if let resultVC {
                        topViewController?.navigationController?.pushViewController(resultVC, animated: self.animated)
                    }
                    completionHandler?(result, nil)
                case .modal:
                    if let resultVC {
                        topViewController?.present(resultVC, animated: self.animated, completion: nil)
                    }
                    completionHandler?(result, nil)
                }
                #else
                // 非 UIKit 平台无转场能力, 仅回传结果(保持回调时机一致).
                completionHandler?(result, nil)
                #endif
            }
        }
    }

    ///
    /// 获取实例(直接把 completionHandler 透传给 createInstanceBlock).
    ///
    /// 对应 ObjC: `-instanceWithRequest:completionHandler:`.
    /// 与 ObjC 一致, 此处不对回调线程做切换 —— completionHandler 由 createInstanceBlock 原样调用,
    /// 调用线程由 createInstanceBlock 决定(可同步可异步).
    ///
    func instanceWithRequest(_ request: SJRouteRequest, completionHandler: SJCompletionHandler?) {
        createInstanceBlock(request, completionHandler)
    }
}

// MARK: - @objc 兼容入口

extension SJRouteObject {

    /// `@objc` 版单路径初始化器, 对齐 ObjC 方法名.
    @objc(initWithPath:transitionMode:createInstanceBlock:)
    public convenience init?(objcPath path: String,
                             transitionMode mode: SJViewControllerTransitionMode,
                             createInstanceBlock: @escaping SJCreateInstanceBlock) {
        self.init(path: path, transitionMode: mode, createInstanceBlock: createInstanceBlock)
    }

    /// `@objc` 版多路径初始化器, 对齐 ObjC 方法名.
    @objc(initWithPaths:transitionMode:createInstanceBlock:transitionAnimated:)
    public convenience init?(objcPaths paths: [String],
                             transitionMode mode: SJViewControllerTransitionMode,
                             createInstanceBlock: @escaping SJCreateInstanceBlock,
                             transitionAnimated animated: Bool) {
        self.init(paths: paths, transitionMode: mode, createInstanceBlock: createInstanceBlock, transitionAnimated: animated)
    }
}

