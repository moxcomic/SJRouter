// swift-tools-version:6.0
//
//  Package.swift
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

import PackageDescription

let package = Package(
    name: "SJRouter",
    platforms: [
        .iOS(.v15),
        // 仅为便于在 macOS host 上做 `swift build` 快速验证(MainActor/assumeIsolated 需 macOS 10.15+);
        // 本库实际部署目标是 iOS 15, macOS 声明不影响 iOS 产物. 若交付方严格只需 iOS, 可删除此行,
        // 此时 host 上的 `swift build` 会因部署目标过低报错, 验证请改用 iOS SDK 编译.
        .macOS(.v12)
    ],
    products: [
        .library(
            name: "SJRouter",
            targets: ["SJRouter"]
        ),
    ],
    targets: [
        .target(
            name: "SJRouter",
            // 仅依赖系统框架(Foundation / iOS 上的 UIKit), 无第三方依赖
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
    ]
)

