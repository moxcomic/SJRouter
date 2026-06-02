//
//  SJRouteRequest.swift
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

///
/// 路由请求对象, 封装请求路径、参数与原始 URL.
///
/// 行为与 ObjC 版 `SJRouteRequest` 等价:
/// - 路径前导的所有 `/` 会被剥离(例: `/video/playback` -> `video/playback`).
/// - 从 URL 初始化时, `requestPath` 取 `URL.path` 去除扩展名后的结果, 参数取自 query.
///
/// 线程模型: 主要在主线程访问. 标注 `@MainActor` 以满足 Swift 6 严格并发,
/// 且与 `SJRouter`(同样 `@MainActor`)的访问保持一致, 避免数据竞争.
///
/// 注意(行为差异): ObjC 版本对本类无任何线程约束, 可在后台线程构造/访问;
/// Swift 版本因 `@MainActor` 隔离, 从 Swift 侧跨线程访问会被并发检查拦截.
/// 现网若存在后台线程构造 `SJRouteRequest` 的代码, 需迁移到主线程.
///
@MainActor
@objc(SJRouteRequest)
public final class SJRouteRequest: NSObject {

    /// 请求路径(不含前导 `/`).
    @objc public private(set) var requestPath: String?

    /// 请求参数.
    ///
    /// ObjC 中类型为 `SJParameters`(id); Swift 中以 `[String: Any]` 暴露.
    /// 为兼容 `@objc`, 同时提供 `NSDictionary` 形式的访问入口 `prts`.
    public private(set) var parameters: SJParameters?

    /// 仅当从 `init(url:)` 初始化(或之后通过 `setValue(_:forParameterKey:)` 同步)时有值.
    @objc public private(set) var originalURL: URL?

    // MARK: 初始化

    ///
    /// 指定路径与参数创建请求.
    ///
    /// 对应 ObjC: `-initWithPath:parameters:`.
    /// ObjC 在 DEBUG 下对 path 有 `NSParameterAssert`; Swift 用可失败初始化器表达 path 为 nil 时返回 nil.
    ///
    public init?(path requestPath: String?, parameters: SJParameters?) {
        guard let requestPath else { return nil }
        var p = requestPath
        while p.hasPrefix("/") { p.removeFirst() }
        self.requestPath = p
        self.parameters = parameters
        super.init()
    }

    ///
    /// 从 URL 创建请求.
    ///
    /// 对应 ObjC: `-initWithURL:`.
    /// 解析流程:
    ///   1. 用 `URLComponents` 解析 URL.
    ///   2. `requestPath` 取 `URL.path` 去除扩展名.
    ///   3. 由 query items 构建参数字典(value 为 nil 的项被跳过, 等价 ObjC `m[name] = nil`).
    ///   4. 保存原始 URL.
    ///
    /// 行为对齐(评审 low 修正): ObjC 只要 `c.queryItems.count != 0` 就 `parameters = m.copy`,
    /// 即便所有 query 项 value 均为 nil, 也会得到一个非 nil 的空字典.
    /// 因此这里只要 queryItems 非空就赋值参数字典(不再判断 `m.isEmpty`),
    /// 保证 `scheme://host/a/b?flag` 这类「仅无值 query 项」的 URL 得到非 nil 空字典, 与 ObjC 一致.
    ///
    public init?(url: URL) {
        var parameters: SJParameters?
        let components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        if let queryItems = components?.queryItems, !queryItems.isEmpty {
            var m: [String: Any] = [:]
            for item in queryItems {
                // ObjC: `m[item.name] = item.value;` —— 当 value 为 nil 时该赋值是移除操作,
                // 即不会写入该 key. 这里同样跳过 value 为 nil 的项.
                if let value = item.value {
                    m[item.name] = value
                }
            }
            // 对齐 ObjC: 只要 queryItems 非空就赋值(去掉 `!m.isEmpty` 判断),
            // 让所有项 value 均为 nil 时也得到非 nil 空字典.
            parameters = m
        }

        // 对齐 ObjC: `URL.path.stringByDeletingPathExtension`, 再剥离前导 `/`.
        var p = (url.path as NSString).deletingPathExtension
        while p.hasPrefix("/") { p.removeFirst() }
        self.requestPath = p
        self.parameters = parameters
        self.originalURL = url
        super.init()
    }

    // MARK: 参数修改(对应 ObjC CreateByURL category)

