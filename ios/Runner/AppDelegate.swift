import Flutter
import UIKit
import firebase_messaging

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // 장면 방식에서는 플러그인이 이 함수가 끝난 뒤에 등록된다. 알림 담당은 끝나기 전에
    // 정해 둬야 앱이 꺼진 상태에서 누른 알림을 놓치지 않는다.
    FLTFirebaseMessagingPlugin.configureNotificationCenterDelegate()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    _registerDeviceInfoChannel(messenger: engineBridge.applicationRegistrar.messenger())
  }

  private func _registerDeviceInfoChannel(messenger: FlutterBinaryMessenger) {
    let deviceChannel = FlutterMethodChannel(
      name: "app/device_info",
      binaryMessenger: messenger
    )
    deviceChannel.setMethodCallHandler { call, result in
      if call.method == "isSimulator" {
#if targetEnvironment(simulator)
        result(true)
#else
        result(false)
#endif
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }
}
