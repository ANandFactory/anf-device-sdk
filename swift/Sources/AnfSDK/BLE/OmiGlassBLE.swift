import Foundation
import CoreBluetooth

public enum OmiGlassServiceUUID {
    public static let service      = CBUUID(string: "19B10000-E8F2-537E-4F6C-D104768A1214")
    public static let audioData    = CBUUID(string: "19B10001-E8F2-537E-4F6C-D104768A1214")
    public static let audioCodec   = CBUUID(string: "19B10002-E8F2-537E-4F6C-D104768A1214")
    public static let photoData    = CBUUID(string: "19B10005-E8F2-537E-4F6C-D104768A1214")
    public static let photoControl = CBUUID(string: "19B10006-E8F2-537E-4F6C-D104768A1214")
    public static let streamMode   = CBUUID(string: "19B10007-E8F2-537E-4F6C-D104768A1214")
    public static let deviceCmd    = CBUUID(string: "19B10008-E8F2-537E-4F6C-D104768A1214")
    public static let deviceStatus = CBUUID(string: "19B10009-E8F2-537E-4F6C-D104768A1214")
    public static let battery      = CBUUID(string: "180F")
    public static let batteryLevel = CBUUID(string: "2A19")
    public static let deviceInfo   = CBUUID(string: "180A")
    public static let firmwareRev  = CBUUID(string: "2A26")
    public static let serialNumber = CBUUID(string: "2A25")
}

public enum OmiStreamMode: UInt8, CaseIterable, Sendable {
    case off = 0, audio = 1, video = 2, all = 3
}

public protocol OmiGlassBLEDelegate: AnyObject {
    func didDiscover(peripheral: CBPeripheral, name: String, rssi: Int)
    func didConnect(peripheral: CBPeripheral)
    func didDisconnect(peripheral: CBPeripheral)
    func didFailToConnect(peripheral: CBPeripheral, error: Error?)
    func didUpdateStreamMode(_ mode: OmiStreamMode)
    func didUpdateBattery(_ percent: Int)
    func didUpdateStatus(_ json: String)
    func didUpdateFirmware(_ version: String)
    func didUpdateSerial(_ serial: String)
}

public extension OmiGlassBLEDelegate {
    func didDiscover(peripheral: CBPeripheral, name: String, rssi: Int) {}
    func didConnect(peripheral: CBPeripheral) {}
    func didDisconnect(peripheral: CBPeripheral) {}
    func didFailToConnect(peripheral: CBPeripheral, error: Error?) {}
    func didUpdateStreamMode(_ mode: OmiStreamMode) {}
    func didUpdateBattery(_ percent: Int) {}
    func didUpdateStatus(_ json: String) {}
    func didUpdateFirmware(_ version: String) {}
    func didUpdateSerial(_ serial: String) {}
}

public class OmiGlassBLEClient: NSObject {
    public weak var delegate: OmiGlassBLEDelegate?
    public private(set) var connectedPeripheral: CBPeripheral?

    private var central: CBCentralManager!
    private var streamModeChar: CBCharacteristic?
    private var deviceCmdChar: CBCharacteristic?
    private var deviceStatusChar: CBCharacteristic?

    public override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    public func scan() {
        central.scanForPeripherals(
            withServices: [OmiGlassServiceUUID.service],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
    }

    public func stopScan() { central.stopScan() }

    public func connect(_ peripheral: CBPeripheral) {
        central.stopScan()
        central.connect(peripheral)
    }

    public func disconnect() {
        if let p = connectedPeripheral { central.cancelPeripheralConnection(p) }
    }

    public func setStreamMode(_ mode: OmiStreamMode) {
        guard let c = streamModeChar, let p = connectedPeripheral else { return }
        var val = mode.rawValue
        p.writeValue(Data(bytes: &val, count: 1), for: c, type: .withResponse)
    }

    public func sendCommand(_ json: String) {
        guard let c = deviceCmdChar, let p = connectedPeripheral,
              let data = json.data(using: .utf8) else { return }
        p.writeValue(data, for: c, type: .withResponse)
    }

    public func configureWifi(ssid: String, password: String) {
        sendCommand("{\"cmd\":\"wifi\",\"ssid\":\"\(ssid)\",\"pass\":\"\(password)\"}")
    }

    public func configurePlatform(deviceId: String, token: String) {
        sendCommand("{\"cmd\":\"platform\",\"id\":\"\(deviceId)\",\"token\":\"\(token)\"}")
    }

    public func requestStatus() {
        sendCommand("{\"cmd\":\"status\"}")
    }
}

extension OmiGlassBLEClient: CBCentralManagerDelegate {
    public func centralManagerDidUpdateState(_ central: CBCentralManager) {}

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name
            ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String
            ?? "Unknown"
        delegate?.didDiscover(peripheral: peripheral, name: name, rssi: RSSI.intValue)
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        connectedPeripheral = peripheral
        peripheral.delegate = self
        peripheral.discoverServices([
            OmiGlassServiceUUID.service,
            OmiGlassServiceUUID.battery,
            OmiGlassServiceUUID.deviceInfo
        ])
        delegate?.didConnect(peripheral: peripheral)
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                               error: Error?) {
        connectedPeripheral = nil
        streamModeChar = nil
        deviceCmdChar = nil
        deviceStatusChar = nil
        delegate?.didDisconnect(peripheral: peripheral)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                               error: Error?) {
        delegate?.didFailToConnect(peripheral: peripheral, error: error)
    }
}

extension OmiGlassBLEClient: CBPeripheralDelegate {
    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        peripheral.services?.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                           error: Error?) {
        for char in service.characteristics ?? [] {
            switch char.uuid {
            case OmiGlassServiceUUID.streamMode:
                streamModeChar = char
                peripheral.readValue(for: char)
                peripheral.setNotifyValue(true, for: char)
            case OmiGlassServiceUUID.deviceCmd:
                deviceCmdChar = char
            case OmiGlassServiceUUID.deviceStatus:
                deviceStatusChar = char
                peripheral.readValue(for: char)
                peripheral.setNotifyValue(true, for: char)
            case OmiGlassServiceUUID.batteryLevel:
                peripheral.readValue(for: char)
                peripheral.setNotifyValue(true, for: char)
            case OmiGlassServiceUUID.firmwareRev, OmiGlassServiceUUID.serialNumber:
                peripheral.readValue(for: char)
            default: break
            }
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                           error: Error?) {
        guard let data = characteristic.value else { return }
        switch characteristic.uuid {
        case OmiGlassServiceUUID.streamMode:
            if let b = data.first, let m = OmiStreamMode(rawValue: b) {
                delegate?.didUpdateStreamMode(m)
            }
        case OmiGlassServiceUUID.batteryLevel:
            if let b = data.first { delegate?.didUpdateBattery(Int(b)) }
        case OmiGlassServiceUUID.deviceStatus:
            if let s = String(data: data, encoding: .utf8) { delegate?.didUpdateStatus(s) }
        case OmiGlassServiceUUID.firmwareRev:
            if let s = String(data: data, encoding: .utf8) { delegate?.didUpdateFirmware(s) }
        case OmiGlassServiceUUID.serialNumber:
            if let s = String(data: data, encoding: .utf8) { delegate?.didUpdateSerial(s) }
        default: break
        }
    }
}
