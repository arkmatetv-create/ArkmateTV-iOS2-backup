//
//  ArkmateTV_iOS2App.swift
//  ArkmateTV-iOS2
//
//  Created by MEHMET ARKIN YEGÜL on 26.12.2025.
//

import SwiftUI
import Combine
import AVFoundation

// MARK: - Orientation Manager (Global Singleton)
final class OrientationManager: ObservableObject {
    static let shared = OrientationManager()
    
    @Published var currentOrientation: UIInterfaceOrientationMask = .all
    
    private init() {}
    
    func lockPortrait() {
        currentOrientation = .portrait
        // Portrait kilitlemeyi kaldırdık - login ekranı hangi yöndeyse o yönde kalır
    }
    
    func lockLandscape() {
        currentOrientation = .landscape
        forceRotation(to: .landscapeRight)
    }
    
    func allowAll() {
        currentOrientation = .all
    }
    
    private func forceRotation(to orientation: UIInterfaceOrientation) {
        DispatchQueue.main.async {
            if #available(iOS 16.0, *) {
                guard let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
                
                let geometryPreferences = UIWindowScene.GeometryPreferences.iOS(
                    interfaceOrientations: orientation == .portrait ? .portrait : .landscapeRight
                )
                
                windowScene.requestGeometryUpdate(geometryPreferences) { error in
                    // Hata logunu bastırma - bazı durumlarda beklenen davranış
                    #if DEBUG
                    // print("🔄 [Orientation] Request: \(error.localizedDescription)")
                    #endif
                }
                
                self.updateRootViewController()
            } else {
                UIDevice.current.setValue(orientation.rawValue, forKey: "orientation")
                UIViewController.attemptRotationToDeviceOrientation()
            }
        }
    }
    
    private func updateRootViewController() {
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = windowScene.windows.first,
           let rootVC = window.rootViewController {
            rootVC.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}

// MARK: - App Delegate
class AppDelegate: NSObject, UIApplicationDelegate {
    
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey : Any]? = nil) -> Bool {
        // Configure Audio Session for background playback and AirPlay
        // Delay slightly to avoid startup race conditions
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.configureAudioSession()
        }
        return true
    }
    
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        return OrientationManager.shared.currentOrientation
    }
    
    /// Configure audio session for:
    /// - Background audio playback
    /// - AirPlay streaming
    private func configureAudioSession() {
        do {
            let audioSession = AVAudioSession.sharedInstance()
            
            if #available(iOS 13.0, *) {
                try audioSession.setCategory(
                    .playback,
                    mode: .default,
                    policy: .longFormVideo,
                    options: [.allowAirPlay, .allowBluetoothA2DP]
                )
            } else {
                try audioSession.setCategory(
                    .playback,
                    mode: .default,
                    options: [.allowAirPlay, .allowBluetoothA2DP]
                )
            }
            
            // Activate the session
            try audioSession.setActive(true, options: [])
            
            #if DEBUG
            print("🎵 [AudioSession] Configured for background playback & AirPlay")
            #endif
            
        } catch {
            #if DEBUG
            print("⚠️ [AudioSession] Configuration note: \(error.localizedDescription)")
            #endif
            // Hata olsa bile devam et - cihazda çalışırken genellikle sorun olmaz
        }
    }
}

// MARK: - Main App Entry Point
@main
struct ArkmateTV_iOS2App: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}
