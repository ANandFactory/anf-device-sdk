// Minimal companion app — BLE relay + recordings list.
// Distilled from OmiGlass iOS app. Replace constants and BLE UUIDs for your device.

import SwiftUI
import CoreBluetooth
import AnfDeviceSDK
import AVKit

// --- Replace these for your product ---
let deviceName  = "My Device"        // BLE advertised name
let orgToken    = "your-org-token"   // from platform.anandfactory.com
let platformURL = "https://platform.anandfactory.com"

struct ContentView: View {
    @StateObject private var vm = CompanionViewModel()

    var body: some View {
        VStack(spacing: 16) {
            Text(vm.status)
                .font(.headline)

            if let url = vm.hlsURL {
                VideoPlayer(player: AVPlayer(url: url))
                    .frame(height: 240)
            }

            ForEach(vm.recordings, id: \.id) { rec in
                Button(rec.id) {
                    vm.play(rec)
                }
            }
        }
        .padding()
        .onAppear { vm.start() }
    }
}

class CompanionViewModel: ObservableObject {
    @Published var status = "Scanning..."
    @Published var recordings: [AnfDevice.MediaRecording] = []
    @Published var hlsURL: URL?

    private let device = AnfDevice(baseURL: platformURL, token: orgToken)
    private var bleRelay: BleRelay?
    private var bleClient: BleClient?

    func start() {
        // 1. Scan for BLE device
        bleClient = BleClient()
        bleClient?.scan { [weak self] peripheral, name in
            guard name == deviceName else { return }
            self?.bleClient?.stopScan()
            self?.onFound(peripheral)
        }
    }

    private func onFound(_ peripheral: CBPeripheral) {
        DispatchQueue.main.async { self.status = "Connecting..." }

        // 2. Connect and start relay
        bleClient?.connect(peripheral) { [weak self] in
            guard let self else { return }
            DispatchQueue.main.async { self.status = "Connected — relaying audio" }

            self.bleRelay = BleRelay(device: self.device)
            self.bleRelay?.start(serial: peripheral.identifier.uuidString)

            // 3. Load recordings
            self.loadRecordings()
        }
    }

    private func loadRecordings() {
        Task {
            do {
                let devices = try await device.listDevices()
                guard let root = devices.first else { return }
                let recs = try await device.listRecordings(rootID: root.rootId)
                await MainActor.run { self.recordings = recs }
            } catch {
                await MainActor.run { self.status = "Error: \(error.localizedDescription)" }
            }
        }
    }

    func play(_ rec: AnfDevice.MediaRecording) {
        Task {
            do {
                let devices = try await device.listDevices()
                guard let root = devices.first else { return }
                let url = try await device.hlsPlaylistURL(
                    rootID: root.rootId, fromMs: rec.startMs, toMs: rec.endMs)
                await MainActor.run { self.hlsURL = URL(string: url) }
            } catch {
                await MainActor.run { self.status = "Playback error: \(error.localizedDescription)" }
            }
        }
    }
}

// --- Custom BLE UUIDs (optional) ---
// If your firmware uses different UUIDs, pass a BleConfig:
//
//   let config = BleConfig(
//       service: CBUUID(string: "your-service-uuid"),
//       audioData: CBUUID(string: "your-audio-characteristic-uuid")
//   )
//   let client = BleClient(config: config)
