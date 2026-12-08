import Foundation
import Capacitor
import AVFoundation

// Mantém o áudio da chamada vivo no iPhone quando o app sai da tela ou a tela apaga.
// Sem a sessão de áudio em "playAndRecord" ativa, o iOS suspende o WebView e corta o microfone.
// Combina com o modo de fundo "audio" do Info.plist. Mesmo nome ("CallKeep") do plugin Android,
// então o lado JavaScript (callKeep.start/stop) serve para os dois.
@objc(CallKeepPlugin)
public class CallKeepPlugin: CAPPlugin, CAPBridgedPlugin {
    public let identifier = "CallKeepPlugin"
    public let jsName = "CallKeep"
    public let pluginMethods: [CAPPluginMethod] = [
        CAPPluginMethod(name: "start", returnType: CAPPluginReturnPromise),
        CAPPluginMethod(name: "stop", returnType: CAPPluginReturnPromise)
    ]

    @objc func start(_ call: CAPPluginCall) {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .voiceChat,
                options: [.allowBluetooth, .allowBluetoothA2DP, .defaultToSpeaker])
            try session.setActive(true)
            call.resolve()
        } catch {
            call.reject("sessão de áudio: \(error.localizedDescription)")
        }
    }

    @objc func stop(_ call: CAPPluginCall) {
        do {
            try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        } catch {
            // já estava inativa ou outro app assumiu o áudio: tudo bem
        }
        call.resolve()
    }
}