    ///
    /// 设置/移除单个参数, 并在存在 `originalURL` 时同步更新 URL.
    ///
    /// 对应 ObjC: `-setValue:forParameterKey:`.
    /// 行为:
    ///   - key 为空字符串时不做任何处理.
    ///   - value 为 nil 时移除该参数.
    ///   - 若 `originalURL` 存在, 反向同步到 URL 的 query(定位最后一个同名项, 移除或替换插入).
    ///
    public func setValue(_ value: Any?, forParameterKey key: String) {
        guard !key.isEmpty else { return }

        var dict = parameters ?? [:]
        if let value {
            dict[key] = value
        } else {
            dict.removeValue(forKey: key)
        }
        parameters = dict

        guard let url = originalURL else { return }

        let components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        var items = components?.queryItems ?? []

        // ObjC: 逆序查找最后一个同名 item 的下标; 找不到则用 count(末尾).
        var index = items.count
        if let last = items.lastIndex(where: { $0.name == key }) {
            index = last
        }

        var updated = components ?? URLComponents()
        if value == nil {
            if index < items.count {
                items.remove(at: index)
            }
        } else {
            // ObjC: `[NSString stringWithFormat:@"%@", value]`.
            let stringValue = SJRouteRequest.stringDescription(of: value)
            let item = URLQueryItem(name: key, value: stringValue)
            items.insert(item, at: index)
        }
        updated.queryItems = items
        originalURL = updated.url
    }

    ///
    /// 批量追加参数.
    ///
    /// 对应 ObjC: `-addParameters:` —— 逐个调用 `setValue:forParameterKey:`.
    ///
    public func addParameters(_ parameters: [String: Any]) {
        for (key, value) in parameters {
            setValue(value, forParameterKey: key)
        }
    }

    // MARK: 调试描述

    ///
    /// 对齐 ObjC `-description` 的格式化输出.
    ///
    /// `NSObject.description` 本身是 `nonisolated` 的, 而本类状态受 `@MainActor` 保护.
    /// 该方法仅在主线程(调试打印 / 主线程日志)被调用, 故用 `assumeIsolated` 安全读取.
    /// 如在非主线程调用会触发断言 —— 与「请求对象主线程访问」的约定一致.
    nonisolated public override var description: String {
        MainActor.assumeIsolated {
            let addr = Unmanaged.passUnretained(self).toOpaque()
            let pathDesc = requestPath ?? "(null)"
            let prtsDesc = parameters.map { SJRouteRequest.stringDescription(of: $0) } ?? "(null)"
            let urlDesc = originalURL?.absoluteString ?? "(null)"
            return "[SJRouteRequest<\(addr)>] {\n requestPath = \(pathDesc); \n parameters = \(prtsDesc); \n originalURL = \(urlDesc); \n }"
        }
    }

    // MARK: 辅助

    /// 模拟 ObjC `[NSString stringWithFormat:@"%@", value]` 的字符串化.
    nonisolated private static func stringDescription(of value: Any?) -> String {
        switch value {
        case .none:
            return "(null)"
        case let s as String:
            return s
        case let obj as CustomStringConvertible:
            return obj.description
        case let obj as NSObject:
            return obj.description
        case let v?:
            return "\(v)"
        }
    }
}

// MARK: - @objc 兼容入口

extension SJRouteRequest {

    /// `prts` —— 与 ObjC `@property SJParameters prts` 对齐的访问入口.
    ///
    /// ObjC 调用方可通过该属性以 `NSDictionary` 形式读取参数.
    @objc(prts)
    public var prtsForObjC: NSDictionary? {
        guard let parameters else { return nil }
        return parameters as NSDictionary
    }

    /// `@objc` 版的路径+参数初始化器(参数以 `NSDictionary` 形式传入).
    ///
    /// 对应 ObjC: `-initWithPath:parameters:`.
    @objc(initWithPath:parameters:)
    public convenience init?(objcPath requestPath: String, parameters: NSDictionary?) {
        let dict = parameters as? [String: Any]
        self.init(path: requestPath, parameters: dict)
    }

    /// `@objc` 版的 URL 初始化器.
    ///
    /// 对应 ObjC: `-initWithURL:`.
    @objc(initWithURL:)
    public convenience init?(objcURL url: URL) {
        self.init(url: url)
    }

    /// `@objc` 版的参数设置, 对齐 ObjC 方法名 `setValue:forParameterKey:`.
    @objc(setValue:forParameterKey:)
    public func objc_setValue(_ value: Any?, forParameterKey key: String) {
        setValue(value, forParameterKey: key)
    }

    /// `@objc` 版的批量追加参数.
    @objc(addParameters:)
    public func objc_addParameters(_ parameters: NSDictionary) {
        guard let dict = parameters as? [String: Any] else { return }
        addParameters(dict)
    }
}

