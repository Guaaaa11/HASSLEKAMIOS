//
//  HassleKamApp.swift
//  HassleKam iOS
//
//  入口。App 级方向锁定需要 AppDelegate 参与，因此用 @UIApplicationDelegateAdaptor。
//

import SwiftUI
import UIKit

@main
struct HassleKamApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var engine = CameraEngine()

    var body: some Scene {
        WindowGroup {
            CameraScreen()
                .environmentObject(engine)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// 由 OrientationLock 修改
    static var orientationMask: UIInterfaceOrientationMask = .all

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        AppDelegate.orientationMask
    }

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        true
    }
}
