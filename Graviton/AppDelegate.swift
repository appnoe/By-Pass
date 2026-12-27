//  Created by Dominik Hauser on 22.12.21.
//

import UIKit
import AVFAudio
import TipKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {

  func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    application.isIdleTimerDisabled = true
    // Background music mixes with other audio and respects the silent switch
    try? AVAudioSession.sharedInstance().setCategory(.ambient)
    UserDefaults.standard.register(defaults: ["soundEnabled": true])
    #if DEBUG
    // UI tests start with `-resetTips 1` to see all tips again
    if UserDefaults.standard.bool(forKey: "resetTips") { try? Tips.resetDatastore() }
    #endif
    try? Tips.configure()
    return true
  }

  func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
    return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
  }
}
