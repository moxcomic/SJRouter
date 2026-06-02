# SJRouter

纯 Swift 实现的 URL 路由库：负责路由的注册、分发、拦截，以及路由对象（实例创建 + 转场）的封装。仅依赖系统框架（Foundation / iOS 上的 UIKit），无任何第三方依赖。

> 本仓库为 [changsanjiang/SJRouter](https://github.com/changsanjiang/SJRouter) 的 fork。

## 已迁移到 Swift 6.3 + SPM

本库已从早期的 **Objective-C + CocoaPods** 全面重写为 **Swift 6 语言模式（Swift 6.3 工具链）+ Swift Package Manager**：

- 原生 Swift 重写，去除了 ObjC 版基于 runtime 的自动扫描注册（`objc_copyImageNames` / `respondsToSelector:` / IMP 调用等私有/动态机制），改为显式注册。
- 核心类型采用 `@MainActor` 隔离，满足 Swift 6 严格并发检查，路由表读写不再有数据竞争。
- 保留了一层 `@objc` 过渡兼容入口（类名、方法名、属性名与原 ObjC API 对齐），便于混编工程逐步迁移。
- 通过 SPM 分发，不再使用 CocoaPods / `.podspec`。

## 环境要求

- iOS 15.0+
- Swift 6.3 工具链（Xcode 对应版本）
- Swift 语言模式：v6（`Package.swift` 中以 `.swiftLanguageMode(.v6)` 启用）

> 说明：`Package.swift` 同时声明了 `.macOS(.v12)`，仅为便于在 macOS host 上用 `swift build` 做快速验证，不影响 iOS 产物；实际部署目标是 iOS 15。

## 安装（Swift Package Manager）

### 在 Package.swift 中引入

```swift
dependencies: [
    .package(url: "https://github.com/moxcomic/SJRouter.git", branch: "main")
],
targets: [
    .target(
        name: "YourTarget",
        dependencies: [
            .product(name: "SJRouter", package: "SJRouter")
        ]
    )
]
```

### 在 Xcode 中引入

`File > Add Package Dependencies...`，填入 `https://github.com/moxcomic/SJRouter.git`，Dependency Rule 选择 `Branch` 并填 `main`，然后把 `SJRouter` 加入目标。

### 导入

```swift
import SJRouter
```

## 核心概念

- `SJRouter`：全局单例（`SJRouter.shared`），管理路由注册、分发与拦截。`@MainActor` 隔离，请在主线程使用。
- `SJRouteRequest`：路由请求对象，封装请求路径、参数与原始 URL。
- `SJRouteObject`：把「单/多路径 + 实例创建逻辑 + 转场配置」封装为一个可注册的路由对象。
- `SJRouteInterceptor`：路由拦截器，在分发前对请求进行检查 / 修改 / 放行 / 取消。
- `SJRouteHandler`（及其子协议 `SJRouteHandling` / `SJInstanceProviding`）：以「类型」提供路由能力的协议。

> 注意：以上类型均为 `@MainActor`，所有调用都应在主线程进行。

## 使用示例

### 1. 用 SJRouteObject 注册并分发（最常用）

`SJRouteObject` 自身充当路由表的处理者，封装创建实例与转场逻辑：

```swift
import SJRouter
import UIKit

// 启动时注册（例如在 AppDelegate / SceneDelegate 中，主线程）
let videoRoute = SJRouteObject(
    path: "video/playback",
    transitionMode: .navigation,          // .navigation = push，.modal = present
    createInstanceBlock: { request, completionHandler in
        // 根据请求参数创建目标 VC
        let vc = VideoPlaybackViewController()
        vc.videoID = request.parameters?["id"] as? String
        // 创建完成后回传实例；error 传 nil 表示成功
        completionHandler?(vc, nil)
    }
)
if let videoRoute {
    SJRouter.shared.addRoute(videoRoute)
}
```

分发请求（创建实例 + 自动按 `mode` 转场）：

```swift
if let request = SJRouteRequest(url: URL(string: "app://host/video/playback?id=1001")!) {
    SJRouter.shared.handleRequest(request) { result, error in
        // result 通常是创建出来的 UIViewController
        // 转场已由 SJRouter 按 SJRouteObject.mode 完成
    }
}
```

只获取实例、不做转场：

```swift
if let request = SJRouteRequest(path: "video/playback", parameters: ["id": "1001"]) {
    SJRouter.shared.instanceWithRequest(request) { result, error in
        guard let vc = result as? UIViewController else { return }
        // 自行决定如何使用该实例
    }
}
```

> 多路径与是否动画可用：
> `SJRouteObject(paths:transitionMode:createInstanceBlock:transitionAnimated:)`。

### 2. 用协议（类型）注册

实现 `SJRouteHandler` 声明注册路径，再实现 `SJRouteHandling`（处理请求）或 `SJInstanceProviding`（获取实例）提供能力：

```swift
import SJRouter
import UIKit

final class ProfileRoute: SJRouteHandler, SJRouteHandling {
    // 单路径；返回空串表示忽略。若需多路径可改实现 multiRoutePath()。
    static func routePath() -> String { "user/profile" }

    static func handleRequest(_ request: SJRouteRequest,
                              topViewController: SJViewController?,
                              completionHandler: SJCompletionHandler?) {
        let vc = ProfileViewController()
        topViewController?.navigationController?.pushViewController(vc, animated: true)
        completionHandler?(vc, nil)
    }
}

// 启动时注册类型
SJRouter.shared.register(handlerType: ProfileRoute.self)
```

`SJRouteHandler` 还提供 `static func addRoutesToRouter(_:)`，可在其中集中调用 `addRoute(_:)` / `addInterceptor(_:)` 完成最灵活的注册；`register(handlerType:)` 注册时会自动回调它。

### 3. 拦截器

每个 path 最多一个拦截器（重复注册会覆盖）。在 `handleRequest` / `instanceWithRequest` 分发前触发，决定放行或取消：

```swift
let loginGuard = SJRouteInterceptor(path: "user/profile") { request, decisionHandler in
    if AccountManager.isLoggedIn {
        decisionHandler(.allow)   // 放行，继续分发
    } else {
        AccountManager.presentLogin {
            // 决策回调即使在后台线程触发，SJRouter 也会安全切回主线程继续分发
            decisionHandler($0 ? .allow : .cancel)
        }
    }
}
SJRouter.shared.addInterceptor(loginGuard)
```

### 4. 可达性与兜底回调

```swift
// 是否存在能处理该路径的注册项
let ok = SJRouter.shared.canHandleRoutePath("user/profile")

// 无对应 handler 时的兜底回调
SJRouter.shared.unhandledCallback = { request, topVC, completionHandler in
    // 例如展示 404 / 降级到 H5
}
SJRouter.shared.unableToGetAnInstanceCallback = { request, completionHandler in
    // instanceWithRequest 找不到 handler 时触发
}
```

### 5. SJRouteRequest 与参数

```swift
// 从 URL 构造：requestPath 取 URL.path 去扩展名并剥离前导 "/"；参数取自 query
let r1 = SJRouteRequest(url: URL(string: "app://host/video/playback?id=1001&from=feed")!)
// 直接指定路径 + 参数（前导 "/" 会被剥离）
let r2 = SJRouteRequest(path: "/video/playback", parameters: ["id": "1001"])

// 读写参数；存在 originalURL 时会反向同步到 URL 的 query
r2?.setValue("home", forParameterKey: "from")
r2?.addParameters(["page": "2"])

// 可读：requestPath / parameters / originalURL
print(r2?.requestPath ?? "")   // "video/playback"
```

## 公共 API 概览

| 类型 / 成员 | 说明 |
| --- | --- |
| `SJRouter.shared` | 全局单例（`@MainActor`） |
| `register(handlerType:)` | 注册遵循 `SJRouteHandler` 的类型 |
| `registerHandler(_:)` | `@objc` 入口：按类注册（内部以 `as? SJRouteHandler.Type` 探测） |
| `addRoute(_:)` | 注册一个 `SJRouteObject` |
| `addInterceptor(_:)` | 注册一个 `SJRouteInterceptor` |
| `handleRequest(_:completionHandler:)` | 分发：创建实例并按 `mode` 转场 |
| `instanceWithRequest(_:completionHandler:)` | 分发：仅获取实例 |
| `canHandleRoutePath(_:)` | 是否可处理某路径 |
| `unhandledCallback` / `unableToGetAnInstanceCallback` | 无 handler 时的兜底回调 |
| `SJRouter.topViewController()` | 取当前栈顶 ViewController |
| `SJRouteRequest(path:parameters:)` / `(url:)` | 构造请求（可失败） |
| `SJRouteObject(path:transitionMode:createInstanceBlock:)` | 单路径路由对象（`animated` 默认 true） |
| `SJRouteObject(paths:transitionMode:createInstanceBlock:transitionAnimated:)` | 多路径路由对象 |
| `SJRouteInterceptor(path:handler:)` / `(paths:handler:)` | 拦截器（另有 `interceptor(path:handler:)` 工厂方法） |
| `SJRouterInterceptionPolicy` | `.cancel` / `.allow` |
| `SJViewControllerTransitionMode` | `.navigation`（push）/ `.modal`（present） |

类型别名：`SJParameters = [String: Any]`、`SJCompletionHandler = (Any?, Error?) -> Void`、`SJCreateInstanceBlock`、`SJRouteInterceptHandler`、`SJRouterInterceptionPolicyDecisionHandler`、`SJViewController`（iOS 上即 `UIViewController`）。

## 从 ObjC 版迁移的破坏性变更

- **集成方式变更**：CocoaPods / `.podspec` → Swift Package Manager。
- **不再有 runtime 自动扫描注册**：ObjC 版会在启动时扫描所有遵循 `<SJRouteHandler>` 的类自动注册。Swift 版必须**显式注册**——在启动时调用 `SJRouter.shared.register(handlerType:)`，或在 `addRoutesToRouter(_:)` 中调用 `addRoute(_:)` / `addInterceptor(_:)`。漏注册时，DEBUG 下会在收到路由请求时打印告警。
- **`@MainActor` 隔离**：`SJRouter`、`SJRouteRequest`、`SJRouteObject`、`SJRouteInterceptor` 及相关协议均为 `@MainActor`。原 ObjC 版对线程无约束；现网若有在后台线程构造 / 访问这些对象的代码，需迁移到主线程。
- **可选能力的表达方式变化**：ObjC 用 `respondsToSelector:` 判断是否实现处理方法；Swift 拆为子协议 `SJRouteHandling`（对应 `handleRequest:topViewController:completionHandler:`）与 `SJInstanceProviding`（对应 `instanceWithRequest:completionHandler:`），是否响应由「类型是否遵循该子协议」真实决定，杜绝了「忘记标记导致已实现路由被静默跳过」的隐患。
- **回调线程更安全**：拦截器决策回调、`createInstanceBlock` 的完成回调即使在后台线程触发，`SJRouter` 也会安全切回主线程继续分发 / 转场（已在主线程则保持同步时序），不再因 `assumeIsolated` 在后台线程触发而崩溃。
- **纯 ObjC 类无法走 Swift 注册入口**：`registerHandler(_:)` 只能注册在 Swift 侧遵循 `SJRouteHandler` 的类型；仅遵守 ObjC `<SJRouteHandler>` 协议的纯 ObjC 类无法通过它注册，应改用命令式 `addRoute(_:)`，或将注册逻辑迁移为 Swift。
- **参数类型收敛**：`SJParameters` 由 ObjC 的 `id` 收敛为 `[String: Any]`（字符串键字典），匹配 URL 查询串 / 手动参数字典的真实用法；ObjC 侧仍可通过 `prts`（`NSDictionary`）访问。

## License

SJRouter is available under the MIT license. 本库沿用上游 [changsanjiang/SJRouter](https://github.com/changsanjiang/SJRouter) 的 MIT 许可证。
